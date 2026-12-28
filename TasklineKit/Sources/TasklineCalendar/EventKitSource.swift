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
/// O `EKEventStore` pode demorar em contas grandes (Exchange, iCloud), então toda busca roda
/// numa fila própria, fora da thread da tela.
public final class EventKitSource: @unchecked Sendable {
    private let store = EKEventStore()
    private let queue = DispatchQueue(label: "taskline.eventkit", qos: .userInitiated)
    private var observer: NSObjectProtocol?
    /// Só mexido na thread principal.
    private var pendingChange: Task<Void, Never>?
    public init() {}

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable (EventKitSource) -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work(self)) }
        }
    }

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

    /// Avisa quando o sistema muda contas ou calendários. Avisos em rajada viram um só.
    public func onChange(_ handler: @escaping @MainActor () -> Void) {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.debounce(handler) }
        }
    }

    @MainActor private func debounce(_ handler: @escaping @MainActor () -> Void) {
        pendingChange?.cancel()
        pendingChange = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            if !Task.isCancelled { handler() }
        }
    }

    /// Pede ao sistema para buscar as contas, sem descartar o que já está carregado.
    public func refreshSources() {
        queue.async { self.store.refreshSourcesIfNecessary() }
    }

    /// Descarta o que está em memória e busca tudo de novo. Só para o botão "Recarregar calendários".
    public func reload() {
        queue.async {
            self.store.reset()
            self.store.refreshSourcesIfNecessary()
        }
    }

    /// Calendários do aparelho e a linha de diagnóstico das contas.
    public func inventory() async -> (calendars: [CalendarInfo], sources: String?) {
        await onQueue { ($0.readCalendars(), $0.readSourcesSummary()) }
    }

    /// Devolve `nil` quando não é seguro sincronizar (sem permissão ou calendário marcado sumido),
    /// para o espelho nunca ser apagado por engano.
    public func events(calendarIDs: Set<String>, from: Date, to: Date) async -> [LocalEvent]? {
        await onQueue { $0.readEvents(calendarIDs: calendarIDs, from: from, to: to) }
    }

    /// Tipos de conta que o sistema entregou e quantos calendários cada um tem. `nil` sem acesso.
    private func readSourcesSummary() -> String? {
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

    private func readCalendars() -> [CalendarInfo] {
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

    private func readEvents(calendarIDs: Set<String>, from: Date, to: Date) -> [LocalEvent]? {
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
