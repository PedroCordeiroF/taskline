import Foundation

/// Cores escolhidas para tags e opções. Só o nome da cor é guardado, neste aparelho:
/// um arquivo no cofre levaria o nome de tags de notas privadas para os agentes.
public struct PropertyColors: Equatable, Sendable {
    public private(set) var values: [String: String]
    public init(_ values: [String: String] = [:]) { self.values = values }

    /// Tag vale em qualquer nota; opção vale dentro da própria propriedade.
    public static func key(property: String, value: String) -> String {
        property == "tags" ? "tag:" + value : "opt:" + property + ":" + value
    }

    private static let statusDefaults = ["Rascunho": "slate", "Em andamento": "blue", "Em revisão": "peach",
                                         "Concluído": "mint", "Arquivado": "slate"]

    /// Nome da cor, ou nada quando é "Sem cor".
    public func color(_ property: String, _ value: String) -> String? {
        if let chosen = values[Self.key(property: property, value: value)] {
            return TLPalette.names.contains(chosen) ? chosen : nil
        }
        return property == "status" ? Self.statusDefaults[value] : nil
    }

    public mutating func set(_ color: String?, _ property: String, _ value: String) {
        // "Sem cor" também é uma escolha: não volta para a cor de fábrica
        values[Self.key(property: property, value: value)] = color ?? ""
    }
}

/// O que filtro e agrupamento enxergam de uma nota ou de uma tarefa.
public struct ItemFacts: Equatable, Sendable {
    public var status: String?
    public var priority: String?
    public var assignee: String?
    public var tags: [String]
    public var type: String
    public var isPrivate: Bool
    public var done: Bool

    public init(status: String? = nil, priority: String? = nil, assignee: String? = nil, tags: [String] = [],
                type: String, isPrivate: Bool = false, done: Bool = false) {
        self.status = status
        self.priority = priority
        self.assignee = assignee
        self.tags = tags
        self.type = type
        self.isPrivate = isPrivate
        self.done = done
    }

    public init(_ doc: StudioDoc) {
        let status = doc.meta.text("status")
        self.init(status: status, priority: doc.meta.text("priority").map(Self.priorityName),
                  assignee: doc.meta.text("assignee").map(Assignee.title), tags: doc.tags, type: doc.kind.title,
                  isPrivate: doc.isPrivate, done: status == "Concluído")
    }

    public init(_ task: TaskItem) {
        let status: String
        switch task.status {
        case .todo: status = "A fazer"
        case .doing: status = "Fazendo"
        case .done: status = "Feito"
        case .canceled: status = "Cancelada"
        }
        self.init(status: status, priority: Self.priorityName(task.priority.rawValue),
                  assignee: (task.assignee ?? task.agentName).map(Assignee.title), type: "Tarefa",
                  done: task.status == .done)
    }

    static func priorityName(_ raw: String) -> String {
        ["low": "Baixa", "medium": "Média", "high": "Alta"][raw] ?? raw
    }
}

/// Responsável: "Eu", um agente ou texto livre. No arquivo fica `assignee: eu`.
public enum Assignee {
    public static let me = "eu"
    public static let none = "Sem responsável"
    public static func title(_ value: String) -> String { value.lowercased() == me ? "Eu" : value }
    public static func stored(_ text: String) -> String? {
        let clean = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        if clean.isEmpty { return nil }
        return clean.lowercased() == me ? me : clean
    }
}

public enum FilterField: String, CaseIterable, Codable, Sendable {
    case status = "Status", priority = "Prioridade", assignee = "Responsável", tag = "Tag", type = "Tipo"
    case visibility = "Visibilidade"

    /// Valores que o item tem neste campo.
    public func values(_ facts: ItemFacts) -> [String] {
        switch self {
        case .status: return [facts.status ?? "Sem status"]
        case .priority: return [facts.priority ?? "Sem prioridade"]
        case .assignee: return [facts.assignee ?? Assignee.none]
        case .tag: return facts.tags.isEmpty ? ["Sem tag"] : facts.tags
        case .type: return [facts.type]
        case .visibility: return [facts.isPrivate ? "Privada" : "Compartilhada"]
        }
    }
}

public enum GroupField: String, CaseIterable, Codable, Sendable {
    case none = "Nenhum", status = "Status", priority = "Prioridade", assignee = "Responsável", tag = "Tag"
    case completion = "Conclusão"
}

/// Visão, filtro e grupos de um projeto, guardados neste aparelho.
public struct CollectionPrefs: Codable, Equatable, Sendable {
    public var view: String?
    public var filters: [FilterField: Set<String>] = [:]
    public var group: GroupField = .none
    public var collapsed: Set<String> = []
    public init() {}

    public var count: Int { filters.values.reduce(0) { $0 + $1.count } }

    /// Dentro de um campo vale qualquer um dos escolhidos; entre campos, todos.
    public func matches(_ facts: ItemFacts) -> Bool {
        filters.allSatisfy { field, chosen in chosen.isEmpty || !chosen.isDisjoint(with: field.values(facts)) }
    }

    public mutating func toggle(_ field: FilterField, _ value: String) {
        var chosen = filters[field] ?? []
        if chosen.remove(value) == nil { chosen.insert(value) }
        filters[field] = chosen.isEmpty ? nil : chosen
    }

    public struct Section<Item> {
        public let title: String
        public let items: [Item]
    }

    /// Grupos na ordem em que fazem sentido; "Sem …" fica no fim.
    public func sections<Item>(_ items: [Item], facts: (Item) -> ItemFacts) -> [Section<Item>] {
        guard group != .none else { return [Section(title: "", items: items)] }
        var order: [String] = [], buckets: [String: [Item]] = [:]
        for item in items {
            let it = facts(item)
            let names: [String]
            switch group {
            case .none: names = []
            case .status: names = FilterField.status.values(it)
            case .priority: names = FilterField.priority.values(it)
            case .assignee: names = FilterField.assignee.values(it)
            case .tag: names = FilterField.tag.values(it)
            case .completion: names = [it.done ? "Concluídas" : "Abertas"]
            }
            for name in names {
                if buckets[name] == nil { order.append(name) }
                buckets[name, default: []].append(item)
            }
        }
        let fixed = ["Alta", "Média", "Baixa", "A fazer", "Fazendo", "Rascunho", "Em andamento", "Em revisão",
                     "Concluído", "Feito", "Arquivado", "Cancelada", "Eu", "Abertas", "Concluídas"]
        func rank(_ name: String) -> (Int, Int, String) {
            (name.hasPrefix("Sem ") ? 1 : 0, fixed.firstIndex(of: name) ?? fixed.count, name.lowercased())
        }
        return order.sorted { rank($0) < rank($1) }.map { Section(title: $0, items: buckets[$0] ?? []) }
    }
}

extension StudioDoc {
    public var isFavorite: Bool { meta.text("favorite") == "true" }
}
