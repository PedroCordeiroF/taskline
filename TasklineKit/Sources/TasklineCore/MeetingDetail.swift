import Foundation

/// Tudo o que a ficha de um evento do Calendário mostra. Só leitura.
public struct MeetingDetail: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let start: Date
    public let end: Date
    public let allDay: Bool
    public let calendarName: String?
    /// Lugar físico (endereço ou sala); `nil` quando a reunião é a distância.
    public let place: String?
    /// Preenchido só quando `place` é um endereço que o mapa entende.
    public let address: String?
    public let link: String?
    public let notes: String?
    /// Títulos do que acontece no mesmo horário.
    public let conflicts: [String]

    /// `display` é o retrato já limpo da tela; `event` traz local, link e notas quando vem deste aparelho.
    public static func make(itemID: String, display: Snapshot, event: LocalEvent?, calendarName: String?) -> MeetingDetail? {
        guard let found = display.events.first(where: { "event:" + $0.eventKey == itemID }) else { return nil }
        var conflicts: [String] = []
        if !found.allDay {
            let done = Set(display.tasks.filter { $0.status == .done }.map { "task:" + $0.id.uuidString })
            var day = Day(date: found.startsAt)
            var seen: Set<String> = [itemID]
            while day.date() < found.endsAt {
                for other in display.agenda(on: day)
                where other.start < found.endsAt && found.startsAt < other.end && !done.contains(other.id) {
                    if seen.insert(other.id).inserted { conflicts.append(other.title) }
                }
                day = day.adding(days: 1)
            }
        }
        let notes = event?.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        return MeetingDetail(
            id: itemID, title: found.title.isEmpty ? "Sem título" : found.title, start: found.startsAt,
            end: found.endsAt, allDay: found.allDay, calendarName: calendarName,
            place: PhysicalPlace.physical(event?.location), address: PhysicalPlace.clean(event?.location),
            link: event.flatMap { MeetingLink.find(url: $0.url, location: $0.location, notes: $0.notes) },
            notes: (notes?.isEmpty ?? true) ? nil : notes.map { String($0.prefix(600)) },
            conflicts: conflicts)
    }
}
