import Foundation

/// A pasta do Estúdio no aparelho. O "Git invisível" da v1 são cópias datadas em `.aelira/history`.
public struct Vault: Sendable {
    public let root: URL
    public init(root: URL) { self.root = root }

    private var fm: FileManager { .default }
    private var internalDir: URL { root.appendingPathComponent(".aelira") }

    public enum VaultError: Error { case badPath, conflict, privateNote, locked }

    private func url(_ path: String) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != ".." && $0 != "." }) else { throw VaultError.badPath }
        return root.appendingPathComponent(path)
    }

    private func makeParent(_ url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    public func source(_ path: String) -> String? {
        (try? url(path)) == nil ? nil : data(path).flatMap { String(data: $0, encoding: .utf8) }
    }

    public func read(_ path: String) -> StudioDoc? {
        var doc = parsed(path)
        let parts = path.split(separator: "/")
        if parts.count > 2, parts[0] == "projects",
           let sheet = source(ProjectFile.path("projects/" + parts[1])) {
            doc?.inPrivateProject = Area.isPrivate(Frontmatter.parse(sheet).0)
        }
        return doc
    }

    private func parsed(_ path: String) -> StudioDoc? { source(path).map { StudioDoc(path: path, source: $0) } }

    /// Nome, data e tamanho de cada arquivo da pasta: muda quando algo é gravado, criado ou apagado,
    /// sem precisar abrir nenhum deles.
    public func fingerprint() -> Int {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: keys) else { return 0 }
        var sum = 0
        for case let file as URL in walk {
            let values = try? file.resourceValues(forKeys: Set(keys))
            var hasher = Hasher()
            hasher.combine(file.path)
            hasher.combine(values?.contentModificationDate)
            hasher.combine(values?.fileSize)
            sum = sum &+ hasher.finalize()
        }
        return sum
    }

    /// O que já foi lido de um arquivo de tarefa; vale enquanto a data e o tamanho não mudarem.
    public struct TaskRefEntry: Sendable {
        let modified: Date
        let size: Int
        let id: UUID?
        let names: [String]
    }

    /// O que cada arquivo de tarefa cita com `[[…]]`: no cabeçalho (`links:`), na descrição ou no checklist.
    public func taskReferences() -> [UUID: [String]] {
        var cache: [String: TaskRefEntry] = [:]
        return taskReferences(cache: &cache)
    }

    /// Igual, mas só abre os arquivos que mudaram desde a última vez.
    public func taskReferences(cache: inout [String: TaskRefEntry]) -> [UUID: [String]] {
        var out: [UUID: [String]] = [:]
        var next: [String: TaskRefEntry] = [:]
        for file in files(in: "tasks", deep: false) where file.hasSuffix(".md") {
            let path = root.appendingPathComponent(file).path
            let attributes = try? fm.attributesOfItem(atPath: path)
            let modified = attributes?[.modificationDate] as? Date ?? self.modified(file) ?? .distantPast
            let size = (attributes?[.size] as? NSNumber)?.intValue ?? -1
            let entry: TaskRefEntry
            if let old = cache[path], old.modified == modified, old.size == size {
                entry = old
            } else {
                var id: UUID?, names: [String] = []
                if let source = source(file), source.contains("[[") {
                    id = Frontmatter.parse(source).0.text("id").flatMap(UUID.init(uuidString:))
                    names = Wikilink.targets(source)
                }
                entry = TaskRefEntry(modified: modified, size: size, id: id, names: names)
            }
            next[path] = entry
            if let id = entry.id, !entry.names.isEmpty { out[id] = entry.names }
        }
        cache = next
        return out
    }

    /// Notas do Estúdio. O `_project.md` fica de fora: ele é a ficha do projeto, lida por `projects()`.
    public func docs() -> [StudioDoc] {
        let names = Dictionary(projects().map { (String($0.folder.dropFirst("projects/".count)), $0.project.name) },
                               uniquingKeysWith: { a, _ in a })
        var out: [StudioDoc] = []
        let hidden = AreaMap(vault: self).folders
        for folder in StudioFolder.allCases {
            for path in files(in: folder.rawValue) where path.hasSuffix(".md") {
                if (path as NSString).lastPathComponent == ProjectFile.name { continue }
                if var doc = parsed(path) {
                    doc.inPrivateProject = hidden.contains { doc.id.hasPrefix($0) }
                    if folder == .projects { doc.projectName = doc.group.flatMap { names[$0] } }
                    out.append(doc)
                }
            }
        }
        return out.sorted { $0.id < $1.id }
    }

    /// Grava, guardando antes a versão anterior. `keepEvery` evita uma cópia a cada tecla.
    public func write(_ path: String, _ text: String, now: Date = Date(), keepEvery: TimeInterval = 120) throws {
        _ = try url(path)
        if let old = source(path), old != text {
            let last = history(path).first?.date
            if last == nil || now.timeIntervalSince(last!) >= keepEvery { try snapshot(path, old, now: now) }
        }
        try put(Data(text.utf8), path)
    }

    public func write(_ doc: StudioDoc, now: Date = Date()) throws { try write(doc.id, doc.source, now: now) }

    /// Tira o documento das pastas; a última versão fica no histórico.
    public func remove(_ path: String, now: Date = Date()) throws {
        _ = try url(path)
        if let old = source(path) { try snapshot(path, old, now: now) }
        try erase(path)
    }

    /// Primeiro nome livre para um título numa pasta.
    public func newPath(in folder: String, title: String) -> String {
        let slug = StudioDoc.slug(title)
        var path = "\(folder)/\(slug).md", n = 2
        while source(path) != nil {
            path = "\(folder)/\(slug)-\(n).md"
            n += 1
        }
        return path
    }

    // MARK: Organizar arquivos e pastas

    /// Todas as subpastas do Estúdio, inclusive as vazias.
    public func directories() -> [String] {
        var out: [String] = []
        for folder in StudioFolder.allCases {
            let base = root.appendingPathComponent(folder.rawValue)
            guard let walk = fm.enumerator(atPath: base.path) else { continue }
            for case let name as String in walk
                where !name.split(separator: "/").contains(where: { $0.hasPrefix(".") || $0 == "assets" }) {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: base.appendingPathComponent(name).path, isDirectory: &isDir), isDir.boolValue {
                    out.append(folder.rawValue + "/" + name)
                }
            }
        }
        return Set(out).union(StudioFolder.allCases.flatMap { sealedFolders(in: $0.rawValue) }).sorted()
    }

    /// Caminho no disco, para "Abrir no Finder".
    public func location(_ path: String) -> URL? { try? url(path) }

    /// Nome de pasta: sem barras nem ponto no começo.
    public static func folderName(_ name: String) -> String? {
        let clean = name.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty || clean.hasPrefix(".") ? nil : String(clean.prefix(60))
    }

    @discardableResult
    public func newFolder(in parent: String, name: String) throws -> String {
        guard let clean = Self.folderName(name) else { throw VaultError.badPath }
        let path = parent + "/" + clean
        let target = try url(path)
        guard !fm.fileExists(atPath: target.path), !directories().contains(path) else { throw VaultError.conflict }
        if Area.of(path: path) == .humana, let store = Cofre.store(root) {
            try store.write(Data(), to: path + "/")
        } else {
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
        }
        return path
    }

    /// Muda o arquivo de lugar levando o histórico junto. Devolve o caminho novo.
    private func relocate(_ path: String, to newPath: String) throws {
        _ = try url(path)
        _ = try url(newPath)
        try moveFile(path, to: newPath)
        try moveHistory(path, to: newPath)
    }

    private func moveHistory(_ path: String, to newPath: String) throws {
        let old = historyFolder(path), new = historyFolder(newPath)
        guard files(in: new).isEmpty else { return }
        for version in files(in: old) { try moveFile(version, to: new + version.dropFirst(old.count)) }
        try? fm.removeItem(at: root.appendingPathComponent(old))
    }

    /// Leva tudo o que está numa pasta, do disco e do cofre.
    private func moveFolder(_ path: String, to target: String) throws {
        let sealed = Cofre.store(root)?.paths().filter { $0.hasPrefix(path + "/") } ?? []
        var isFolder: ObjCBool = false
        if fm.fileExists(atPath: try url(path).path, isDirectory: &isFolder), isFolder.boolValue {
            try fm.moveItem(at: try url(path), to: try url(target))
        }
        guard let store = Cofre.store(root) else { return }
        for old in sealed {
            guard let content = store.read(old) else { continue }
            let new = target + old.dropFirst(path.count)
            if new.hasSuffix("/") { try store.write(content, to: new) } else { try put(content, new) }
            try store.remove(old)
        }
    }

    /// Troca o título (e o nome do arquivo) e atualiza os `[[links]]` que apontavam para ele.
    public func rename(_ path: String, to title: String, now: Date = Date()) throws -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, var doc = read(path) else { throw VaultError.badPath }
        let oldTitle = doc.title
        var newPath = path
        // SKILL.md tem nome fixo: só o título muda
        if doc.fileName != "SKILL.md", StudioDoc.slug(title) != doc.stem {
            newPath = self.newPath(in: doc.directory, title: title)
            try relocate(path, to: newPath)
            doc.id = newPath
        }
        doc.meta["title"] = .text(title)
        if doc.body.hasPrefix("# \(oldTitle)\n") { doc.body = "# \(title)\n" + doc.body.dropFirst(oldTitle.count + 3) }
        try write(doc.id, doc.source, now: now, keepEvery: 0)
        for other in docs() where other.body.contains("[[\(oldTitle)]]") {
            var changed = other
            changed.body = other.body.replacingOccurrences(of: "[[\(oldTitle)]]", with: "[[\(title)]]")
            try write(changed.id, changed.source, now: now, keepEvery: 0)
        }
        return newPath
    }

    public func duplicate(_ path: String) throws -> String {
        guard var doc = read(path) else { throw VaultError.badPath }
        let title = doc.title + " (cópia)"
        doc.meta["title"] = .text(title)
        let copy = newPath(in: doc.directory, title: title)
        try write(copy, doc.source)
        return copy
    }

    /// `includingPrivateImages` só com o OK da pessoa: é o que deixa uma imagem sair de `human/`.
    public func move(_ path: String, to directory: String, includingPrivateImages: Bool = false) throws -> String {
        guard let doc = read(path) else { throw VaultError.badPath }
        guard doc.directory != directory else { return path }
        var name = doc.stem, n = 2
        while source("\(directory)/\(name).md") != nil {
            name = "\(doc.stem)-\(n)"
            n += 1
        }
        let target = "\(directory)/\(name).md"
        // o título não pode depender do nome do arquivo, que pode mudar
        let title = doc.title
        try relocate(path, to: target)
        if name != doc.stem, var moved = read(target), moved.title != title {
            moved.meta["title"] = .text(title)
            try write(target, moved.source)
        }
        try relinkImages(target, was: path, wasPrivate: doc.isPrivate, exposing: includingPrivateImages)
        return target
    }

    /// Renomeia uma subpasta. As pastas principais não mudam.
    public func renameFolder(_ path: String, to name: String) throws -> String {
        var parts = path.split(separator: "/").map(String.init)
        guard parts.count > 1, let clean = Self.folderName(name) else { throw VaultError.badPath }
        parts[parts.count - 1] = clean
        let target = parts.joined(separator: "/")
        guard target != path else { return path }
        let destination = try url(target)
        guard !fm.fileExists(atPath: destination.path), !directories().contains(target) else { throw VaultError.conflict }
        let inside = docs().filter { $0.id.hasPrefix(path + "/") }.map(\.id)
        try moveFolder(path, to: target)
        for id in inside { try? moveHistory(id, to: target + id.dropFirst(path.count)) }
        return target
    }

    /// Exclui uma subpasta; cada nota deixa a última versão no histórico.
    public func removeFolder(_ path: String, now: Date = Date()) throws {
        guard path.split(separator: "/").count > 1 else { throw VaultError.badPath }
        for doc in docs() where doc.id.hasPrefix(path + "/") { try remove(doc.id, now: now) }
        if source(ProjectFile.path(path)) != nil { try remove(ProjectFile.path(path), now: now) }
        for sealed in Cofre.store(root)?.paths() ?? [] where sealed.hasPrefix(path + "/") {
            try Cofre.store(root)?.remove(sealed)
        }
        let folder = try url(path)
        if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
    }

    // MARK: Versões

    public struct Version: Identifiable, Equatable, Sendable {
        public var id: String
        public var date: Date
    }

    private func historyFolder(_ path: String) -> String {
        ".aelira/history/" + path.replacingOccurrences(of: "/", with: "__")
    }

    private func snapshot(_ path: String, _ text: String, now: Date) throws {
        try snapshot(path, Data(text.utf8), now: now)
    }

    func snapshot(_ path: String, _ data: Data, now: Date) throws {
        let file = historyFolder(path) + "/" + String(format: "%015.3f.md", now.timeIntervalSince1970)
        try put(data, file)
    }

    public func history(_ path: String) -> [Version] {
        let names = files(in: historyFolder(path), deep: false).map { ($0 as NSString).lastPathComponent }
        return names.compactMap { name in
            Double(name.dropLast(3)).map { Version(id: name, date: Date(timeIntervalSince1970: $0)) }
        }.sorted { $0.date > $1.date }
    }

    public func versionText(_ path: String, _ version: Version) -> String? {
        source(historyFolder(path) + "/" + version.id)
    }

    public func restore(_ path: String, _ version: Version, now: Date = Date()) throws {
        guard let text = versionText(path, version) else { return }
        try write(path, text, now: now, keepEvery: 0)
    }

    // MARK: Propostas das IAs

    private static let proposalsFolder = ".aelira/proposals"

    public func proposals() -> [Proposal] {
        return files(in: Self.proposalsFolder, deep: false).compactMap { path in
            data(path).flatMap { try? JSONDecoder().decode(Proposal.self, from: $0) }
        }.sorted { $0.created < $1.created }
    }

    public func save(_ proposal: Proposal) throws {
        let secret = isSecret(proposal.target, Data(proposal.proposed.utf8)) || read(proposal.target)?.isPrivate == true
        try put(JSONEncoder().encode(proposal), Self.proposalsFolder + "/" + proposal.id.uuidString + ".json", secret: secret)
    }

    public func discard(_ proposal: Proposal) {
        try? erase(Self.proposalsFolder + "/" + proposal.id.uuidString + ".json")
    }

    /// Aceita. Se a pessoa mexeu no arquivo depois, só grava com `force` (a versão dela fica no histórico).
    public func accept(_ proposal: Proposal, edited: String? = nil, force: Bool = false, now: Date = Date()) throws {
        if proposal.conflicts(with: source(proposal.target)), !force { throw VaultError.conflict }
        try write(proposal.target, edited ?? proposal.proposed, now: now, keepEvery: 0)
        discard(proposal)
    }

    // MARK: Envio a agentes (v1: fica na caixa de saída, sem chamar serviço)

    public func send(subject: String, request: String, pack: ContextPack, now: Date = Date()) throws -> String {
        // última barreira: nota pessoal não sai daqui, venha de onde vier o pedido
        func isPrivate(_ id: String) -> Bool { Area.of(path: id) == .humana || read(id)?.isPrivate == true }
        guard !isPrivate(subject) else { throw VaultError.privateNote }
        let list = pack.included.filter { !isPrivate($0.id) }.map { "- \($0.id)" }.joined(separator: "\n")
        let text = "# Pedido\n\n\(request)\n\n## Sobre\n\n\(subject)\n\n## Contexto enviado\n\n\(list)\n"
        let path = ".aelira/outbox/\(Int(now.timeIntervalSince1970))-\(StudioDoc.slug(subject)).md"
        let file = root.appendingPathComponent(path)
        try makeParent(file)
        try Data(text.utf8).write(to: file, options: .atomic)
        return path
    }

    /// Bytes de uma imagem da nota: ao lado dela, na raiz do vault ou em `assets/`.
    public func image(_ path: String, from note: String) -> Data? {
        imagePath(path, from: note).flatMap { data($0) }
    }

    /// Desenho ou anexo dentro de `assets/`.
    public func asset(_ path: String) -> String? { path.hasPrefix("assets/") ? source(path) : nil }
}
