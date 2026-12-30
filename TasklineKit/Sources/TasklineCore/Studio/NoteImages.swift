import Foundation

/// Onde ficam as imagens quando a nota muda de lugar ou de privacidade (TL-30).
/// Compartilhada usa `assets/`; privada usa `human/assets/`. Nada sai de `human/` sem um clique da pessoa.
extension NoteAssets {
    public struct Reference: Equatable, Sendable {
        /// Trecho do caminho no texto (NSRange em UTF-16).
        public var range: NSRange
        public var path: String
    }

    private static let patterns: [NSRegularExpression] = [
        #"!\[\[([^\]\|\n]+)"#,
        #"\]\(\s*<([^>\n]+)>"#,
        #"\]\(\s*([^<>\s\n](?:[^()\n]|\([^()\n]*\))*?)(?=\s+"[^"\n]*"\s*\)|\s*\))"#,
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    /// Imagens locais citadas no texto. Endereços da internet e blocos de código ficam de fora.
    public static func references(in text: String, skippingCode: Bool = true) -> [Reference] {
        let ns = text as NSString
        var out: [Reference] = []
        var fenced = false
        var start = 0
        while start < ns.length {
            let line = ns.lineRange(for: NSRange(location: start, length: 0))
            start = NSMaxRange(line)
            if skippingCode, ns.substring(with: line).trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                fenced.toggle()
                continue
            }
            if fenced { continue }
            for pattern in patterns {
                for match in pattern.matches(in: text, range: line) {
                    let range = match.range(at: 1)
                    let path = ns.substring(with: range)
                    let clean = path.removingPercentEncoding ?? path
                    if clean.contains("://") || clean.hasPrefix("data:") { continue }
                    if Markdown.imageTypes.contains((clean as NSString).pathExtension.lowercased()) {
                        out.append(Reference(range: range, path: path))
                    }
                }
            }
        }
        return out.sorted { $0.range.location < $1.range.location }
    }

    /// Caminho de `file` visto de dentro da pasta da nota.
    static func relative(_ file: String, from note: String) -> String {
        link(to: file, from: note, isPrivate: true)
    }
}

/// Imagem de `human/` que uma nota compartilhada usa ou perdeu.
public struct PrivateImage: Equatable, Sendable {
    /// Onde o arquivo está, dentro de `human/`.
    public var file: String
    /// Falso: a nota já perdeu a referência e o arquivo foi achado pelo nome (só copia).
    public var linked: Bool
    public var name: String { (file as NSString).lastPathComponent }
}

extension Vault {
    /// Arquivo que o link da nota aponta, relativo ao vault. Mesma ordem usada para mostrar a imagem.
    public func imagePath(_ path: String, from note: String) -> String? {
        let clean = path.removingPercentEncoding ?? path
        let folder = (note as NSString).deletingLastPathComponent
        // resolve `.` e `..` sem sair do vault
        func normalized(_ raw: String) -> String? {
            var parts: [String] = []
            for part in raw.split(separator: "/") {
                if part == ".." { if parts.isEmpty { return nil }; parts.removeLast() }
                else if part != "." { parts.append(String(part)) }
            }
            return parts.isEmpty ? nil : parts.joined(separator: "/")
        }
        var candidates = [folder + "/" + clean, clean, "assets/" + clean]
        if note.hasPrefix("human/") { candidates.append("human/assets/" + clean) }
        for candidate in candidates.compactMap(normalized) {
            var isDirectory: ObjCBool = false
            if let file = location(candidate), FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory),
               !isDirectory.boolValue { return candidate }
        }
        return nil
    }

    /// Todo `.md` do vault (notas, fichas de projeto, tarefas), fora das pastas ocultas.
    private func markdownFiles() -> [String] {
        guard let walk = FileManager.default.enumerator(atPath: root.path) else { return [] }
        var out: [String] = []
        for case let name as String in walk
            where name.hasSuffix(".md") && !name.split(separator: "/").contains(where: { $0.hasPrefix(".") }) {
            out.append(name)
        }
        return out
    }

    private func isUsed(_ file: String, besides note: String) -> Bool {
        markdownFiles().contains { other in
            guard other != note, let text = source(other) else { return false }
            return NoteAssets.references(in: text, skippingCode: false).contains { imagePath($0.path, from: other) == file }
        }
    }

    /// Primeiro nome livre em `folder`; se já houver um arquivo igual, usa o que existe.
    private func destination(for file: String, in folder: String) throws -> (path: String, exists: Bool) {
        guard let origin = location(file) else { throw VaultError.badPath }
        let data = try Data(contentsOf: origin)
        let name = (file as NSString).lastPathComponent
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var path = "\(folder)/\(name)", n = 2
        while let target = location(path), FileManager.default.fileExists(atPath: target.path) {
            if (try? Data(contentsOf: target)) == data { return (path, true) }
            path = "\(folder)/\(stem)-\(n).\(ext)"
            n += 1
        }
        return (path, false)
    }

    private func copy(_ file: String, into folder: String) throws -> String {
        let target = try destination(for: file, in: folder)
        if !target.exists {
            guard let from = location(file), let to = location(target.path) else { throw VaultError.badPath }
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: from, to: to)
        }
        return target.path
    }

    private func replacing(_ body: String, _ changes: [(NSRange, String)]) -> String {
        let out = NSMutableString(string: body)
        // de trás para frente, para os trechos anteriores não mudarem de lugar
        for (range, new) in changes.sorted(by: { $0.0.location > $1.0.location }) {
            out.replaceCharacters(in: range, with: new)
        }
        return out as String
    }

    private func written(_ link: String, like old: String) -> String {
        old.contains("%") ? link.replacingOccurrences(of: " ", with: "%20") : link
    }

    /// Imagens privadas que iriam junto se a nota fosse para `directory` (nil: fica onde está).
    /// Vazio quando o destino é privado.
    public func privateImages(of path: String, movingTo directory: String? = nil) -> [PrivateImage] {
        guard let doc = read(path) else { return [] }
        let folder = (directory ?? doc.directory).split(separator: "/").first.map(String.init)
        guard folder != StudioFolder.mine.rawValue, doc.meta.text("visibility")?.lowercased() != "private" else { return [] }
        var out: [PrivateImage] = []
        for reference in NoteAssets.references(in: doc.body) {
            let found: PrivateImage?
            if let file = imagePath(reference.path, from: path) {
                found = file.hasPrefix("human/") ? PrivateImage(file: file, linked: true) : nil
            } else {
                let clean = reference.path.removingPercentEncoding ?? reference.path
                let file = "human/assets/" + (clean as NSString).lastPathComponent
                found = location(file).map { FileManager.default.fileExists(atPath: $0.path) } == true
                    ? PrivateImage(file: file, linked: false) : nil
            }
            if let found, !out.contains(where: { $0.file == found.file }) { out.append(found) }
        }
        return out
    }

    /// Ajusta os links (e os arquivos) depois que a nota mudou de lugar ou de privacidade.
    /// `exposing` é o OK da pessoa para tirar imagens de `human/`.
    public func relinkImages(_ path: String, was oldPath: String, wasPrivate: Bool, exposing: Bool,
                             keepingOriginals: Bool = false, now: Date = Date()) throws {
        guard var doc = read(path) else { throw VaultError.badPath }
        let moved = path != oldPath
        var changes: [(NSRange, String)] = []
        var done: [String: String] = [:]
        var leaving: [String] = []

        /// Leva o arquivo para a pasta certa; o original só sai se ninguém mais usar.
        func transfer(_ file: String, to folder: String, keep: Bool) throws -> String {
            if let target = done[file] { return target }
            let managed = file.hasPrefix("assets/") || file.hasPrefix("human/assets/")
            let used = keepingOriginals || keep || !managed || isUsed(file, besides: path)
            let target = try copy(file, into: folder)
            done[file] = target
            if !used { leaving.append(file) }
            return target
        }

        // resolve tudo antes de copiar, senão a própria cópia muda o que o link seguinte aponta
        let references = NoteAssets.references(in: doc.body).map { ($0, imagePath($0.path, from: oldPath)) }
        for (reference, found) in references {
            var new: String?
            if !doc.isPrivate {
                if let file = found, file.hasPrefix("human/") {
                    if exposing {
                        new = try transfer(file, to: "assets", keep: false)
                    } else if moved {
                        // fica em `human/`; o link passa a apontar para onde a cópia entraria
                        let target = "assets/" + (file as NSString).lastPathComponent
                        if imagePath(target, from: path) == nil { new = target }
                    }
                } else if found == nil, exposing {
                    let clean = reference.path.removingPercentEncoding ?? reference.path
                    let file = "human/assets/" + (clean as NSString).lastPathComponent
                    if location(file).map({ FileManager.default.fileExists(atPath: $0.path) }) == true {
                        new = try transfer(file, to: "assets", keep: true)
                    }
                } else if let file = found, moved, imagePath(reference.path, from: path) != file {
                    new = file.hasPrefix("assets/") ? file : NoteAssets.relative(file, from: path)
                }
            } else if let file = found {
                if !file.hasPrefix("human/"), !wasPrivate {
                    new = NoteAssets.relative(try transfer(file, to: "human/assets", keep: false), from: path)
                } else if moved, imagePath(reference.path, from: path) != file {
                    new = NoteAssets.relative(file, from: path)
                }
            }
            if let new, new != reference.path { changes.append((reference.range, written(new, like: reference.path))) }
        }
        if !changes.isEmpty {
            doc.body = replacing(doc.body, changes)
            try write(path, doc.source, now: now, keepEvery: 0)
        }
        // só depois da nota gravada
        for file in leaving { if let url = location(file) { try? FileManager.default.removeItem(at: url) } }
    }

    /// O clique em "Copiar para assets/": traz as imagens que a nota compartilhada usa ou perdeu.
    /// Só copia: o original continua em `human/`, como o aviso diz.
    public func bringImages(_ path: String, now: Date = Date()) throws {
        guard let doc = read(path), !doc.isPrivate else { throw VaultError.privateNote }
        try relinkImages(path, was: path, wasPrivate: false, exposing: true, keepingOriginals: true, now: now)
    }
}
