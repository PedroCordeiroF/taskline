import Foundation

/// Deixa a pasta local e o repositório iguais, sem nunca sobrescrever um lado calado.
///
/// `.aelira/sync.json` (só neste aparelho) guarda o sha que cada arquivo tinha na última vez em que os
/// dois lados concordaram. O que difere dele aqui é a fila de envio, então ela sobrevive a fechar o app.
public actor RepoSync {
    public static let statePath = ".aelira/sync.json"
    /// Pastas que vão para o repositório. O resto de `.aelira/` fica só no aparelho.
    static let folders = StudioFolder.allCases.map(\.rawValue) + ["assets", "tasks", "habits"]
    /// Versões que perderam um conflito. Ficam só no aparelho: nada em `.aelira/` além do banco sobe.
    public static let conflictsPath = ".aelira/conflicts"
    static let conflictsIndex = conflictsPath + "/index.json"
    static let keepDays = 30
    /// Só vale a versão daqui se ela foi mexida com folga depois de a outra chegar ao repositório.
    static let margin: TimeInterval = 60

    /// Uma versão que saiu de uma pasta e pode voltar.
    public struct Replaced: Codable, Equatable, Sendable, Identifiable {
        /// Onde a cópia está.
        public var id: String
        /// De onde saiu.
        public var path: String
        public var date: Date
        /// Falso para fichas montadas pelo app no primeiro encontro: guardadas, mas sem aviso.
        public var shown: Bool
        public var isPrivate: Bool?
    }

    struct State: Codable {
        var repo = ""
        var branch = ""
        var head = ""
        var base: [String: String] = [:]
        /// Arquivos que já subiram e viraram privados: não sobem nem descem sem o OK da pessoa.
        var retired: [String]?
        /// Arquivos privados que ainda estão no repositório. `nil` enquanto não foi conferido.
        var exposed: [String]?
    }

    public struct Outcome: Equatable, Sendable {
        public var pulled = 0
        public var pushed = 0
        /// Arquivos em que os dois lados mudaram: vale o mais novo e o outro fica em `conflictsPath`.
        public var conflicts: [String] = []
        /// Arquivos que parecem ter chave ou senha e por isso não subiram.
        public var held: [String] = []
        /// Arquivos que eram privados e esperam o OK para voltar a subir.
        public var returning: [String] = []
    }

    /// O que está na pasta, separado por área.
    private struct Scan {
        var areas: AreaMap
        var shared: [String: String] = [:]
        var human: Set<String> = []

        /// Privado aqui, ou privado pelo próprio caminho mesmo sem cópia neste aparelho.
        func hides(_ path: String) -> Bool { human.contains(path) || areas.of(path) == .humana }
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
    public func pending() -> Int { changes().count }

    /// O que mudou aqui desde o último envio. A área humana nunca aparece.
    public func changes() -> [FileChange] {
        var state = loadState()
        let found = scan()
        retire(&state, found)
        return Set(found.shared.keys).union(state.base.keys).sorted().compactMap { path in
            guard found.shared[path] != state.base[path] else { return nil }
            let kind: FileChange.Kind = state.base[path] == nil ? .added : found.shared[path] == nil ? .removed : .modified
            return FileChange(path: path, kind: kind)
        }
    }

    /// Arquivos privados que ainda estão no repositório (atuais; o histórico guarda também os antigos).
    public func exposed() -> [String] { loadState().exposed ?? [] }

    /// Mudanças ainda não enviadas que parecem ter chave ou senha, ou que eram privadas.
    public func suspects() -> [String] {
        let retired = Set(loadState().retired ?? [])
        return changes().filter { change in
            retired.contains(change.path) || read(change.path).map { looksSecret(change, $0) } == true
        }.map(\.path)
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
        purge()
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
        outcome.returning = []
        try FileStore(Vault(root: root)).separateReviewNotes()
        var found = scan()
        retire(&state, found)
        var head = try await api.head(state.branch)
        if head == nil {
            // repositório vazio: o primeiro arquivo precisa da API de conteúdo
            guard push else { return }
            var start: (path: String, data: Data)?
            for path in found.shared.keys.sorted() {
                guard let data = read(path), found.areas.of(path, data: data) == .agentes else { continue }
                if state.retired?.contains(path) == true, !approved.contains(path) {
                    outcome.returning.append(path)
                    continue
                }
                if held(path, data, approved: approved) { outcome.held.append(path) }
                else if start == nil { start = (path, data) }
            }
            guard let (first, data) = start else { return }
            try await api.createFirstFile(first, data, message: note ?? message(1))
            state.base = [first: GitBlob.sha(data)]
            outcome.pushed += 1
            head = try await api.head(state.branch)
            // repositório recém-criado: não há histórico nem nada lá para receber
            state.head = head ?? ""
        }
        guard let head else { throw GitHubError.server(409) }
        let tree = try await api.treeSHA(of: head)
        // pasta apagada inteira não significa "apague o repositório": baixa tudo de novo
        if found.shared.isEmpty, !state.base.isEmpty { (state.head, state.base) = ("", [:]) }
        var remote: [String: String]?
        if head != state.head || state.exposed == nil { remote = try await api.files(tree: tree) }
        if head != state.head, let remote {
            try await pull(remote, head: head, found, &state, &outcome)
            state.head = head
            save(state)
        }
        // um aparelho com versão antiga pode ter mandado o texto das revisões de volta
        try FileStore(Vault(root: root)).separateReviewNotes()
        setAsideLeftovers(state, found)
        // o que chegou agora pode ser privado: separar de novo antes de comparar, ou viraria "apagado aqui"
        found = scan()
        retire(&state, found)
        if let remote {
            state.exposed = remote.keys.filter { Self.managed($0) && found.shared[$0] == nil
                && (found.hides($0) || state.retired?.contains($0) == true) }.sorted()
        }
        save(state)
        let local = found.shared
        let changed = Set(local.keys).union(state.base.keys).filter { local[$0] != state.base[$0] }.sorted()
        guard push, !changed.isEmpty else { return }
        outcome.held = []
        var entries: [(path: String, sha: String?)] = []
        var sent: [String: String?] = [:]
        let retired = Set(state.retired ?? [])
        for path in changed {
            if retired.contains(path), !approved.contains(path) {
                outcome.returning.append(path)
                continue
            }
            if let data = read(path) {
                // virou privado enquanto a rodada acontecia: fica para a próxima separar
                guard found.areas.of(path, data: data) == .agentes else { continue }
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
        state.retired = state.retired?.filter { sent[$0] == nil }
        state.exposed = state.exposed?.filter { sent[$0] == nil }
        save(state)
        outcome.pushed += entries.count
    }

    private func scan() -> Scan {
        var files: [String: Data] = [:]
        for folder in Self.folders {
            guard let walk = FileManager.default.enumerator(atPath: url(folder).path) else { continue }
            for case let name as String in walk {
                let path = folder + "/" + name
                if Self.managed(path), (walk.fileAttributes?[.type] as? FileAttributeType) == .typeRegular,
                   let data = read(path) {
                    files[path] = data
                }
            }
        }
        if let data = read(FileStore.dataPath) { files[FileStore.dataPath] = data }
        let vault = Vault(root: root)
        var out = Scan(areas: AreaMap(vault: vault))
        for (path, data) in files { out.areas.claim(from: path, data: data, vault: vault) }
        for (path, data) in files {
            if out.areas.of(path, data: data) == .humana { out.human.insert(path) }
            else { out.shared[path] = GitBlob.sha(data) }
        }
        return out
    }

    /// O que virou privado sai da base: assim não é enviado, baixado nem tratado como apagado. O que é privado
    /// fora de `human/` fica anotado, para só voltar a subir com o OK da pessoa.
    private func retire(_ state: inout State, _ found: Scan) {
        let gone = state.base.keys.filter { found.hides($0) }
        for path in gone { state.base[path] = nil }
        let marked = Set(gone).union(found.human.filter { Area.of(path: $0) == .agentes })
        guard !marked.isEmpty else { return }
        state.retired = Set(state.retired ?? []).union(marked).sorted()
        if state.exposed != nil, !gone.isEmpty { state.exposed = Set(state.exposed ?? []).union(gone).sorted() }
    }

    /// Tira os arquivos privados do repositório, num commit normal (o histórico continua lá). Antes, garante
    /// uma cópia neste aparelho. Só roda quando a pessoa confirma.
    public func removeExposed() async throws -> Int {
        if let running {
            _ = try? await running.value
            return try await removeExposed()
        }
        let task = Task { try await remove() }
        running = task
        defer { running = nil }
        return try await task.value.pushed
    }

    private func remove() async throws -> Outcome {
        var state = loadState()
        let wanted = Set(state.exposed ?? [])
        guard !wanted.isEmpty, let head = try await api.head(state.branch) else { return Outcome() }
        let tree = try await api.treeSHA(of: head)
        let remote = try await api.files(tree: tree).filter { wanted.contains($0.key) }
        for (path, sha) in remote.sorted(by: { $0.key < $1.key }) {
            let mine = read(path)
            if mine.map(GitBlob.sha) == sha { continue }
            let data = try await api.blob(sha)
            if mine == nil { try write(path, data, expecting: nil) }
            else if !setAside(data, from: path) { throw CocoaError(.fileWriteUnknown) }
        }
        if !remote.isEmpty {
            let entries = remote.keys.sorted().map { (path: $0, sha: String?.none) }
            let newTree = try await api.createTree(base: tree, entries: entries)
            let count = entries.count
            let commit = try await api.createCommit(
                "Kuroe (\(device)): remove \(count) \(count == 1 ? "arquivo privado" : "arquivos privados")",
                tree: newTree, parent: head)
            try await api.move(state.branch, to: commit)
        }
        state = loadState()
        state.retired = Set(state.retired ?? []).union(remote.keys).sorted()
        state.exposed = []
        save(state)
        var outcome = Outcome()
        outcome.pushed = remote.count
        return outcome
    }

    private func pull(_ tree: [String: String], head: String, _ found: Scan, _ state: inout State,
                      _ outcome: inout Outcome) async throws {
        let retired = Set(state.retired ?? [])
        let remote = tree.filter { Self.managed($0.key) && !found.hides($0.key) && !retired.contains($0.key) }
        let local = found.shared
        // `head` só é gravado quando uma rodada inteira termina: um primeiro encontro cortado continua sendo um
        let first = state.head.isEmpty
        var disputed: [String] = []
        for path in Set(remote.keys).union(state.base.keys).sorted() {
            let base = state.base[path], theirs = remote[path], mine = local[path]
            if theirs == base { continue }
            if mine == theirs {
                state.base[path] = theirs
                continue
            }
            if let theirs {
                if mine == nil || mine == base {
                    // apagado aqui e alterado lá: a alteração vence
                    try write(path, try await api.blob(theirs), expecting: mine)
                    outcome.pulled += 1
                } else if path.hasPrefix("habits/log/") {
                    try mergeLogs(path, try await api.blob(theirs), expecting: mine)
                } else if first {
                    // primeiro encontro: vale o repositório, sem comparar datas. Modelo de fábrica e ficha
                    // montada pelo app não são edição de ninguém
                    let quiet = path.hasPrefix("templates/") || Self.generated(path)
                    try replace(path, with: try await api.blob(theirs), expecting: mine, shown: !quiet)
                    if quiet { outcome.pulled += 1 } else { outcome.conflicts.append(path) }
                } else {
                    disputed.append(path)
                    continue
                }
            } else if mine == base {
                try remove(path, expecting: mine)
                outcome.pulled += 1
            }
            // apagado lá e editado aqui: a edição vence e sobe de novo
            state.base[path] = theirs
            // já ficou igual: se a rodada cair agora, o arquivo não volta como "editado aqui"
            save(state)
        }
        try await settle(disputed, remote: remote, local: local, head: head, &state, &outcome)
        if first, !remote.isEmpty {
            try await forgetDeleted(local.filter { remote[$0.key] == nil }, head: head, &outcome)
        }
    }

    /// Histórico para decidir; `nil` quando o GitHub não consegue responder (na dúvida, vale o repositório).
    private func history(_ paths: [String], head: String) async throws -> [String: [GitHubAPI.Version]]? {
        do {
            return try await api.history(paths, from: head)
        } catch GitHubError.server, GitHubError.forbidden, GitHubError.notFound {
            return nil
        }
    }

    /// Os dois lados diferem da base.
    private func settle(_ paths: [String], remote: [String: String], local: [String: String], head: String,
                        _ state: inout State, _ outcome: inout Outcome) async throws {
        guard !paths.isEmpty else { return }
        let found = try await history(paths, head: head)
        for path in paths {
            guard let theirs = remote[path], let mine = local[path] else { continue }
            let versions = found?[path] ?? []
            if versions.contains(where: { $0.blob == mine }) {
                // só parecia conflito: o daqui é uma versão antiga do próprio repositório
                try write(path, try await api.blob(theirs), expecting: mine)
                outcome.pulled += 1
            } else if let arrived = versions.first?.date, let edited = modified(path),
                      edited.timeIntervalSince(arrived) > Self.margin {
                // o daqui é o mais novo: fica e sobe; o do repositório é guardado
                guard setAside(try await api.blob(theirs), from: path) else { throw CocoaError(.fileWriteUnknown) }
                outcome.conflicts.append(path)
            } else {
                try replace(path, with: try await api.blob(theirs), expecting: mine)
                outcome.conflicts.append(path)
            }
            state.base[path] = theirs
            save(state)
        }
    }

    /// Sem base não se sabe o que foi apagado lá: o que o repositório já teve e tirou não volta.
    private func forgetDeleted(_ onlyHere: [String: String], head: String,
                               _ outcome: inout Outcome) async throws {
        let paths = onlyHere.keys.filter { !$0.hasPrefix("habits/log/") }.sorted()
        guard !paths.isEmpty, let found = try await history(paths, head: head) else { return }
        for path in paths {
            guard let mine = onlyHere[path], found[path]?.contains(where: { $0.blob == mine }) == true,
                  let data = read(path), setAside(data, from: path, shown: !Self.generated(path)) else { continue }
            try remove(path, expecting: mine)
            outcome.pulled += 1
        }
    }

    /// Guarda a versão daqui antes de pôr a outra; sem a cópia, nada é sobrescrito.
    private func replace(_ path: String, with data: Data, expecting: String?, shown: Bool = true) throws {
        try unchanged(path, expecting)
        guard let mine = read(path), setAside(mine, from: path, shown: shown) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try write(path, data, expecting: expecting)
    }

    /// Registros de hábito se somam.
    private func mergeLogs(_ path: String, _ theirs: Data, expecting: String?) throws {
        guard let mine = read(path) else { return }
        let merged = HabitFile.renderLogs(Self.merge(HabitFile.parseLogs(String(decoding: mine, as: UTF8.self)),
                                                     HabitFile.parseLogs(String(decoding: theirs, as: UTF8.self))),
                                          month: String((path as NSString).lastPathComponent.dropLast(3)))
        try write(path, Data(merged.utf8), expecting: expecting)
    }

    private func modified(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url(path).path))?[.modificationDate] as? Date
    }

    // MARK: versões substituídas

    private func index() -> [Replaced] {
        read(Self.conflictsIndex).flatMap { try? JSONDecoder().decode([Replaced].self, from: $0) } ?? []
    }

    private func saveIndex(_ list: [Replaced]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        PrivateFile.write(data, to: url(Self.conflictsIndex))
    }

    /// Copia para `conflictsPath`. O nome leva o sha: o mesmo conteúdo nunca vira duas cópias.
    @discardableResult
    private func setAside(_ data: Data, from path: String, shown: Bool = true) -> Bool {
        var original = path
        if let range = original.range(of: Self.leftover, options: .regularExpression) {
            original.removeSubrange(range)
            let ext = (path as NSString).pathExtension
            original += ext.isEmpty ? "" : "." + ext
        }
        let flat = original.replacingOccurrences(of: ".aelira/", with: "") as NSString
        let ext = flat.pathExtension
        let copy = "\(Self.conflictsPath)/\(flat.deletingPathExtension) (\(GitBlob.sha(data).prefix(8)))"
            + (ext.isEmpty ? "" : "." + ext)
        PrivateFile.write(data, to: url(copy))
        guard read(copy) == data else { return false }
        var list = index()
        let visible = shown || list.contains { $0.id == copy && $0.shown }
        list.removeAll { $0.id == copy }
        list.append(Replaced(id: copy, path: original, date: Date(), shown: visible))
        saveIndex(list)
        return true
    }

    /// O que dá para restaurar, do mais recente para o mais antigo.
    public func replaced() -> [Replaced] {
        purge()
        return index().filter(\.shown).sorted { $0.date > $1.date }.map { item in
            var item = item
            item.isPrivate = read(item.id).map { AreaMap(vault: Vault(root: root)).of(item.path, data: $0) == .humana } == true
            return item
        }
    }

    /// Volta uma versão guardada. A que está no lugar é guardada antes, para dar para desfazer.
    public func restore(_ id: String) throws -> Bool {
        guard let item = index().first(where: { $0.id == id }), Self.managed(item.path),
              let data = read(item.id) else { return false }
        let current = read(item.path)
        if let current, current != data {
            guard setAside(current, from: item.path) else { return false }
        }
        if current != data { try write(item.path, data, expecting: current.map(GitBlob.sha)) }
        saveIndex(index().filter { $0.id != id })
        try? FileManager.default.removeItem(at: url(id))
        return true
    }

    /// Apaga cópias com mais de `keepDays` dias.
    func purge(now: Date = Date()) {
        let list = index()
        let limit = now.addingTimeInterval(-Double(Self.keepDays) * 86_400)
        let old = list.filter { $0.date < limit }
        guard !old.isEmpty else { return }
        for item in old { try? FileManager.default.removeItem(at: url(item.id)) }
        saveIndex(list.filter { $0.date >= limit })
    }

    /// Nome das cópias que as versões anteriores criavam ao lado da original.
    private static let leftover = #" \(conflito (Mac|iPhone)( \d+)?\)(\.[^./]+)?$"#

    /// Cópias antigas que nunca subiram saem das pastas em vez de ir para o repositório.
    private func setAsideLeftovers(_ state: State, _ found: Scan) {
        for path in found.shared.keys where state.base[path] == nil
            && path.range(of: Self.leftover, options: .regularExpression) != nil {
            if let data = read(path), setAside(data, from: path) { try? FileManager.default.removeItem(at: url(path)) }
        }
    }

    /// Fichas que o app monta sozinho a partir do banco.
    private static func generated(_ path: String) -> Bool {
        path.hasPrefix("tasks/") || (path.hasPrefix("habits/") && !path.hasPrefix("habits/log/"))
            || (path as NSString).lastPathComponent == ProjectFile.name || path == FileStore.dataPath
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

    private func message(_ count: Int) -> String {
        "Kuroe (\(device)): \(count) \(count == 1 ? "arquivo" : "arquivos")"
    }

    // MARK: disco

    private func url(_ path: String) -> URL { root.appendingPathComponent(path) }

    private func read(_ path: String) -> Data? { try? Data(contentsOf: url(path)) }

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
        var state = read(Self.statePath).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
        // o que deixou de ser enviado (a antiga pasta `conflitos/`) não pode virar "apagado aqui"
        state.base = state.base.filter { Self.managed($0.key) }
        return state
    }

    private func save(_ state: State) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        PrivateFile.write(data, to: url(Self.statePath))
    }
}
