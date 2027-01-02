import Foundation

/// Cabeçalho YAML simples de um `.md`: chaves em ordem, valores de texto ou lista.
public struct Frontmatter: Equatable, Sendable {
    public enum Value: Equatable, Sendable {
        case text(String)
        case list([String])
    }
    public private(set) var keys: [String] = []
    private var values: [String: Value] = [:]
    public init() {}

    public subscript(key: String) -> Value? {
        get { values[key] }
        set {
            if let newValue {
                if values[key] == nil { keys.append(key) }
                values[key] = newValue
            } else {
                values[key] = nil
                keys.removeAll { $0 == key }
            }
        }
    }

    /// Ordem das propriedades no arquivo. Chave fora de `order` fica onde estava, no fim.
    public mutating func reorder(_ order: [String]) {
        var seen = Set<String>()
        let first = order.filter { values[$0] != nil && seen.insert($0).inserted }
        keys = first + keys.filter { !seen.contains($0) }
    }

    public func text(_ key: String) -> String? {
        switch values[key] {
        case .text(let value): return value.isEmpty ? nil : value
        case .list(let list): return list.first
        case nil: return nil
        }
    }

    public func list(_ key: String) -> [String] {
        switch values[key] {
        case .list(let list): return list
        case .text(let value): return value.isEmpty ? [] : [value]
        case nil: return []
        }
    }

    /// Separa o cabeçalho do corpo. Sem cabeçalho fechado, tudo é corpo.
    public static func parse(_ source: String) -> (Frontmatter, String) {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return (Frontmatter(), source) }
        var meta = Frontmatter()
        var openList: String?
        for line in lines[1..<end] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- "), let key = openList {
                meta[key] = .list(meta.list(key) + [unquote(String(trimmed.dropFirst(2)))])
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            let raw = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            openList = nil
            if key.isEmpty { continue }
            if raw.isEmpty {
                openList = key
                meta[key] = .list([])
            } else if raw.hasPrefix("["), raw.hasSuffix("]") {
                meta[key] = .list(splitList(String(raw.dropFirst().dropLast())))
            } else {
                meta[key] = .text(unquote(raw))
            }
        }
        var body = lines[(end + 1)...].joined(separator: "\n")
        if body.hasPrefix("\n") { body.removeFirst() }
        return (meta, body)
    }

    public func serialized(body: String) -> String {
        if keys.isEmpty { return body }
        var out = "---\n"
        for key in keys {
            switch values[key]! {
            case .text(let value): out += "\(key): \(Self.quote(value))\n"
            case .list(let list): out += "\(key): [\(list.map { Self.quote($0, inList: true) }.joined(separator: ", "))]\n"
            }
        }
        return out + "---\n\n" + body
    }

    private static func quote(_ value: String, inList: Bool = false) -> String {
        let clean = value.replacingOccurrences(of: "\n", with: " ")
        let special = clean.isEmpty || clean != clean.trimmingCharacters(in: .whitespaces)
            || clean.first.map { "[\"'".contains($0) } == true || (inList && clean.contains(where: { ",]".contains($0) }))
        guard special else { return clean }
        return "\"" + clean.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func unquote(_ raw: String) -> String {
        guard raw.count >= 2, let first = raw.first, first == raw.last, first == "\"" || first == "'" else { return raw }
        let inner = String(raw.dropFirst().dropLast())
        guard first == "\"" else { return inner }
        return inner.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func splitList(_ raw: String) -> [String] {
        var items: [String] = [], current = ""
        var quote: Character?
        var escaped = false
        for c in raw {
            if escaped { current.append(c); escaped = false; continue }
            if c == "\\", quote == "\"" { current.append(c); escaped = true; continue }
            if let q = quote {
                current.append(c)
                if c == q { quote = nil }
            } else if c == "\"" || c == "'" {
                quote = c
                current.append(c)
            } else if c == "," {
                items.append(current)
                current = ""
            } else {
                current.append(c)
            }
        }
        items.append(current)
        return items.map { unquote($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
    }
}

public enum StudioKind: String, CaseIterable, Sendable {
    case note, knowledge, skill, task
    public var title: String {
        switch self {
        case .note: return "Nota"
        case .knowledge: return "Conhecimento"
        case .skill: return "Skill"
        case .task: return "Tarefa"
        }
    }
    public var symbol: String {
        switch self {
        case .note: return "doc.text"
        case .knowledge: return "book"
        case .skill: return "bolt"
        case .task: return "checkmark.circle"
        }
    }
}

/// As pastas do Estúdio. A pasta define quem pode ler e escrever.
public enum StudioFolder: String, CaseIterable, Identifiable, Sendable {
    case mine = "human"
    case projects
    case skills
    case outputs = "agents-outputs"
    case templates
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .mine: return "Minha área"
        case .projects: return "Projetos"
        case .skills: return "Skills e base"
        case .outputs: return "Outputs IA"
        case .templates: return "Modelos"
        }
    }
    public var permission: String {
        switch self {
        case .mine: return "só você"
        case .projects: return "você e IAs"
        case .skills: return "por escopo"
        case .outputs: return "rascunhos"
        case .templates: return "reuso"
        }
    }
    public var symbol: String {
        switch self {
        case .mine: return "lock"
        case .projects: return "folder"
        case .skills: return "bolt"
        case .outputs: return "sparkles"
        case .templates: return "doc.on.doc"
        }
    }
}

/// Um arquivo `.md` do Estúdio. `id` é o caminho relativo.
public struct StudioDoc: Identifiable, Equatable, Sendable {
    public var id: String
    public var meta: Frontmatter
    public var body: String
    /// Nome do `_project.md` da pasta onde a nota está. Não vai para o arquivo.
    public var projectName: String?
    /// A ficha do projeto onde a nota está é privada. Quem lê a pasta preenche.
    public var inPrivateProject = false

    public init(id: String, meta: Frontmatter = Frontmatter(), body: String = "") {
        self.id = id
        self.meta = meta
        self.body = body
    }

    public init(path: String, source: String) {
        let (meta, body) = Frontmatter.parse(source)
        self.init(id: path, meta: meta, body: body)
    }

    public var source: String { meta.serialized(body: body) }
    public var fileName: String { String(id.split(separator: "/").last ?? "") }
    public var stem: String { fileName.hasSuffix(".md") ? String(fileName.dropLast(3)) : fileName }
    public var title: String {
        if let title = meta.text("title") { return title }
        // o caso comum, sem quebrar a nota inteira em linhas
        if body.hasPrefix("# ") {
            var first = body.utf8.prefix { $0 != 10 }
            // arquivo do Windows (CRLF) sem frontmatter
            if first.last == 13 { first = first.dropLast() }
            return String(decoding: first.dropFirst(2), as: UTF8.self)
        }
        if let heading = body.components(separatedBy: .newlines).first(where: { $0.hasPrefix("# ") }) {
            return String(heading.dropFirst(2))
        }
        return stem
    }
    public var folder: StudioFolder {
        StudioFolder(rawValue: String(id.utf8.firstIndex(of: 47).map { id[..<$0] } ?? id[...])) ?? .mine
    }
    /// Caminho da pasta onde o arquivo está.
    public var directory: String { id.utf8.lastIndex(of: 47).map { String(id[..<$0]) } ?? "" }
    /// Subpasta dentro da pasta principal (o nome do projeto, da skill...).
    public var group: String? {
        let parts = id.split(separator: "/")
        return parts.count > 2 ? String(parts[1]) : nil
    }
    public var kind: StudioKind {
        if let kind = meta.text("type").flatMap(StudioKind.init(rawValue:)) { return kind }
        if fileName == "SKILL.md" { return .skill }
        return .note
    }
    /// `global` ou o nome do projeto onde o conhecimento ou a skill vale.
    public var scope: [String] {
        let listed = meta.list("scope")
        if !listed.isEmpty { return listed }
        if let project { return [project] }
        return kind == .knowledge || kind == .skill ? ["global"] : []
    }
    public var project: String? {
        if let project = meta.text("project") { return project }
        return folder == .projects ? projectName ?? group : nil
    }
    public var author: String { meta.text("author") ?? "você" }
    public var tags: [String] { meta.list("tags") }
    public var rev: Int { meta.text("rev").flatMap(Int.init) ?? 1 }
    public var review: Day? { meta.text("review").map { Day($0) } }
    /// Dependências declaradas, `Título@revisão que foi usada`.
    public var uses: [(title: String, rev: Int)] {
        meta.list("uses").map { item in
            let parts = item.split(separator: "@", maxSplits: 1).map(String.init)
            return (parts.first ?? item, parts.count > 1 ? Int(parts[1]) ?? 1 : 1)
        }
    }
    /// Nota pessoal (Minha área ou `visibility: private`): nunca vai para agentes.
    public var isPrivate: Bool { inPrivateProject || Area.of(path: id, meta: meta) == .humana }

    public func applies(to project: String?) -> Bool {
        if scope.contains("global") { return true }
        guard let project else { return false }
        return scope.contains { $0.caseInsensitiveCompare(project) == .orderedSame }
    }

    /// Nome de arquivo seguro a partir de um título.
    public static func slug(_ title: String) -> String {
        // o mesmo nome é perguntado milhares de vezes por tela; dobrar acentos custa caro
        title.utf8.count <= 200 ? slugMemo.value(title, makeSlug) : makeSlug(title)
    }

    private static let slugMemo = KeyedMemo<String>(limit: 2_000_000)

    private static func makeSlug(_ title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
        let words = folded.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let slug = String(words.joined(separator: "-").prefix(48))
        return slug.isEmpty ? "sem-titulo" : slug
    }
}
