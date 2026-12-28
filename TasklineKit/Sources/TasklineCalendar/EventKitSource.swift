#if canImport(EventKit)
import EventKit
import TasklineCore

public struct CalendarInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let account: String
    public let kind: CalendarSourceKind
    public let isSubscribed: Bool
    public let allowsContentModifications: Bool
}

/// Só leitura: este tipo nunca grava no calendário.
public final class EventKitSource {
    private let store = EKEventStore()
    private var observer: NSObjectProtocol?
    public init() {}

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    public var access: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .full
        case .writeOnly: return .writeOnly
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    public var hasAccess: Bool { access.canRead }

    /// Recusado, restrito ou só escrita (quem ainda não respondeu ao pedido não conta).
    public var isDenied: Bool { access == .denied || access == .writeOnly }

    /// Avisa quando o sistema muda contas ou calendários.
    public func onChange(_ handler: @escaping @MainActor () -> Void) {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
    }

    /// Descarta o que está em memória e pede ao sistema para buscar as contas de novo.
    public func refresh() {
        store.reset()
        store.refreshSourcesIfNecessary()
    }

    /// Tipos de conta que o sistema entregou e quantos calendários cada um tem. `nil` sem acesso.
    public func sourcesSummary() -> String? {
        guard hasAccess else { return nil }
        return CalendarSourceKind.summary(store.sources.map { (Self.kind($0), $0.calendars(for: .event).count) })
    }

    private static func kind(_ source: EKSource?) -> CalendarSourceKind {
        switch source?.sourceType {
        case .exchange: return .exchange
        case .mobileMe: return .iCloud
        case .calDAV: return source?.title == "iCloud" ? .iCloud : .calDAV
        case .subscribed: return .subscribed
        case .birthdays: return .birthdays
        default: return .local
        }
    }

    public func calendars() -> [CalendarInfo] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event)
            .map { CalendarInfo(id: $0.calendarIdentifier, name: $0.title, account: Self.kind($0.source).accountName($0.source?.title),
                                kind: Self.kind($0.source), isSubscribed: $0.isSubscribed,
                                allowsContentModifications: $0.allowsContentModifications) }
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
            guard !declined, event.status != .canceled,
                  let externalID = CalendarSourceKind.stableEventID(external: event.calendarItemExternalIdentifier,
                                                                    local: event.eventIdentifier) else { return nil }
            return LocalEvent(externalID: externalID,
                              occurrenceDate: event.hasRecurrenceRules || event.isDetached ? event.occurrenceDate : nil,
                              calendarKey: event.calendar.calendarIdentifier, title: event.title ?? "",
                              start: event.startDate, end: event.endDate, allDay: event.isAllDay,
                              location: event.location, url: event.url, notes: event.notes)
        }
    }
}
#endif
