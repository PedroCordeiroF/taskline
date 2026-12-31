import Foundation

// Modelos do vault (arquivos `.md`).

/// Data sem hora ("2026-01-31"). Ordena como texto.
public struct Day: Hashable, Comparable, Codable, Sendable {
    public let value: String
    public init(_ value: String) { self.value = value }
    public init(date: Date, timeZone: TimeZone = .app) {
        let c = Calendar.app(timeZone).dateComponents([.year, .month, .day], from: date)
        value = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    public init(from decoder: Decoder) throws { value = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
    public static func < (a: Day, b: Day) -> Bool { a.value < b.value }

    /// "2026-12-29" vira "29 dez 2026". Devolve nil se o texto não for uma data.
    public var readable: String? {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, let year = Int(parts[0]), let month = Int(parts[1]),
              let day = Int(parts[2]), (1...12).contains(month), (1...31).contains(day),
              Day(date: date(minute: 720)).value == String(format: "%04d-%02d-%02d", year, month, day) else { return nil }
        let months = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]
        return "\(day) \(months[month - 1]) \(year)"
    }

    /// Instante às `minute` minutos depois da meia-noite desse dia.
    public func date(minute: Int = 0, timeZone: TimeZone = .app) -> Date {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        var c = DateComponents()
        c.year = parts.count > 0 ? parts[0] : 2000
        c.month = parts.count > 1 ? parts[1] : 1
        c.day = parts.count > 2 ? parts[2] : 1
        c.hour = minute / 60
        c.minute = minute % 60
        return Calendar.app(timeZone).date(from: c) ?? Date(timeIntervalSince1970: 0)
    }

    public func adding(days: Int, timeZone: TimeZone = .app) -> Day {
        let base = date(minute: 720, timeZone: timeZone)
        let next = Calendar.app(timeZone).date(byAdding: .day, value: days, to: base) ?? base
        return Day(date: next, timeZone: timeZone)
    }
}

extension TimeZone {
    /// Mesmo fuso usado pelas regras do banco.
    public static let app = TimeZone(identifier: "America/Sao_Paulo") ?? .current
}

extension Calendar {
    public static func app(_ timeZone: TimeZone = .app) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.firstWeekday = 2
        return c
    }
}

public enum TaskStatus: String, Codable, CaseIterable, Sendable {
    case todo, doing, done, canceled

    /// Nome na tela: a única fonte (lista, filtro, chips e tela da tarefa).
    public var title: String {
        switch self {
        case .todo: return "A fazer"
        case .doing: return "Em andamento"
        case .done: return "Feita"
        case .canceled: return "Cancelada"
        }
    }

    /// Filtros salvos por versões antigas usavam "Fazendo" e "Feito".
    public static func canonicalTitle(_ name: String) -> String {
        switch name {
        case "Fazendo": return doing.title
        case "Feito": return done.title
        default: return name
        }
    }
}
public enum Priority: String, Codable, CaseIterable, Sendable { case low, medium, high }
public enum AgentState: String, Codable, CaseIterable, Sendable {
    case mine
    case withAgent = "with_agent"
    case awaitingOK = "awaiting_ok"
}
public enum ProjectStatus: String, Codable, CaseIterable, Sendable {
    case new, planned
    case onHold = "on_hold"
    case doing, ongoing, done
}
public enum RecurUnit: String, Codable, CaseIterable, Sendable { case hours, days, weeks, months, years }

public struct Project: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var status: ProjectStatus
    /// Nome de um token de cor (ver TLPalette).
    public var color: String
    public var tags: [String]
    public var startDate: Day?
    public var dueDate: Day?
    public var endDate: Day?
    public var archivedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, name, status, color, tags
        case startDate = "start_date", dueDate = "due_date", endDate = "end_date", archivedAt = "archived_at"
    }

    public init(id: UUID = UUID(), name: String, status: ProjectStatus = .doing, color: String = "lime", tags: [String] = []) {
        self.id = id
        self.name = name
        self.status = status
        self.color = color
        self.tags = tags
    }
}

/// Linha de `tasks`. `TaskItem` para não colidir com o `Task` do Swift.
public struct TaskItem: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var projectID: UUID?
    public var parentID: UUID?
    public var title: String
    public var description: String
    public var status: TaskStatus
    public var priority: Priority
    public var pinned: Bool
    public var dueDate: Day?
    public var dueTime: String?
    public var scheduledAt: Date?
    public var durationMin: Int?
    public var position: Double
    public var recurInterval: Int?
    public var recurUnit: RecurUnit?
    public var location: String?
    public var meetingURL: String?
    public var remindAt: Date?
    public var archivedAt: Date?
    public var deletedAt: Date?
    public var completedAt: Date?
    public var createdAt: Date?
    public var agentName: String?
    public var agentState: AgentState?
    public var source: String
    public var externalRef: String?
    /// Cor própria da tarefa (token da TLPalette). Preenchida, destaca o cartão.
    public var color: String?
    /// Responsável: `eu`, um agente ou texto livre.
    public var assignee: String?

    enum CodingKeys: String, CodingKey {
        case id, title, description, status, priority, pinned, position, location, source, color, assignee
        case projectID = "project_id", parentID = "parent_id", dueDate = "due_date", dueTime = "due_time"
        case scheduledAt = "scheduled_at", durationMin = "duration_min"
        case recurInterval = "recur_interval", recurUnit = "recur_unit", meetingURL = "meeting_url"
        case remindAt = "remind_at", archivedAt = "archived_at", deletedAt = "deleted_at"
        case completedAt = "completed_at", createdAt = "created_at"
        case agentName = "agent_name", agentState = "agent_state", externalRef = "external_ref"
    }

    public init(id: UUID = UUID(), title: String, status: TaskStatus = .todo, priority: Priority = .medium,
                pinned: Bool = false, dueDate: Day? = nil, projectID: UUID? = nil) {
        self.id = id
        self.title = title
        self.description = ""
        self.status = status
        self.priority = priority
        self.pinned = pinned
        self.dueDate = dueDate
        self.projectID = projectID
        self.position = 0
        self.source = "app"
    }

    public var isOpen: Bool { (status == .todo || status == .doing) && archivedAt == nil && deletedAt == nil }
}

public struct ChecklistItem: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var taskID: UUID
    public var title: String
    public var done: Bool
    public var position: Double
    enum CodingKeys: String, CodingKey { case id, title, done, position, taskID = "task_id" }
    public init(id: UUID = UUID(), taskID: UUID, title: String, done: Bool = false, position: Double = 0) {
        self.id = id
        self.taskID = taskID
        self.title = title
        self.done = done
        self.position = position
    }
}

/// Anexos da v1: somente links.
public struct TaskAttachment: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var taskID: UUID
    public var kind: String
    public var name: String
    public var url: String
    enum CodingKeys: String, CodingKey { case id, kind, name, url, taskID = "task_id" }
    public init(id: UUID = UUID(), taskID: UUID, name: String, url: String) {
        self.id = id
        self.taskID = taskID
        self.kind = "link"
        self.name = name
        self.url = url
    }
}

public struct AgentProposal: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case schedule = "agendar", create = "criar", deadline = "prazo" }
    public enum Status: String, Codable, Sendable { case pending, accepted, edited, discarded }
    public var id: UUID
    public var agent: String
    public var kind: Kind
    public var payload: JSONObject
    public var reason: String
    public var sourceLabel: String?
    public var taskID: UUID?
    public var status: Status
    public var previous: JSONObject?
    enum CodingKeys: String, CodingKey {
        case id, agent, kind, payload, reason, status, previous
        case sourceLabel = "source_label", taskID = "task_id"
    }
    public init(id: UUID = UUID(), agent: String, kind: Kind, payload: JSONObject, reason: String = "", taskID: UUID? = nil) {
        self.id = id
        self.agent = agent
        self.kind = kind
        self.payload = payload
        self.reason = reason
        self.taskID = taskID
        self.status = .pending
    }
}

public struct DayReview: Codable, Hashable, Sendable {
    public var date: Day
    public var doneCount: Int
    public var pendingCount: Int
    public var note: String
    enum CodingKeys: String, CodingKey { case date, note, doneCount = "done_count", pendingCount = "pending_count" }
    public init(date: Day, doneCount: Int, pendingCount: Int, note: String = "") {
        self.date = date
        self.doneCount = doneCount
        self.pendingCount = pendingCount
        self.note = note
    }
}

public struct DailyBriefing: Codable, Hashable, Sendable {
    public struct News: Codable, Hashable, Sendable {
        public var category: String?
        public var title: String
        public var summary: String?
        public var source: String?
        public var url: String
        public init(category: String?, title: String, summary: String?, source: String?, url: String) {
            self.category = category
            self.title = title
            self.summary = summary
            self.source = source
            self.url = url
        }
    }
    public struct Pending: Codable, Hashable, Sendable {
        public var agent: String
        public var ref: String
        public var title: String
        public var status: String?
        public var nextStep: String?
        enum CodingKeys: String, CodingKey { case agent, ref, title, status, nextStep = "next_step" }
        public init(agent: String, ref: String, title: String, status: String?, nextStep: String?) {
            self.agent = agent
            self.ref = ref
            self.title = title
            self.status = status
            self.nextStep = nextStep
        }
    }
    public struct Payload: Codable, Hashable, Sendable {
        public var summary: String?
        public var agentPending: [Pending]?
        public var news: [News]?
        public var warnings: [String]?
        enum CodingKeys: String, CodingKey { case summary, news, warnings, agentPending = "agent_pending" }
        public init(summary: String?, agentPending: [Pending]?, news: [News]?, warnings: [String]? = nil) {
            self.summary = summary
            self.agentPending = agentPending
            self.news = news
            self.warnings = warnings
        }
    }
    public var date: Day
    public var payload: Payload
    public var readAt: Date?
    enum CodingKeys: String, CodingKey { case date, payload, readAt = "read_at" }
    public init(date: Day, payload: Payload, readAt: Date? = nil) {
        self.date = date
        self.payload = payload
        self.readAt = readAt
    }
    public var isNew: Bool { readAt == nil }
}

/// Linha de `calendar_events_mirror`: só horário e título ou "Ocupado".
public struct CalendarEvent: Identifiable, Codable, Hashable, Sendable {
    public var eventKey: String
    public var title: String
    public var startsAt: Date
    public var endsAt: Date
    public var allDay: Bool
    public var id: String { eventKey }
    enum CodingKeys: String, CodingKey {
        case title, eventKey = "event_key", startsAt = "starts_at", endsAt = "ends_at", allDay = "all_day"
    }
    public init(eventKey: String, title: String, startsAt: Date, endsAt: Date, allDay: Bool = false) {
        self.eventKey = eventKey
        self.title = title
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.allDay = allDay
    }
}

public struct EventPrefs: Codable, Hashable, Sendable {
    public var eventKey: String
    public var remindAt: Date?
    public var anchorStartsAt: Date?
    public var important: Bool
    enum CodingKeys: String, CodingKey {
        case important, eventKey = "event_key", remindAt = "remind_at", anchorStartsAt = "anchor_starts_at"
    }
}

public struct CalendarPref: Codable, Hashable, Sendable {
    public var calendarKey: String
    public var name: String
    public var accountName: String?
    public var mode: CalendarMode
    enum CodingKeys: String, CodingKey { case name, mode, calendarKey = "calendar_key", accountName = "account_name" }
    public init(calendarKey: String, name: String, accountName: String?, mode: CalendarMode) {
        self.calendarKey = calendarKey
        self.name = name
        self.accountName = accountName
        self.mode = mode
    }
}
