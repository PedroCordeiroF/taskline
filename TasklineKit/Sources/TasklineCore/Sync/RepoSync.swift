import Foundation

/// Deixa a pasta local e o repositório iguais, sem nunca sobrescrever um lado calado.
///
/// `.aelira/sync.json` (só neste aparelho) guarda o sha que cada arquivo tinha na última vez em que os
/// dois lados concordaram. O que difere dele aqui é a fila de envio, então ela sobrevive a fechar o app.
public actor RepoSync {
    public static let statePath = ".aelira/sync.json"
    /// Pastas que vão para o repositório. O resto de `.aelira/` fica só no aparelho.
    static let folders = StudioFolder.allCases.map(\.rawValue) + ["assets", "tasks", "habits", "conflitos"]

    struct State: Codable {
        var repo = ""
        var branch = ""
        var head = ""
        var base: [String: String] = [:]
        /// Arquivos cuja versão enviada é pessoal. Opcional para ler o estado de versões anteriores.
        var personal: [String]?
    }

    public struct Outcome: Equatable, Sendable {
        public var pulled = 0
        public var pushed = 0
        /// Arquivos em que os dois lados mudaram: as duas versões ficaram guardadas.
        public var conflicts: [String] = []
        /// Arquivos que parecem ter chave ou senha e por isso não subiram.
        public var held: [String] = []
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

    static func managed(_ path: String) -> Bool {
        if path == FileStore.dataPath { return true }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count > 1, folders.contains(String(parts[0])) else { return false }
        return parts.allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") }
    }

    /// Quantos arquivos ainda não subiram.
    public func pending() -> Int {
        let state = loadState(), local = localFiles()
        return Set(local.keys).union(state.base.keys).filter { local[$0] != state.base[$0] }.count
    }

    /// O que mudou aqui desde o último envio.
    public func changes() -> [FileChange] {
        let state = loadState(), local = localFiles()
        return Set(local.keys).union(state.base.keys).sorted().compactMap { path in
            guard local[path] != state.base[path] else { return nil }
            let kind: FileChange.Kind = state.base[path] == nil ? .added : local[path] == nil ? .removed : .modified
            let personal = state.personal?.contains(path) == true
                || read(path).map { FileChange.isPrivate(path, $0) } == true
            return FileChange(path: path, kind: kind, isPrivate: personal)
        }
    }

    /// Mudanças ainda não enviadas que parecem ter chave ou senha.
    public func suspects() -> [String] {
        changes().filter { change in read(change.path).map { looksSecret(change, $0) } == true }.map(\.path)
    }

    private func looksSecret(_ change: FileChange, _ data: Data) -> Bool {
        !change.isImage && SecretScan.looksSecret(String(decoding: data, as: UTF8.self))
    }

    private func held(_ path: String, _ data: Data, approved: Set<String>) -> Bool {
        !approved.contains(path) && looksSecret(FileChange(path: path, kind: .modified), data)
    }

    /// Como o arquivo está no repositório (a versão do último envio). Precisa de rede.
    public func published(_ path: String) async throws -> Data? {
        guard let sha = loadState().base[path] else { return nil }
        return try await api.blob(sha)
    }

    /// Recebe e depois envia. Chamadas simultâneas esperam a mesma rodada.
    /// `push: false` só recebe; `message` é a mensagem do commit escrita pela pessoa.
    /// `approved`: arquivos com cara de chave que a pessoa mandou enviar assim mesmo.
    public func sync(push: Bool = true, message: String? = nil, approved: Set<String> = []) async throws -> Outcome {
        if let running {
            // um commit pedido não pode se confundir com a rodada automática
            if message == nil { return try await running.value }
            _ = try? await running.value
            return try await sync(push: push, message: message, approved: approved)
        }
        let task = Task { try await run(push: push, note: message, approved: approved) }
        running = task
        defer { running = nil }
        return try await task.value
    }

    private func run(push: Bool, note: String?, approved: Set<String>) async throws -> Outcome {
        let info = try await api.info()
        if info.permissions?.push == false { throw GitHubError.forbidden }
        var state = loadState()
        if state.repo != api.repo.description || state.branch != info.defaultBranch {
            state = State(repo: api.repo.description, branch: info.defaultBranch)
        }
        var outcome = Outcome()
        for attempt in 1...3 {
            do {
                try await round(&state, &outcome, push: push, note: note, approved: approved)
                return outcome
            } catch GitHubError.moved where attempt < 3 {
                continue
            }
        }
        throw GitHubError.moved
    }

    private func round(_ state: inout State, _ outcome: inout Outcome, push: Bool, note: String?,
                       approved: Set<String>) async throws {
        outcome.held = []
        var head = try await api.head(state.branch)
        if head == nil {
            // repositório vazio: o primeiro arquivo precisa da API de conteúdo
            guard push else { return }
            let local = localFiles()
            var found: (path: String, data: Data)?
            for path in local.keys.sorted() {
                guard let data = read(path) else { continue }
                if held(path, data, approved: approved) { outcome.held.append(path) }
                else if found == nil { found = (path, data) }
            }
            guard let (first, data) = found else { return }
            try await api.createFirstFile(first, data, message: note ?? message(1))
            state.base = [first: GitBlob.sha(data)]
            outcome.pushed += 1
            head = try await api.head(state.branch)
        }
        guard let head else { throw GitHubError.server(409) }
        let tree = try await api.treeSHA(of: head)
        // pasta apagada inteira não significa "apague o repositório": baixa tudo de novo
        if localFiles().isEmpty, !state.base.isEmpty { (state.head, state.base) = ("", [:]) }
        if head != state.head {
            try await pull(try await api.files(tree: tree), &state, &outcome)
            state.head = head
            save(state)
        }
        let local = localFiles()
        remember(&state, local)
        let changed = Set(local.keys).union(state.base.keys).filter { local[$0] != state.base[$0] }.sorted()
        guard push, !changed.isEmpty else { return }
        outcome.held = []
        var entries: [(path: String, sha: String?)] = []
        var sent: [String: String?] = [:]
        for path in changed {
            if let data = read(path) {
                if held(path, data, approved: approved) {
                    outcome.held.append(path)
                    continue
                }
                entries.append((path, try await api.createBlob(data)))
                sent[path] = GitBlob.sha(data)
            } else {
                entries.append((path, nil))
                sent[path] = String?.none
            }
        }
        guard !entries.isEmpty else { return }
        let newTree = try await api.createTree(base: tree, entries: entries)
        let commit = try await api.createCommit(note ?? message(entries.count), tree: newTree, parent: head)
        try await api.move(state.branch, to: commit)
        for (path, sha) in sent { state.base[path] = sha }
        state.head = commit
        save(state)
        remember(&state, local)
        outcome.pushed += entries.count
    }

    /// Guarda quais versões enviadas são pessoais, para o selo valer mesmo depois de apagar o arquivo
    /// ou tirar o `visibility: private` dele.
    private func remember(_ state: inout State, _ local: [String: String]) {
        let before = Set(state.personal ?? [])
        let now = state.base.keys.filter { path in
            guard path.hasSuffix(".md") else { return false }
            guard local[path] == state.base[path], let data = read(path) else { return before.contains(path) }
            return FileChange.isPrivate(path, data)
        }.sorted()
        guard now != state.personal else { return }
        state.personal = now
        save(state)
    }

    private func pull(_ tree: [String: String], _ state: inout State, _ outcome: inout Outcome) async throws {
        let remote = tree.filter { Self.managed($0.key) }
        let local = localFiles()
        let first = state.base.isEmpty
        for path in Set(remote.keys).union(state.base.keys).sorted() {
            let base = state.base[path], theirs = remote[path], mine = local[path]
            if theirs == base { continue }
            if mine == theirs {
                state.base[path] = theirs
                continue
            }
            // no primeiro encontro, o modelo de fábrica cede ao que já está no repositório
            let untouched = mine == base || (first && path.hasPrefix("templates/"))
            guard let theirs else {
                if untouched { try remove(path, expecting: mine) ; outcome.pulled += 1 }
                state.base[path] = nil
                continue
            }
            if mine == nil {
                // apagado aqui e alterado lá: a alteração vence
                try write(path, try await api.blob(theirs), expecting: nil)
                outcome.pulled += 1
            } else if untouched {
                try write(path, try await api.blob(theirs), expecting: mine)
                outcome.pulled += 1
            } else {
                try keepBoth(path, theirs: try await api.blob(theirs), expecting: mine)
                outcome.conflicts.append(path)
            }
            state.base[path] = theirs
        }
    }

    /// Os dois mudaram: registros de hábito se somam; o resto fica em dois arquivos.
    private func keepBoth(_ path: String, theirs: Data, expecting: String?) throws {
        guard let mine = read(path) else { return }
        if path.hasPrefix("habits/log/") {
            let merged = HabitFile.renderLogs(Self.merge(HabitFile.parseLogs(String(decoding: mine, as: UTF8.self)),
                                                         HabitFile.parseLogs(String(decoding: theirs, as: UTF8.self))),
                                              month: String((path as NSString).lastPathComponent.dropLast(3)))
            try write(path, Data(merged.utf8), expecting: expecting)
            return
        }
        try write(conflictPath(path), mine, expecting: nil)
        try write(path, theirs, expecting: expecting)
    }

    static func merge(_ mine: [HabitLog], _ theirs: [HabitLog]) -> [HabitLog] {
        var out: [String: HabitLog] = [:]
        for log in theirs + mine {
            let key = "\(log.date)|\(log.habitID.uuidString)"
            guard let other = out[key] else {
                out[key] = log
                continue
            }
            // o mais novo aqui vale, somando o que só o outro aparelho registrou
            var merged = log
            merged.value = max(log.value, other.value)
            merged.skipped = merged.value == 0 && (log.skipped || other.skipped)
            merged.appliedOps = Array(Set(log.appliedOps).union(other.appliedOps)).sorted { $0.uuidString < $1.uuidString }
            out[key] = merged
        }
        return out.sorted { $0.key < $1.key }.map(\.value)
    }

    /// Notas ganham a cópia ao lado; tarefas e fichas vão para `conflitos/` para não duplicar o item.
    private func conflictPath(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        let ext = (name as NSString).pathExtension, stem = (name as NSString).deletingPathExtension
        let note = StudioFolder.allCases.contains { path.hasPrefix($0.rawValue + "/") } && name != ProjectFile.name
        let folder = note ? (path as NSString).deletingLastPathComponent
            : ("conflitos/" + (path as NSString).deletingLastPathComponent).replacingOccurrences(of: "/.aelira", with: "")
        var n = 1
        while true {
            let suffix = n == 1 ? "" : " \(n)"
            let file = "\(folder)/\(stem) (conflito \(device)\(suffix))" + (ext.isEmpty ? "" : "." + ext)
            if read(file) == nil { return file }
            n += 1
        }
    }

    private func message(_ count: Int) -> String {
        "Kuroe (\(device)): \(count) \(count == 1 ? "arquivo" : "arquivos")"
    }

    // MARK: disco

    private func url(_ path: String) -> URL { root.appendingPathComponent(path) }

    private func read(_ path: String) -> Data? { try? Data(contentsOf: url(path)) }

    private func localFiles() -> [String: String] {
        var out: [String: String] = [:]
        for folder in Self.folders {
            guard let walk = FileManager.default.enumerator(atPath: url(folder).path) else { continue }
            for case let name as String in walk {
                let path = folder + "/" + name
                if Self.managed(path), (walk.fileAttributes?[.type] as? FileAttributeType) == .typeRegular,
                   let data = read(path) {
                    out[path] = GitBlob.sha(data)
                }
            }
        }
        if let data = read(FileStore.dataPath) { out[FileStore.dataPath] = GitBlob.sha(data) }
        return out
    }

    /// Se o arquivo mudou enquanto baixávamos, para: a próxima rodada trata como conflito.
    private func unchanged(_ path: String, _ expected: String?) throws {
        if read(path).map(GitBlob.sha) != expected { throw GitHubError.moved }
    }

    private func write(_ path: String, _ data: Data, expecting: String?) throws {
        try unchanged(path, expecting)
        let vault = Vault(root: root)
        if path.hasSuffix(".md"), let text = String(data: data, encoding: .utf8), Data(text.utf8) == data {
            // passa pelo cofre para guardar a versão anterior no histórico
            try vault.write(path, text, keepEvery: 0)
        } else {
            try FileManager.default.createDirectory(at: url(path).deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: url(path), options: .atomic)
        }
    }

    private func remove(_ path: String, expecting: String?) throws {
        guard expecting != nil else { return }
        try unchanged(path, expecting)
        if path.hasSuffix(".md") { try Vault(root: root).remove(path) }
        else { try FileManager.default.removeItem(at: url(path)) }
    }

    private func loadState() -> State {
        read(Self.statePath).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    private func save(_ state: State) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        PrivateFile.write(data, to: url(Self.statePath))
    }
}
