import Foundation

/// A área humana trancada em disco (`.aelira/cofre/`). Cada arquivo vira um bloco com nome sem significado;
/// o caminho vai cifrado dentro do próprio bloco, então não há um índice único para corromper.
///
/// Sem chave (quem não ligou o cofre) nada muda: os arquivos continuam como antes.
public enum Cofre {
    static let folder = ".aelira/cofre"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stores: [String: SealedStore] = [:]
    /// De onde vem a chave quando o app (ou um Atalho) acorda e há blocos em disco.
    nonisolated(unsafe) static var loader: @Sendable () -> CofreKey? = {
        KeyStore.load().code.flatMap(CofreKey.init(code:))
    }

    private static func directory(_ root: URL) -> URL { root.appendingPathComponent(folder) }
    private static func id(_ root: URL) -> String { root.standardizedFileURL.path }

    /// Há algo trancado nesta pasta.
    public static func exists(_ root: URL) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: directory(root).path))?.isEmpty == false
    }

    public static func unlock(_ root: URL, key: CofreKey) {
        lock.lock()
        defer { lock.unlock() }
        stores[id(root)] = SealedStore(directory: directory(root), key: key)
    }

    public static func forget(_ root: URL) {
        lock.lock()
        defer { lock.unlock() }
        stores[id(root)] = nil
    }

    static func store(_ root: URL) -> SealedStore? {
        lock.lock()
        defer { lock.unlock() }
        if let found = stores[id(root)] { return found }
        guard exists(root), let key = loader() else { return nil }
        let store = SealedStore(directory: directory(root), key: key)
        // só vale se a chave abre o que já está aqui
        guard store.opensSomething else { return nil }
        stores[id(root)] = store
        return store
    }

    /// A chave abre o que está trancado nesta pasta (ou ela está vazia).
    public static func fits(_ key: CofreKey, root: URL) -> Bool {
        !exists(root) || SealedStore(directory: directory(root), key: key).opensSomething
    }
}

/// Os blocos de uma pasta.
final class SealedStore: @unchecked Sendable {
    let directory: URL
    let key: CofreKey
    private let lock = NSLock()
    private var names: [String: (modified: Date, size: Int, path: String?)] = [:]

    init(directory: URL, key: CofreKey) {
        self.directory = directory
        self.key = key
    }

    private func file(_ path: String) -> URL { directory.appendingPathComponent(key.name(for: path)) }

    func contains(_ path: String) -> Bool { FileManager.default.fileExists(atPath: file(path).path) }

    func read(_ path: String) -> Data? {
        (try? Data(contentsOf: file(path))).flatMap { key.content(in: $0, path: path) }
    }

    /// Grava e confere lendo de volta: quem chama pode apagar o texto claro depois.
    func write(_ data: Data, to path: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let target = file(path)
        try key.pack(data, path: path).write(to: target, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        guard read(path) == data else { throw CocoaError(.fileWriteUnknown) }
    }

    func remove(_ path: String) throws {
        let target = file(path)
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
    }

    func modified(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file(path).path))?[.modificationDate] as? Date
    }

    /// Todos os caminhos trancados. Só abre o cabeçalho dos blocos que mudaram.
    func paths() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        var out: [String] = []
        var seen: [String: (modified: Date, size: Int, path: String?)] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            where !name.hasPrefix(".") {
            let url = directory.appendingPathComponent(name)
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            let modified = attributes?[.modificationDate] as? Date ?? .distantPast
            let size = (attributes?[.size] as? NSNumber)?.intValue ?? -1
            var entry = names[name]
            if entry?.modified != modified || entry?.size != size {
                entry = (modified, size, (try? Data(contentsOf: url)).flatMap { key.path(in: $0, named: name) })
            }
            seen[name] = entry
            if let path = entry?.path { out.append(path) }
        }
        names = seen
        return out
    }

    var opensSomething: Bool { !paths().isEmpty }
}
