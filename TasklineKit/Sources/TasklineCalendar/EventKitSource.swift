#if canImport(EventKit)
import EventKit
import TasklineCore

public struct CalendarInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let account: String
}

/// Só leitura: este tipo nunca grava no calendário.
public final class EventKitSource {
    private let store = EKEventStore()
    public init() {}

    public var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    public func calendars() -> [CalendarInfo] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event)
            .map { CalendarInfo(id: $0.calendarIdentifier, name: $0.title, account: $0.source?.title ?? "") }
            .sorted { ($0.account, $0.name) < ($1.account, $1.name) }
    }

    public func requestAccess() async throws -> Bool {
        try await store.requestFullAccessToEvents()
    }

    /// Devolve `nil` quando não é seguro sincronizar (sem permissão ou calendário marcado sumido),
    /// para o espelho nunca ser apagado por engano.
    public func events(calendarIDs: Set<String>, from: Date, to: Date) -> [LocalEvent]? {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
        let calendars = store.calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return nil }
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: calendars)
        return store.events(matching: predicate).compactMap { (event: EKEvent) -> LocalEvent? in
            let declined = event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
            guard !declined, let externalID = event.calendarItemExternalIdentifier else { return nil }
            return LocalEvent(externalID: externalID,
                              occurrenceDate: event.hasRecurrenceRules || event.isDetached ? event.occurrenceDate : nil,
                              calendarKey: event.calendar.calendarIdentifier, title: event.title ?? "",
                              start: event.startDate, end: event.endDate, allDay: event.isAllDay,
                              location: event.location, url: event.url, notes: event.notes)
        }
    }
}
#endif
