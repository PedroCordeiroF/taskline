import Foundation

/// Uma condição do filtro como valor: propriedade, "é / não é" e valores. É a mesma forma que a
/// Siri AI e as consultas futuras usam.
public struct FilterClause: Codable, Equatable, Identifiable, Sendable {
    public var field: String
    public var negated: Bool
    public var values: Set<String>
    public var id: String { field }

    public init(field: String, negated: Bool = false, values: Set<String> = []) {
        self.field = field
        self.negated = negated
        self.values = values
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        field = try box.decode(String.self, forKey: .field)
        negated = try box.decode(Bool.self, forKey: .negated)
        values = try box.decode(Set<String>.self, forKey: .values)
        if field == "status" { values = Set(values.map(TaskStatus.canonicalTitle)) }
    }
}

/// "Ou" dentro da mesma propriedade, "e" entre propriedades.
public struct PropertyFilter: Codable, Equatable, Sendable {
    public private(set) var clauses: [FilterClause] = []
    public init(_ clauses: [FilterClause] = []) { self.clauses = clauses }

    /// Propriedades com algum valor marcado: é o número do botão "Filtrar".
    public var active: [FilterClause] { clauses.filter { !$0.values.isEmpty } }
    public var isEmpty: Bool { active.isEmpty }

    public func values(_ field: String) -> Set<String> { clauses.first { $0.field == field }?.values ?? [] }
    public func isNegated(_ field: String) -> Bool { clauses.first { $0.field == field }?.negated ?? false }

    private mutating func edit(_ field: String, _ change: (inout FilterClause) -> Void) {
        var clause = clauses.first { $0.field == field } ?? FilterClause(field: field)
        change(&clause)
        if let index = clauses.firstIndex(where: { $0.field == field }) {
            clauses[index] = clause
        } else {
            clauses.append(clause)
        }
        // sem valores e sem "não é" não há o que guardar
        clauses.removeAll { $0.values.isEmpty && !$0.negated }
    }

    public mutating func toggle(_ field: String, _ value: String) {
        let value = field == "status" ? TaskStatus.canonicalTitle(value) : value
        edit(field) { if $0.values.remove(value) == nil { $0.values.insert(value) } }
    }

    public mutating func setNegated(_ field: String, _ negated: Bool) { edit(field) { $0.negated = negated } }
    public mutating func clear(_ field: String) { clauses.removeAll { $0.field == field } }
    public mutating func clear() { clauses = [] }

    public func matches(_ facts: ItemFacts) -> Bool {
        active.allSatisfy { clause in
            let hit = !clause.values.isDisjoint(with: facts.values(clause.field))
            return clause.negated ? !hit : hit
        }
    }

    /// Consulta feita por assistente ou agente: nota privada nunca entra.
    public func matchesForAssistant(_ facts: ItemFacts) -> Bool { !facts.isPrivate && matches(facts) }
}

/// Uma propriedade filtrável.
public struct FilterProperty: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var symbol: String

    public init(_ id: String, _ title: String, _ symbol: String) {
        self.id = id
        self.title = title
        self.symbol = symbol
    }

    public static let status = FilterProperty("status", "Status", "circle.lefthalf.filled")
    public static let priority = FilterProperty("priority", "Prioridade", "line.3.horizontal.decrease")
    public static let assignee = FilterProperty("assignee", "Responsável", "person")
    public static let project = FilterProperty("project", "Projeto", "folder")
    public static let tags = FilterProperty("tag", "Tags", "tag")
    public static let due = FilterProperty("due", "Prazo", "calendar")
    public static let type = FilterProperty("type", "Tipo", "square.grid.2x2")
    public static let visibility = FilterProperty("visibility", "Visibilidade", "lock")

    static let builtIn = [status, priority, assignee, project, tags, due, type, visibility]

    /// As de sempre e, depois, as próprias do cofre que aparecem nos itens.
    public static func available(_ facts: [ItemFacts]) -> [FilterProperty] {
        let own = Set(facts.flatMap { $0.custom.keys }).sorted()
        return builtIn + own.map { FilterProperty(ItemFacts.customPrefix + $0, PropertyNames.label($0), "slider.horizontal.3") }
    }

    public static func title(_ id: String) -> String {
        if let found = builtIn.first(where: { $0.id == id }) { return found.title }
        return PropertyNames.label(String(id.dropFirst(ItemFacts.customPrefix.count)))
    }
}

/// Um valor oferecido no filtro e quantos itens o têm.
public struct FilterValue: Equatable, Identifiable, Sendable {
    public var value: String
    public var count: Int
    public var id: String { value }
}

extension PropertyFilter {
    /// Valores que existem nos itens, mais os já marcados (para poder desmarcar). "Sem …" fica no fim.
    public func options(_ field: String, in facts: [ItemFacts]) -> [FilterValue] {
        var counts: [String: Int] = [:]
        for item in facts {
            for value in Set(item.values(field)) { counts[value, default: 0] += 1 }
        }
        for value in values(field) where counts[value] == nil { counts[value] = 0 }
        // "Sem projeto" é o primeiro da lista (TL-51): é onde as tarefas avulsas se escondem
        let loose = field == FilterProperty.project.id ? ItemFacts.noProject : nil
        if let loose, !facts.isEmpty, counts[loose] == nil { counts[loose] = 0 }
        return counts.keys.sorted {
            if ($0 == loose) != ($1 == loose) { return $0 == loose }
            return CollectionPrefs.rank($0) < CollectionPrefs.rank($1)
        }
        .map { FilterValue(value: $0, count: counts[$0] ?? 0) }
    }
}
