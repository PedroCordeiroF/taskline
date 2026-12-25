import Foundation

/// Contas das telas Hoje, Semana e Métricas.
public enum Planner {
    public struct Suggestion: Identifiable, Hashable, Sendable {
        public var id: UUID { taskID }
        public var taskID: UUID
        public var title: String
        public var start: Date
        public var minutes: Int
    }

    public static func workday(_ day: Day, from: Int = 8 * 60, to: Int = 19 * 60) -> DateInterval {
        DateInterval(start: day.date(minute: from), end: day.date(minute: to))
    }

    /// "Sugerir encaixe": só propõe. Quem grava é o usuário, ao confirmar.
    public static func suggest(tasks: [TaskItem], agenda: [AgendaItem], day: Day, notBefore: Date,
                               limit: Int = 3) -> [Suggestion] {
        let today = day
        let candidates = tasks.filter { $0.isOpen && $0.scheduledAt == nil }.sorted {
            let a = (Urgency.isUrgent($0, today: today) ? 0 : 1, $0.dueDate?.value ?? "9999", $0.title)
            let b = (Urgency.isUrgent($1, today: today) ? 0 : 1, $1.dueDate?.value ?? "9999", $1.title)
            return a < b
        }
        var window = workday(day)
        if notBefore > window.start {
            let quarter = (notBefore.timeIntervalSince1970 / 900).rounded(.up) * 900
            window = DateInterval(start: min(Date(timeIntervalSince1970: quarter), window.end), end: window.end)
        }
        var taken = agenda
        var result: [Suggestion] = []
        for task in candidates {
            if result.count == limit { break }
            let minutes = task.durationMin ?? AgendaItem.defaultTaskMinutes
            let length = Double(minutes) * 60
            guard let gap = IntervalUnion.free(taken, in: window).first(where: { $0.duration >= length }) else { continue }
            result.append(Suggestion(taskID: task.id, title: task.title, start: gap.start, minutes: minutes))
            taken.append(AgendaItem(id: "suggestion:" + task.id.uuidString, kind: .task, title: task.title,
                                    start: gap.start, end: gap.start.addingTimeInterval(length)))
        }
        return result
    }

    public struct Metrics: Sendable {
        public var done = 0
        public var open = 0
        public var plannedMinutes = 0
        public var completedMinutes = 0
        public var withoutDuration = 0
        /// Entregas por semana, da mais antiga para a atual.
        public var weekly: [(weekStart: Day, count: Int)] = []
        public var openByProject: [(projectID: UUID?, count: Int)] = []
        public var rate: Double { done + open == 0 ? 0 : Double(done) / Double(done + open) }
    }

    public static func weekStart(_ day: Day) -> Day {
        let weekday = Calendar.app().component(.weekday, from: day.date(minute: 720))
        return day.adding(days: -((weekday + 5) % 7))
    }

    public static func metrics(tasks: [TaskItem], today: Day, weeks: Int) -> Metrics {
        var result = Metrics()
        let first = weekStart(today).adding(days: -7 * (weeks - 1))
        let last = weekStart(today).adding(days: 6)
        let inPeriod = { (day: Day) in day >= first && day <= last }
        let live = tasks.filter { $0.deletedAt == nil && $0.status != .canceled }

        let done = live.filter { $0.status == .done && $0.completedAt.map { inPeriod(Day(date: $0)) } == true }
        let planned = live.filter { $0.scheduledAt.map { inPeriod(Day(date: $0)) } == true }
        result.done = done.count
        result.open = live.filter { task in
            task.isOpen && ((task.dueDate.map { $0 <= last } ?? false) || task.scheduledAt.map { inPeriod(Day(date: $0)) } == true)
        }.count
        // união de intervalos: dois blocos no mesmo horário não contam em dobro
        let window = DateInterval(start: first.date(), end: last.adding(days: 1).date())
        result.plannedMinutes = IntervalUnion.minutes(IntervalUnion.busy(planned.compactMap { AgendaItem(task: $0) }, in: window))
        let finished = planned.filter { $0.status == .done }.compactMap { AgendaItem(task: $0) }
        result.completedMinutes = IntervalUnion.minutes(IntervalUnion.busy(finished, in: window))
        result.withoutDuration = done.filter { $0.durationMin == nil }.count

        for offset in 0..<weeks {
            let start = first.adding(days: 7 * offset)
            let end = start.adding(days: 6)
            let count = done.filter { task in
                let day = Day(date: task.completedAt!)
                return day >= start && day <= end
            }.count
            result.weekly.append((start, count))
        }
        let groups = Dictionary(grouping: live.filter { $0.isOpen }, by: { $0.projectID })
        result.openByProject = groups.map { ($0.key, $0.value.count) }.sorted {
            ($1.1, $0.0?.uuidString ?? "") < ($0.1, $1.0?.uuidString ?? "")
        }.map { (projectID: $0.0, count: $0.1) }
        return result
    }
}
