import Foundation

/// A única porta para ler e gravar arquivos do cofre: decide o que fica trancado.
extension Vault {
    /// Há blocos trancados aqui e não temos a chave.
    public var isLocked: Bool { Cofre.exists(root) && Cofre.store(root) == nil }

    private func file(_ path: String) -> URL { root.appendingPathComponent(path) }

    private func onDisk(_ path: String) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: file(path).path, isDirectory: &folder) && !folder.boolValue
    }

    /// Texto claro vale sobre o bloco: é o mais novo (ou sobrou de uma migração interrompida).
    func data(_ path: String) -> Data? {
        (try? Data(contentsOf: file(path))) ?? Cofre.store(root)?.read(path)
    }

    func exists(_ path: String) -> Bool { onDisk(path) || Cofre.store(root)?.contains(path) == true }

    func modified(_ path: String) -> Date? {
        if onDisk(path) { return (try? FileManager.default.attributesOfItem(atPath: file(path).path))?[.modificationDate] as? Date }
        return Cofre.store(root)?.modified(path)
    }

    /// A regra de área aplicada a um arquivo prestes a ser gravado.
    func isSecret(_ path: String, _ data: Data?) -> Bool {
        if path == FileStore.notesPath || path == RepoSync.conflictsIndex || path == CofreSync.statePath { return true }
        if path.hasPrefix(".aelira/history/") {
            let parts = path.split(separator: "/")
            guard parts.count > 2 else { return false }
            let original = parts[2].replacingOccurrences(of: "__", with: "/")
            // a nota que virou privada leva as versões antigas junto
            return isSecret(original, data) || isSecret(original, self.data(original))
        }
        if path.hasPrefix(RepoSync.conflictsPath + "/") {
            return isSecret(String(path.dropFirst(RepoSync.conflictsPath.count + 1)), data)
        }
        if Area.of(path: path) == .humana { return true }
        let markdown = path.hasSuffix(".md")
        let meta = markdown ? data.map { Frontmatter.parse(String(decoding: $0, as: UTF8.self)).0 } : nil
        if let meta, Area.isPrivate(meta) { return true }
        func privateProject(_ folder: String) -> Bool {
            source(ProjectFile.path(folder)).map { Area.isPrivate(Frontmatter.parse($0).0) } == true
        }
        let parts = path.split(separator: "/").map(String.init)
        if parts.first == "projects", parts.count > 2, path != ProjectFile.path("projects/" + parts[1]) {
            return privateProject("projects/" + parts[1])
        }
        if parts.first == "tasks", let meta {
            if let slug = ProjectFile.value(meta, "project"), privateProject("projects/" + slug) { return true }
            if let id = ProjectFile.value(meta, "project_id").flatMap(UUID.init(uuidString:)),
               projects().contains(where: { $0.project.id == id && privateProject($0.folder) }) { return true }
        }
        // anexo já trancado continua trancado
        return !markdown && Cofre.store(root)?.contains(path) == true
    }

    /// Grava no lugar certo: trancado quando é privado e há cofre, como arquivo nos outros casos.
    func put(_ data: Data, _ path: String, secret: Bool? = nil) throws {
        let store = Cofre.store(root)
        if secret ?? isSecret(path, data) {
            if let store {
                try store.write(data, to: path)
                if onDisk(path) { try FileManager.default.removeItem(at: file(path)) }
                return
            }
            // trancado e sem chave: nunca gravar texto claro no lugar
            if Cofre.exists(root) { throw VaultError.locked }
        }
        try FileManager.default.createDirectory(at: file(path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file(path), options: .atomic)
        try store?.remove(path)
    }

    /// Conteúdo que chegou de fora: texto passa pelo histórico, para a versão anterior não se perder.
    func receive(_ data: Data, _ path: String) throws {
        if path.hasSuffix(".md"), let text = String(data: data, encoding: .utf8), Data(text.utf8) == data {
            try write(path, text, keepEvery: 0)
        } else {
            try put(data, path)
        }
    }

    func erase(_ path: String) throws {
        let sealed = Cofre.store(root)
        if onDisk(path) { try FileManager.default.removeItem(at: file(path)) }
        else if sealed?.contains(path) != true { throw CocoaError(.fileNoSuchFile) }
        try sealed?.remove(path)
    }

    func moveFile(_ path: String, to target: String) throws {
        guard let content = data(path) else { throw CocoaError(.fileNoSuchFile) }
        if !exists(target) {
            try put(content, target)
            try erase(path)
        } else {
            throw VaultError.conflict
        }
    }

    /// Arquivos (do disco e trancados) dentro de `folder`, com o caminho inteiro. Ocultos ficam de fora.
    func files(in folder: String, deep: Bool = true) -> [String] {
        let fm = FileManager.default
        var out: Set<String> = []
        func visible(_ rest: Substring) -> Bool {
            !rest.split(separator: "/").contains { $0.hasPrefix(".") } && (deep || !rest.contains("/"))
        }
        let base = folder.isEmpty ? root : file(folder)
        let prefix = folder.isEmpty ? "" : folder + "/"
        if deep {
            if let walk = fm.enumerator(atPath: base.path) {
                for case let name as String in walk where visible(name[...])
                    && (walk.fileAttributes?[.type] as? FileAttributeType) == .typeRegular {
                    out.insert(prefix + name)
                }
            }
        } else {
            for name in (try? fm.contentsOfDirectory(atPath: base.path)) ?? [] where visible(name[...]) {
                out.insert(prefix + name)
            }
        }
        for path in Cofre.store(root)?.paths() ?? []
            where path.hasPrefix(prefix) && !path.hasSuffix("/") && visible(path.dropFirst(prefix.count)) {
            out.insert(path)
        }
        return out.sorted()
    }

    /// Pastas que só existem dentro do cofre.
    func sealedFolders(in folder: String) -> [String] {
        var out: Set<String> = []
        for path in Cofre.store(root)?.paths() ?? [] where path.hasPrefix(folder + "/") {
            var parts = path.split(separator: "/").map(String.init)
            if !path.hasSuffix("/") { parts.removeLast() }
            while parts.count > 1, !parts.contains(where: { $0.hasPrefix(".") || $0 == "assets" }) {
                out.insert(parts.joined(separator: "/"))
                parts.removeLast()
            }
        }
        return Array(out)
    }

    /// Deixa cada arquivo no lugar que a regra pede. Na primeira vez é a migração de `human/`:
    /// primeiro tranca e confere tudo, só então apaga o texto claro. Devolve quantos mudaram.
    @discardableResult
    public func reseal() throws -> Int {
        guard let store = Cofre.store(root) else {
            if Cofre.exists(root) { throw VaultError.locked }
            return 0
        }
        let areas = AreaMap(vault: self)
        var map = areas
        var paths = Set(store.paths().filter { !$0.hasSuffix("/") })
        for folder in RepoSync.folders { paths.formUnion(files(in: folder)) }
        var content: [String: Data] = [:]
        for path in paths {
            guard let data = data(path) else { continue }
            content[path] = data
            map.claim(from: path, data: data, vault: self)
        }
        var lock: [String] = [], open: [String] = []
        for (path, data) in content {
            // o que está em `.aelira/` segue a nota de origem, não a pasta onde está
            let secret = path.hasPrefix(".aelira/") ? isSecret(path, data) : map.of(path, data: data) == .humana
            if secret, onDisk(path) { lock.append(path) }
            else if !secret, !onDisk(path) { open.append(path) }
        }
        // o que o app guarda por fora: versões antigas, cópias de conflito e o texto das revisões
        for base in [".aelira/history", RepoSync.conflictsPath] {
            guard let walk = FileManager.default.enumerator(atPath: file(base).path) else { continue }
            for case let name as String in walk {
                let path = base + "/" + name
                guard onDisk(path), let data = data(path), isSecret(path, data) else { continue }
                content[path] = data
                lock.append(path)
            }
        }
        for path in [FileStore.notesPath, CofreSync.statePath] where onDisk(path) {
            content[path] = data(path)
            lock.append(path)
        }
        for path in lock {
            guard let data = content[path] else { continue }
            // o bloco difere do texto claro: a versão trancada fica no histórico antes
            if let old = store.read(path), old != data, path.hasSuffix(".md") { try snapshot(path, old, now: Date()) }
            try store.write(data, to: path)
        }
        for path in lock { try FileManager.default.removeItem(at: file(path)) }
        for path in open {
            guard let data = content[path] else { continue }
            try put(data, path, secret: false)
        }
        try sealFolders(store)
        return lock.count + open.count
    }

    /// Os nomes das pastas de "Minha área" e do histórico também saem do disco.
    private func sealFolders(_ store: SealedStore) throws {
        let fm = FileManager.default
        for base in [StudioFolder.mine.rawValue, ".aelira/history", RepoSync.conflictsPath] {
            let names = (fm.enumerator(atPath: file(base).path)?.allObjects as? [String]) ?? []
            // das mais fundas para as de cima
            for name in names.sorted(by: { $0.count > $1.count }) {
                let path = base + "/" + name
                var isFolder: ObjCBool = false
                guard fm.fileExists(atPath: file(path).path, isDirectory: &isFolder), isFolder.boolValue,
                      (try? fm.contentsOfDirectory(atPath: file(path).path))?.allSatisfy({ $0 == ".DS_Store" }) == true
                else { continue }
                if base == StudioFolder.mine.rawValue, !name.split(separator: "/").contains("assets") {
                    try store.write(Data(), to: path + "/")
                }
                try fm.removeItem(at: file(path))
            }
        }
    }
}
