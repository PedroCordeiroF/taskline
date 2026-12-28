import Foundation

public enum CalendarMode: String, Codable, Sendable { case busy, title }

/// Evento lido no aparelho. Local, link e notas ficam só aqui.
public struct LocalEvent: Hashable, Sendable {
    public var externalID: String
    /// Preenchido só em evento recorrente: a data original da ocorrência.
    public var occurrenceDate: Date?
    public var calendarKey: String
    public var title: String
    public var start: Date
    public var end: Date
    public var allDay: Bool
    public var location: String?
    public var url: URL?
    public var notes: String?

    public init(externalID: String, occurrenceDate: Date? = nil, calendarKey: String, title: String,
                start: Date, end: Date, allDay: Bool = false, location: String? = nil,
                url: URL? = nil, notes: String? = nil) {
        self.externalID = externalID
        self.occurrenceDate = occurrenceDate
        self.calendarKey = calendarKey
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.location = location
        self.url = url
        self.notes = notes
    }

    public var key: String {
        SHA256.hex(externalID + "|" + (occurrenceDate.map { String(Int($0.timeIntervalSince1970)) } ?? ""))
    }
}

/// O que sobe para a nuvem: horário e título ou "Ocupado". Não há campo para mais nada.
public struct MirrorEvent: Codable, Hashable, Sendable {
    public var eventKey: String
    public var calendarKey: String
    public var title: String
    public var startsAt: Date
    public var endsAt: Date
    public var allDay: Bool
    enum CodingKeys: String, CodingKey {
        case title, eventKey = "event_key", calendarKey = "calendar_key"
        case startsAt = "starts_at", endsAt = "ends_at", allDay = "all_day"
    }
}

public enum CalendarMirror {
    /// Calendário não marcado não sobe. Convite em dois calendários: vale "Ocupado".
    public static func events(from local: [LocalEvent], modes: [String: CalendarMode]) -> [MirrorEvent] {
        var byKey: [String: MirrorEvent] = [:]
        // o mesmo compromisso em dois calendários sobe uma vez só; se um deles for "Ocupado", vale "Ocupado"
        let marked = local.filter { modes[$0.calendarKey] != nil && !CalendarCleanup.isCanceled(title: $0.title) }
        let busy = Set(marked.filter { modes[$0.calendarKey] == .busy }.map { CalendarCleanup.slot($0) })
        for event in CalendarCleanup.clean(marked) {
            guard let own = modes[event.calendarKey] else { continue }
            let mode = busy.contains(CalendarCleanup.slot(event)) ? .busy : own
            let key = event.key
            if byKey[key]?.title == "Ocupado" { continue }
            let title = mode == .busy ? "Ocupado" : (event.title.isEmpty ? "Sem título" : event.title)
            byKey[key] = MirrorEvent(eventKey: key, calendarKey: event.calendarKey, title: title,
                                     startsAt: event.start, endsAt: event.end, allDay: event.allDay)
        }
        return byKey.values.sorted { ($0.startsAt, $0.eventKey) < ($1.startsAt, $1.eventKey) }
    }
}
