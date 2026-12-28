import Foundation

/// Limpa o que vem do Calendário: cancelados e o mesmo compromisso repetido.
public enum CalendarCleanup {
    private static let canceledPrefixes = ["canceled event", "cancelled event", "canceled:", "cancelled:",
                                           "cancelado:", "cancelada:"]

    public static func isCanceled(title: String) -> Bool {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return canceledPrefixes.contains { text.hasPrefix($0) }
    }

    /// Mesmo título (sem caixa e sem espaços nas pontas), início, fim e "dia inteiro".
    struct Slot: Hashable {
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool

        init(title: String, start: Date, end: Date, allDay: Bool) {
            self.title = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            self.start = start
            self.end = end
            self.allDay = allDay
        }
    }

    static func slot(_ event: LocalEvent) -> Slot {
        Slot(title: event.title, start: event.start, end: event.end, allDay: event.allDay)
    }

    /// Fica o mais completo (link, local, notas). Empate: sempre o mesmo, para a chave não trocar a cada leitura.
    static func prefers(_ a: LocalEvent, over b: LocalEvent) -> Bool {
        let left = score(a), right = score(b)
        if left != right { return left > right }
        return (a.externalID, a.calendarKey) < (b.externalID, b.calendarKey)
    }

    private static func score(_ event: LocalEvent) -> Int {
        (event.url == nil ? 0 : 4) + ((event.location ?? "").isEmpty ? 0 : 2) + ((event.notes ?? "").isEmpty ? 0 : 1)
    }

    /// Sem cancelados e sem repetidos, na ordem original.
    public static func clean(_ events: [LocalEvent]) -> [LocalEvent] {
        var kept: [LocalEvent] = []
        var positions: [Slot: Int] = [:]
        for event in events where !isCanceled(title: event.title) {
            let key = slot(event)
            if let i = positions[key] {
                if prefers(event, over: kept[i]) { kept[i] = event }
            } else {
                positions[key] = kept.count
                kept.append(event)
            }
        }
        return kept
    }

    /// Para as reuniões que vieram da nuvem (aparelho sem acesso ao Calendário).
    public static func clean(_ events: [CalendarEvent]) -> [CalendarEvent] {
        var seen: Set<Slot> = []
        return events.filter { event in
            !isCanceled(title: event.title)
                && seen.insert(Slot(title: event.title, start: event.startsAt, end: event.endsAt, allDay: event.allDay)).inserted
        }
    }
}

/// Reuniões do aparelho já prontas para a tela. A chave de cada evento é um SHA-256:
/// calcular uma vez por leitura do Calendário, nunca durante o desenho.
public struct LocalAgenda: Sendable {
    private var events: [CalendarEvent] = []
    private var byItemID: [String: LocalEvent] = [:]

    public init(_ local: [LocalEvent] = []) {
        for event in CalendarCleanup.clean(local) {
            let key = event.key
            guard byItemID.updateValue(event, forKey: "event:" + key) == nil else { continue }
            events.append(CalendarEvent(eventKey: key, title: event.title, startsAt: event.start,
                                        endsAt: event.end, allDay: event.allDay))
        }
    }

    public func event(for itemID: String) -> LocalEvent? { byItemID[itemID] }

    /// `useLocal`: as reuniões vêm do aparelho; senão, as da nuvem, também limpas.
    public func display(_ snapshot: Snapshot, useLocal: Bool) -> Snapshot {
        var copy = snapshot
        copy.events = useLocal ? events : CalendarCleanup.clean(snapshot.events)
        return copy
    }
}
