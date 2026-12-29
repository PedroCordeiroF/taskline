import Foundation

/// A pasta do Estúdio no aparelho. O "Git invisível" da v1 são cópias datadas em `.aelira/history`.
public struct Vault: Sendable {
    public let root: URL
    public init(root: URL) { self.root = root }

    private var fm: FileManager { .default }
    private var internalDir: URL { root.appendingPathComponent(".aelira") }

    public enum VaultError: Error { case badPath, conflict }

    private func url(_ path: String) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != ".." && $0 != "." }) else { throw VaultError.badPath }
        return root.appendingPathComponent(path)
    }

    private func makeParent(_ url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    public func source(_ path: String) -> String? {
        (try? url(path)).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    public func read(_ path: String) -> StudioDoc? { source(path).map { StudioDoc(path: path, source: $0) } }

    public func docs() -> [StudioDoc] {
        var out: [StudioDoc] = []
        for folder in StudioFolder.allCases {
            let base = root.appendingPathComponent(folder.rawValue)
            guard let walk = fm.enumerator(atPath: base.path) else { continue }
            for case let name as String in walk where name.hasSuffix(".md") {
                if let doc = read(folder.rawValue + "/" + name) { out.append(doc) }
            }
        }
        return out.sorted { $0.id < $1.id }
    }

    /// Grava, guardando antes a versão anterior. `keepEvery` evita uma cópia a cada tecla.
    public func write(_ path: String, _ text: String, now: Date = Date(), keepEvery: TimeInterval = 120) throws {
        let target = try url(path)
        if let old = source(path), old != text {
            let last = history(path).first?.date
            if last == nil || now.timeIntervalSince(last!) >= keepEvery { try snapshot(path, old, now: now) }
        }
        try makeParent(target)
        try Data(text.utf8).write(to: target, options: .atomic)
    }

    public func write(_ doc: StudioDoc, now: Date = Date()) throws { try write(doc.id, doc.source, now: now) }

    /// Tira o documento das pastas; a última versão fica no histórico.
    public func remove(_ path: String, now: Date = Date()) throws {
        let file = try url(path)
        if let old = source(path) { try snapshot(path, old, now: now) }
        try fm.removeItem(at: file)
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

    // MARK: Versões

    public struct Version: Identifiable, Equatable, Sendable {
        public var id: String
        public var date: Date
    }

    private func historyDir(_ path: String) -> URL {
        internalDir.appendingPathComponent("history").appendingPathComponent(path.replacingOccurrences(of: "/", with: "__"))
    }

    private func snapshot(_ path: String, _ text: String, now: Date) throws {
        let file = historyDir(path).appendingPathComponent(String(format: "%015.3f.md", now.timeIntervalSince1970))
        try makeParent(file)
        try Data(text.utf8).write(to: file, options: .atomic)
    }

    public func history(_ path: String) -> [Version] {
        let names = (try? fm.contentsOfDirectory(atPath: historyDir(path).path)) ?? []
        return names.compactMap { name in
            Double(name.dropLast(3)).map { Version(id: name, date: Date(timeIntervalSince1970: $0)) }
        }.sorted { $0.date > $1.date }
    }

    public func versionText(_ path: String, _ version: Version) -> String? {
        try? String(contentsOf: historyDir(path).appendingPathComponent(version.id), encoding: .utf8)
    }

    public func restore(_ path: String, _ version: Version, now: Date = Date()) throws {
        guard let text = versionText(path, version) else { return }
        try write(path, text, now: now, keepEvery: 0)
    }

    // MARK: Propostas das IAs

    private var proposalsDir: URL { internalDir.appendingPathComponent("proposals") }

    public func proposals() -> [Proposal] {
        let names = (try? fm.contentsOfDirectory(atPath: proposalsDir.path)) ?? []
        return names.compactMap { name in
            (try? Data(contentsOf: proposalsDir.appendingPathComponent(name)))
                .flatMap { try? JSONDecoder().decode(Proposal.self, from: $0) }
        }.sorted { $0.created < $1.created }
    }

    public func save(_ proposal: Proposal) throws {
        let file = proposalsDir.appendingPathComponent(proposal.id.uuidString + ".json")
        try makeParent(file)
        try JSONEncoder().encode(proposal).write(to: file, options: .atomic)
    }

    public func discard(_ proposal: Proposal) {
        try? fm.removeItem(at: proposalsDir.appendingPathComponent(proposal.id.uuidString + ".json"))
    }

    /// Aceita. Se a pessoa mexeu no arquivo depois, só grava com `force` (a versão dela fica no histórico).
    public func accept(_ proposal: Proposal, edited: String? = nil, force: Bool = false, now: Date = Date()) throws {
        if proposal.conflicts(with: source(proposal.target)), !force { throw VaultError.conflict }
        try write(proposal.target, edited ?? proposal.proposed, now: now, keepEvery: 0)
        discard(proposal)
    }

    // MARK: Envio a agentes (v1: fica na caixa de saída, sem chamar serviço)

    public func send(subject: String, request: String, pack: ContextPack, now: Date = Date()) throws -> String {
        let list = pack.included.map { "- \($0.id)" }.joined(separator: "\n")
        let text = "# Pedido\n\n\(request)\n\n## Sobre\n\n\(subject)\n\n## Contexto enviado\n\n\(list)\n"
        let path = ".aelira/outbox/\(Int(now.timeIntervalSince1970))-\(StudioDoc.slug(subject)).md"
        let file = root.appendingPathComponent(path)
        try makeParent(file)
        try Data(text.utf8).write(to: file, options: .atomic)
        return path
    }

    /// Desenho ou anexo dentro de `assets/`.
    public func asset(_ path: String) -> String? { path.hasPrefix("assets/") ? source(path) : nil }
}
