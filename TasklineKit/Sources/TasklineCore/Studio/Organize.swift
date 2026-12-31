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
    public var project: String?
    /// "Atrasado", "Hoje", "Próximos 7 dias" ou "Depois".
    public var due: String?
    /// Propriedades próprias do cofre.
    public var custom: [String: [String]] = [:]

    public static let customPrefix = "prop:"
    /// O que já tem filtro próprio, é do app ou não é um valor para escolher.
    private static let standardKeys: Set<String> = ["type", "title", "project", "status", "priority", "assignee",
                                                    "tags", "visibility", "favorite", "width", "due", "rev", "created",
                                                    "updated", "review", "uses", PropertyNames.hiddenKey]

    public static func dueBucket(_ due: Day, today: Day) -> String {
        if due < today { return "Atrasado" }
        if due == today { return "Hoje" }
        return due <= today.adding(days: 7) ? "Próximos 7 dias" : "Depois"
    }

    /// Valores que o item tem numa propriedade do filtro.
    public func values(_ field: String) -> [String] {
        switch field {
        case "status": return [status ?? "Sem status"]
        case "priority": return [priority ?? "Sem prioridade"]
        case "assignee": return [assignee ?? Assignee.none]
        case "project": return [project ?? "Sem projeto"]
        case "tag": return tags.isEmpty ? ["Sem tag"] : tags
        case "due": return [due ?? "Sem prazo"]
        case "type": return [type]
        case "visibility": return [isPrivate ? "Privada" : "Compartilhada"]
        default:
            let found = custom[String(field.dropFirst(Self.customPrefix.count))] ?? []
            return found.isEmpty ? ["Vazio"] : found
        }
    }

    public init(status: String? = nil, priority: String? = nil, assignee: String? = nil, tags: [String] = [],
                type: String, isPrivate: Bool = false, done: Bool = false, project: String? = nil,
                due: String? = nil) {
        self.status = status
        self.priority = priority
        self.assignee = assignee
        self.tags = tags
        self.type = type
        self.isPrivate = isPrivate
        self.done = done
        self.project = project
        self.due = due
    }

    public init(_ doc: StudioDoc) { self.init(doc, today: Day(date: Date())) }

    public init(_ doc: StudioDoc, today: Day) {
        let status = doc.meta.text("status")
        self.init(status: status, priority: doc.meta.text("priority").map(Self.priorityName),
                  assignee: doc.meta.text("assignee").map(Assignee.title), tags: doc.tags, type: doc.kind.title,
                  isPrivate: doc.isPrivate, done: status == "Concluído", project: doc.project,
                  due: doc.meta.text("due").map { Self.dueBucket(Day($0), today: today) })
        for key in doc.meta.keys where !Self.standardKeys.contains(key) {
            let values = doc.meta.list(key).filter { !$0.isEmpty }
            // texto longo não é opção de filtro
            if !values.isEmpty, values.allSatisfy({ $0.count <= 60 }) { custom[key] = values }
        }
    }

    public init(_ task: TaskItem) { self.init(task, project: nil, today: Day(date: Date())) }

    public init(_ task: TaskItem, project: String?, today: Day) {
        let status: String
        switch task.status {
        case .todo: status = "A fazer"
        case .doing: status = "Fazendo"
        case .done: status = "Feito"
        case .canceled: status = "Cancelada"
        }
        self.init(status: status, priority: Self.priorityName(task.priority.rawValue),
                  assignee: (task.holder ?? task.assignee).map(Assignee.title), type: "Tarefa",
                  done: task.status == .done, project: project,
                  due: task.dueDate.map { Self.dueBucket($0, today: today) })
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

/// De quem é a tarefa que aparece: minhas, de um agente específico ou todas. Guardado neste aparelho.
public enum AssigneeScope: Hashable, Sendable {
    case all, mine
    case agent(String)

    public var stored: String {
        switch self {
        case .all: return "todos"
        case .mine: return Assignee.me
        case .agent(let name): return "agente:" + name
        }
    }

    public init(stored: String, fallback: AssigneeScope) {
        if stored == "todos" { self = .all }
        else if stored == Assignee.me { self = .mine }
        else if stored.hasPrefix("agente:") { self = .agent(String(stored.dropFirst(7))) }
        else { self = fallback }
    }

    public var title: String {
        switch self {
        case .all: return "Todos"
        case .mine: return "Eu"
        case .agent(let name): return name.prefix(1).uppercased() + name.dropFirst()
        }
    }

    /// Aviso para uma lista que o filtro esvaziou. `nil` quando não há nada escondido.
    public func hiddenNote(_ tasks: [TaskItem]) -> String? {
        guard !tasks.isEmpty, !tasks.contains(where: includes) else { return nil }
        switch self {
        case .all: return nil
        case .mine: return "Nenhuma sua sem hora · \(tasks.count) de agentes"
        case .agent: return "Nenhuma de \(title) sem hora · \(tasks.count) de outros"
        }
    }

    public func includes(_ task: TaskItem) -> Bool {
        switch self {
        case .all: return true
        case .mine: return task.holder == nil
        case .agent(let name): return task.holder?.lowercased() == name.lowercased()
        }
    }

    /// "Todos", "Eu" e quem mais tem tarefa na lista (o escolhido não some do menu quando zera).
    public static func options(_ tasks: [TaskItem], selected: AssigneeScope = .all) -> [AssigneeScope] {
        var names: [String: String] = [:]
        for name in tasks.compactMap(\.holder) { names[name.lowercased()] = names[name.lowercased()] ?? name }
        if case .agent(let name) = selected { names[name.lowercased()] = names[name.lowercased()] ?? name }
        return [.all, .mine] + names.sorted { $0.key < $1.key }.map { .agent($0.value) }
    }
}

extension TaskItem {
    /// Quem está com a tarefa, quando não sou eu. Sem responsável nem agente, é minha.
    public var holder: String? {
        if let assignee, !assignee.isEmpty { return assignee.lowercased() == Assignee.me ? nil : assignee }
        guard let agentName, !agentName.isEmpty, agentState != .mine else { return nil }
        return agentName
    }
}

public enum FilterField: String, CaseIterable, Codable, Sendable {
    case status = "Status", priority = "Prioridade", assignee = "Responsável", tag = "Tag", type = "Tipo"
    case visibility = "Visibilidade"

    /// Identificador no `PropertyFilter`.
    public var id: String { String(describing: self) }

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
    public var filter = PropertyFilter()
    public var group: GroupField = .none
    public var collapsed: Set<String> = []
    public init() {}

    private enum CodingKeys: String, CodingKey { case view, filter, filters, group, collapsed }

    /// Lê também o filtro da v0.6 (`filters`), para ninguém perder o que deixou marcado.
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        view = try box.decodeIfPresent(String.self, forKey: .view)
        group = try box.decodeIfPresent(GroupField.self, forKey: .group) ?? .none
        collapsed = try box.decodeIfPresent(Set<String>.self, forKey: .collapsed) ?? []
        if let saved = try box.decodeIfPresent(PropertyFilter.self, forKey: .filter) {
            filter = saved
        } else if let old = try box.decodeIfPresent([FilterField: Set<String>].self, forKey: .filters) {
            filters = old
        }
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encodeIfPresent(view, forKey: .view)
        try box.encode(filter, forKey: .filter)
        try box.encode(group, forKey: .group)
        try box.encode(collapsed, forKey: .collapsed)
    }

    /// As condições "é" dos campos fixos.
    public var filters: [FilterField: Set<String>] {
        get {
            var out: [FilterField: Set<String>] = [:]
            for field in FilterField.allCases where !filter.values(field.id).isEmpty {
                out[field] = filter.values(field.id)
            }
            return out
        }
        set {
            filter.clear()
            for field in FilterField.allCases {
                for value in (newValue[field] ?? []).sorted() { filter.toggle(field.id, value) }
            }
        }
    }

    /// Valores marcados ao todo.
    public var count: Int { filter.active.reduce(0) { $0 + $1.values.count } }

    public func matches(_ facts: ItemFacts) -> Bool { filter.matches(facts) }

    public mutating func toggle(_ field: FilterField, _ value: String) { filter.toggle(field.id, value) }

    /// Ordem em que os valores fazem sentido; "Sem …" fica no fim.
    public static func rank(_ name: String) -> (Int, Int, String) {
        let fixed = ["Alta", "Média", "Baixa", "A fazer", "Fazendo", "Rascunho", "Em andamento", "Em revisão",
                     "Concluído", "Feito", "Arquivado", "Cancelada", "Atrasado", "Hoje", "Próximos 7 dias", "Depois",
                     "Eu", "Abertas", "Concluídas"]
        return (name.hasPrefix("Sem ") || name == "Vazio" ? 1 : 0, fixed.firstIndex(of: name) ?? fixed.count,
                name.lowercased())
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
        return order.sorted { Self.rank($0) < Self.rank($1) }.map { Section(title: $0, items: buckets[$0] ?? []) }
    }
}

extension StudioDoc {
    public var isFavorite: Bool { meta.text("favorite") == "true" }
}
