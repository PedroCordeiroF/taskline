import Foundation

/// Tipos das propriedades do cabeçalho `.md`, ao estilo Obsidian.
public enum PropertyType: String, CaseIterable, Identifiable, Sendable {
    case text = "Texto", list = "Lista", checkbox = "Caixa", date = "Data", number = "Número", link = "Link de nota"
    public var id: String { rawValue }
    public var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .list: return "tag"
        case .checkbox: return "checkmark.square"
        case .date: return "calendar"
        case .number: return "number"
        case .link: return "link"
        }
    }

    public var emptyValue: Frontmatter.Value {
        switch self {
        case .list: return .list([])
        case .checkbox: return .text("false")
        case .number: return .text("0")
        case .link: return .text("[[]]")
        case .text, .date: return .text("")
        }
    }

    public static func infer(key: String, value: Frontmatter.Value) -> PropertyType {
        if ["tags", "scope", "uses"].contains(key) { return .list }
        guard case .text(let text) = value else { return .list }
        if text == "true" || text == "false" { return .checkbox }
        if text.hasPrefix("[[") && text.hasSuffix("]]") { return .link }
        if text.count == 10, text.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil { return .date }
        if Double(text) != nil { return .number }
        return .text
    }
}

public enum PropertyNames {
    /// Nomes amigáveis; as chaves no arquivo continuam as mesmas.
    public static func label(_ key: String) -> String {
        ["type": "Tipo", "project": "Projeto", "status": "Status", "tags": "Tags", "scope": "Vale em",
         "title": "Título", "created": "Criada em", "updated": "Atualizada em", "rev": "Revisão",
         "review": "Rever em", "author": "Autor", "uses": "Usa", "assignee": "Responsável",
         "priority": "Prioridade", "favorite": "Favorita"][key] ?? key
    }
    /// As propriedades que toda nota de um tipo mostra, preenchidas ou não.
    public static func schema(_ type: String) -> [String] {
        switch type {
        case "knowledge": return ["type", "project", "status", "tags", "scope", "review"]
        case "skill": return ["type", "project", "status", "tags", "scope", "uses"]
        case "diary": return ["type", "tags"]
        default: return ["type", "project", "status", "tags"]
        }
    }
    /// Propriedades que a pessoa tirou desta nota; vale também para o que o tipo mostraria.
    public static let hiddenKey = "hidden"
    /// O que a lista mostra: primeiro o que o arquivo tem, na ordem dele; depois o que o tipo pede
    /// e o padrão ainda vazios. Sem o que foi tirado.
    public static func visible(type: String, keys: [String], hidden: [String]) -> [String] {
        var seen = Set(hidden + ["title", hiddenKey]).subtracting(["type"])
        let first = keys.contains("type") ? [] : ["type"]
        let rest = schema(type) + ["type", "project", "status", "tags", "scope"]
        return (first + keys + rest).filter { seen.insert($0).inserted }
    }

    /// Leva `key` para o lugar de `target`, empurrando para o lado de onde veio.
    public static func moved(_ keys: [String], _ key: String, to target: String) -> [String] {
        guard key != target, let from = keys.firstIndex(of: key), let to = keys.firstIndex(of: target) else { return keys }
        var out = keys
        out.remove(at: from)
        out.insert(key, at: to)
        return out
    }
    public static let types = [("note", "Nota"), ("knowledge", "Conhecimento"), ("skill", "Skill"), ("diary", "Diário")]
    public static let statuses = ["Rascunho", "Em andamento", "Em revisão", "Concluído", "Arquivado"]

    /// Chave nova, sem quebrar o cabeçalho.
    public static func key(_ name: String) -> String? {
        let clean = name.replacingOccurrences(of: ":", with: " ").replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return clean.isEmpty || clean.hasPrefix("-") || clean.hasPrefix("#") ? nil : clean
    }
}
