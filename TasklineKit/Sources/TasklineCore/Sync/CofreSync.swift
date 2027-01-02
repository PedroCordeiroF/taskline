import Foundation

/// O segundo repositório ("Seu"): só blocos cifrados.
///
/// No GitHub: `manifesto` (cifrado; serve para saber se a chave é a certa) e `cofre/<HMAC do caminho>`.
/// O caminho vai cifrado dentro de cada bloco, então não há lista central para dois aparelhos disputarem.
/// Por arquivo guardamos dois sha: o do texto claro (mudou aqui?) e o do bloco remoto (mudou lá?), porque o
/// nonce aleatório faz o mesmo texto cifrar diferente a cada vez.
public actor CofreSync {
    public static let statePath = ".aelira/sync-cofre.json"
    static let manifest = "manifesto"
    static let blocks = "cofre/"
    private static let manifestText = Data("kuroe-cofre 1".utf8)

    public enum Failure: Error, LocalizedError, Equatable {
        /// O repositório foi trancado com outro código.
        case otherKey
        case publicRepository
        case locked

        public var errorDescription: String? {
            switch self {
            case .otherKey: return "Este código não abre o seu repositório."
            case .publicRepository: return "O seu repositório está público. Deixe-o privado para continuar."
            case .locked: return "Falta a chave do cofre neste aparelho."
            }
        }
    }

    struct Entry: Codable, Equatable {
        var plain: String
        var blob: String
    }

    struct State: Codable {
        var repo = ""
        var branch = ""
        var head = ""
        var base: [String: Entry] = [:]
    }

    public struct Outcome: Equatable, Sendable {
        public var pulled = 0
        public var pushed = 0
        public var conflicts: [String] = []
    }

    private let root: URL
    private let api: GitHubAPI
    private let device: String
    private var running: Task<Outcome, Error>?

    public init(root: URL, api: GitHubAPI, device: String) {
        self.root = root
        self.api = api
        self.device = device
    }

    private var vault: Vault { Vault(root: root) }

    /// A chave abre o que já está no repositório. Repositório vazio aceita qualquer chave.
    public static func accepts(_ key: CofreKey, api: GitHubAPI) async throws -> Bool {
        let info = try await api.info()
        guard let head = try await api.head(info.defaultBranch) else { return true }
        let files = try await api.files(tree: try await api.treeSHA(of: head))
        guard let sha = files[manifest] else { return !files.keys.contains { $0.hasPrefix(blocks) } }
        let data = try await api.blob(sha)
        return (try? key.open(data, context: manifest)) == manifestText
    }

    /// Já há um cofre neste repositório.
    public static func holdsVault(api: GitHubAPI) async throws -> Bool {
        let info = try await api.info()
        guard let head = try await api.head(info.defaultBranch) else { return false }
        return try await api.files(tree: try await api.treeSHA(of: head))[manifest] != nil
    }

    /// O que este aparelho tem trancado e vai para o repositório.
    private func local() -> [String: Data] {
        var out: [String: Data] = [:]
        for path in Cofre.store(root)?.paths() ?? [] where RepoSync.managed(path) && !path.hasSuffix("/") {
            out[path] = vault.data(path)
        }
        return out
    }

    public func pending() -> Int {
        let state = loadState(), mine = local()
        return mine.filter { GitBlob.sha($0.value) != state.base[$0.key]?.plain }.count
            + state.base.keys.filter { mine[$0] == nil && !vault.exists($0) }.count
    }

    public func sync(push: Bool = true) async throws -> Outcome {
        if let running { return try await running.value }
        let task = Task { try await run(push: push) }
        running = task
        defer { running = nil }
        return try await task.value
    }

    private func run(push: Bool) async throws -> Outcome {
        try vault.reseal()
        guard let store = Cofre.store(root) else { throw Failure.locked }
        let info = try await api.info()
        if info.permissions?.push == false { throw GitHubError.forbidden }
        if !info.isPrivate { throw Failure.publicRepository }
        var state = loadState()
        if state.repo != api.repo.description || state.branch != info.defaultBranch {
            state = State(repo: api.repo.description, branch: info.defaultBranch)
        }
        var outcome = Outcome()
        for attempt in 1...3 {
            do {
                try await round(store, &state, &outcome, push: push)
                return outcome
            } catch GitHubError.moved where attempt < 3 {
                continue
            }
        }
        throw GitHubError.moved
    }

    private func round(_ store: SealedStore, _ state: inout State, _ outcome: inout Outcome, push: Bool) async throws {
        let key = store.key
        var head = try await api.head(state.branch)
        if head == nil {
            guard push else { return }
            try await api.createFirstFile(Self.manifest, try key.seal(Self.manifestText, context: Self.manifest),
                                          message: message(1))
            head = try await api.head(state.branch)
        }
        guard let head else { throw GitHubError.server(409) }
        let tree = try await api.treeSHA(of: head)
        var remote: [String: String]?
        var manifestMissing = false
        if head != state.head {
            let files = try await api.files(tree: tree)
            if let sha = files[Self.manifest] {
                let data = try await api.blob(sha)
                guard (try? key.open(data, context: Self.manifest)) == Self.manifestText else { throw Failure.otherKey }
            } else {
                guard !files.keys.contains(where: { $0.hasPrefix(Self.blocks) }) else { throw Failure.otherKey }
                manifestMissing = true
            }
            remote = files.filter { $0.key.hasPrefix(Self.blocks) }
        }
        if let remote {
            try await pull(remote, key, &state, &outcome)
            state.head = head
            try save(state)
        }
        guard push else { return }
        let mine = local()
        var entries: [(path: String, sha: String?)] = []
        var sent: [String: Entry?] = [:]
        if manifestMissing {
            entries.append((Self.manifest, try await api.createBlob(try key.seal(Self.manifestText, context: Self.manifest))))
        }
        for path in Set(mine.keys).union(state.base.keys).sorted() {
            let name = Self.blocks + key.name(for: path)
            if let data = mine[path] {
                let plain = GitBlob.sha(data)
                guard state.base[path]?.plain != plain else { continue }
                let blob = try key.pack(data, path: path)
                let sha = try await api.createBlob(blob)
                entries.append((name, sha))
                sent[path] = Entry(plain: plain, blob: sha)
            } else if !vault.exists(path) {
                // quem só deixou de ser privado continua lá: o outro aparelho não pode perder a cópia
                entries.append((name, nil))
                sent[path] = Entry?.none
            }
        }
        guard !entries.isEmpty else { return }
        let newTree = try await api.createTree(base: tree, entries: entries)
        let commit = try await api.createCommit(message(entries.count), tree: newTree, parent: head)
        try await api.move(state.branch, to: commit)
        for (path, entry) in sent { state.base[path] = entry }
        state.head = commit
        try save(state)
        outcome.pushed += sent.count
    }

    /// Só decifra o que mudou lá.
    private func pull(_ remote: [String: String], _ key: CofreKey, _ state: inout State,
                      _ outcome: inout Outcome) async throws {
        var known: [String: String] = [:]
        for path in state.base.keys { known[Self.blocks + key.name(for: path)] = path }
        for (name, sha) in remote.sorted(by: { $0.key < $1.key }) {
            if let path = known[name], state.base[path]?.blob == sha { continue }
            let blob = try await api.blob(sha)
            let id = String(name.dropFirst(Self.blocks.count))
            // bloco adulterado, trocado de nome ou de fora das pastas do app: ignora
            guard let path = key.path(in: blob, named: id), RepoSync.managed(path),
                  let theirs = key.content(in: blob, path: path) else { continue }
            let mine = vault.data(path)
            let plain = GitBlob.sha(theirs)
            if mine != theirs {
                if let mine, GitBlob.sha(mine) != state.base[path]?.plain {
                    // os dois mudaram: fica a do repositório e a daqui vai para "Substituídas"
                    guard SetAside(vault: vault).keep(mine, from: path) else { throw CocoaError(.fileWriteUnknown) }
                    outcome.conflicts.append(path)
                }
                if path.hasSuffix(".md"), mine != nil { try vault.snapshot(path, mine!, now: Date()) }
                try vault.put(theirs, path, secret: true)
                outcome.pulled += 1
            }
            state.base[path] = Entry(plain: plain, blob: sha)
            try save(state)
        }
        for (path, entry) in state.base.sorted(by: { $0.key < $1.key })
            where remote[Self.blocks + key.name(for: path)] == nil {
            if let mine = vault.data(path), GitBlob.sha(mine) == entry.plain {
                if path.hasSuffix(".md") { try vault.remove(path) } else { try vault.erase(path) }
                outcome.pulled += 1
            }
            // editado aqui depois de apagado lá: sobe de novo
            state.base[path] = nil
        }
    }

    /// Nenhum nome de arquivo nas mensagens.
    private func message(_ count: Int) -> String {
        "Kuroe (\(device)): \(count) \(count == 1 ? "arquivo" : "arquivos")"
    }

    private func loadState() -> State {
        vault.data(Self.statePath).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    /// Tem os caminhos das notas: fica trancado como elas.
    private func save(_ state: State) throws {
        try vault.put(JSONEncoder().encode(state), Self.statePath, secret: true)
    }
}
