import Foundation

/// Item de um dia na visão Mês: reunião, tarefa com hora ou tarefa só com prazo.
public struct MonthEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let start: Date?
    public let end: Date?
    public let allDay: Bool
    /// `nil` quando é reunião do Calendário.
    public let taskID: UUID?
    public let projectName: String?
    public let color: String
    public let done: Bool

    public var isMeeting: Bool { taskID == nil }

    var agendaItem: AgendaItem? {
        guard let start, let end, !allDay else { return nil }
        return AgendaItem(id: id, kind: isMeeting ? .meeting : .task, title: title, start: start, end: end)
    }
}

public struct MonthDay: Sendable {
    /// Dia inteiro primeiro, depois por horário, sem hora no fim.
    public var entries: [MonthEntry] = []

    public init(entries: [MonthEntry] = []) { self.entries = entries }

    /// Cores das bolinhas, uma por projeto, sem repetir.
    public var colors: [String] {
        var seen: Set<String> = []
        return entries.map(\.color).filter { seen.insert($0).inserted }
    }

    /// Itens que se sobrepõem ficam no mesmo grupo (contorno tracejado).
    public var groups: [[MonthEntry]] {
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var clustered: [String: [MonthEntry]] = [:]
        var leader: [String: String] = [:]
        for cluster in OverlapLayout.clusters(entries.compactMap(\.agendaItem)) where cluster.isConflict {
            let ids = cluster.items.map(\.item.id)
            clustered[ids[0]] = ids.compactMap { byID[$0] }
            for id in ids { leader[id] = ids[0] }
        }
        return entries.compactMap { entry in
            guard let first = leader[entry.id] else { return [entry] }
            return first == entry.id ? clustered[first] : nil
        }
    }

    public var conflicts: Int { groups.filter { $0.count > 1 }.count }

    /// Horas ocupadas no dia, sem contar sobreposição duas vezes.
    public func busyMinutes(on day: Day) -> Int {
        let window = DateInterval(start: day.date(), end: day.adding(days: 1).date())
        return IntervalUnion.minutes(IntervalUnion.busy(entries.compactMap(\.agendaItem), in: window))
    }
}

public enum MonthGrid {
    public static func firstOfMonth(_ day: Day) -> Day { Day(String(day.value.prefix(8)) + "01") }

    public static func adding(months: Int, to day: Day) -> Day {
        let calendar = Calendar.app()
        let base = firstOfMonth(day).date(minute: 720)
        return Day(date: calendar.date(byAdding: .month, value: months, to: base) ?? base)
    }

    /// Semanas inteiras, de segunda a domingo, que cobrem o mês.
    public static func weeks(of month: Day) -> [[Day]] {
        let calendar = Calendar.app()
        let first = firstOfMonth(month)
        let date = first.date(minute: 720)
        let lead = (calendar.component(.weekday, from: date) + 5) % 7
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        let start = first.adding(days: -lead)
        return (0..<((lead + count + 6) / 7)).map { week in
            (0..<7).map { start.adding(days: week * 7 + $0) }
        }
    }

    /// Uma passada só pelas reuniões e tarefas. `snapshot.events` já vem limpo.
    public static func days(_ snapshot: Snapshot, in range: [Day]) -> [Day: MonthDay] {
        guard let first = range.first, let last = range.last else { return [:] }
        var result: [Day: [MonthEntry]] = [:]

        for event in snapshot.events {
            var day = max(Day(date: event.startsAt), first)
            while day <= last, day.date() < event.endsAt || day == Day(date: event.startsAt) {
                result[day, default: []].append(MonthEntry(
                    id: "event:" + event.eventKey, title: event.title, start: event.startsAt, end: event.endsAt,
                    allDay: event.allDay, taskID: nil, projectName: nil, color: "slate", done: false))
                day = day.adding(days: 1)
            }
        }

        for task in snapshot.liveTasks where task.status != .canceled && task.archivedAt == nil {
            guard let day = task.scheduledAt.map({ Day(date: $0) }) ?? task.dueDate,
                  day >= first, day <= last else { continue }
            let project = snapshot.project(task.projectID)
            let minutes = task.durationMin ?? AgendaItem.defaultTaskMinutes
            result[day, default: []].append(MonthEntry(
                id: "task:" + task.id.uuidString, title: task.title, start: task.scheduledAt,
                end: task.scheduledAt?.addingTimeInterval(Double(minutes) * 60), allDay: false,
                taskID: task.id, projectName: project?.name, color: project?.color ?? "slate",
                done: task.status == .done))
        }

        return result.mapValues { entries in
            MonthDay(entries: entries.sorted { a, b in
                let left = a.allDay ? Date.distantPast : a.start ?? .distantFuture
                let right = b.allDay ? Date.distantPast : b.start ?? .distantFuture
                return (left, a.title, a.id) < (right, b.title, b.id)
            })
        }
    }
}
