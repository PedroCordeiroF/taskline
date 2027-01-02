import Foundation

// Hábitos: modelos e regras.
// Hábito volta, tarefa termina: nada aqui vira tarefa, urgência ou atraso.

public enum HabitKind: String, Codable, CaseIterable, Sendable { case check, count }
public enum HabitFrequency: String, Codable, CaseIterable, Sendable { case daily, days, weekly }
public enum HabitMatchMode: String, Codable, CaseIterable, Sendable { case none, title, keyword }
public enum HabitSource: String, Codable, Sendable { case manual, block, calendar }

/// Regra de frequência que valeu entre duas datas: mudar o hábito não reescreve o passado.
public struct HabitRule: Codable, Hashable, Sendable {
    public var from: Day
    public var until: Day
    public var frequency: HabitFrequency
    public var weekdays: [Int]?
    public var timesPerWeek: Int?

    enum CodingKeys: String, CodingKey {
        case from, until, frequency, weekdays
        case timesPerWeek = "times_per_week"
    }
}

public struct Habit: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Nome de um token de cor (ver TLPalette).
    public var color: String
    public var kind: HabitKind
    public var target: Int
    public var unit: String?
    public var step: Int
    public var frequency: HabitFrequency
    /// 1 = segunda ... 7 = domingo.
    public var weekdays: [Int]?
    public var timesPerWeek: Int?
    public var suggestedMin: Int
    public var position: Double
    public var ruleSince: Day
    public var previousRules: [HabitRule]
    public var calendarMatchMode: HabitMatchMode
    public var calendarMatchValue: String?
    public var calendarAutoComplete: Bool
    public var archivedAt: Date?
    public var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, color, kind, target, unit, step, frequency, weekdays, position
        case timesPerWeek = "times_per_week", suggestedMin = "suggested_min"
        case ruleSince = "rule_since", previousRules = "previous_rules"
        case calendarMatchMode = "calendar_match_mode", calendarMatchValue = "calendar_match_value"
        case calendarAutoComplete = "calendar_auto_complete"
        case archivedAt = "archived_at", createdAt = "created_at"
    }

    public init(id: UUID = UUID(), name: String, color: String = "blue", createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.color = color
        kind = .check
        target = 1
        step = 1
        frequency = .daily
        suggestedMin = 30
        position = createdAt.timeIntervalSince1970
        ruleSince = Day(date: createdAt)
        previousRules = []
        calendarMatchMode = .none
        calendarAutoComplete = false
        self.createdAt = createdAt
    }

    /// Campos que o editor grava. Nulos vão explícitos para limpar o valor antigo.
    public var editableFields: JSONObject {
        ["name": .string(name), "color": .string(color), "kind": .string(kind.rawValue), "target": .int(target),
         "unit": .text(unit), "step": .int(step), "frequency": .string(frequency.rawValue),
         "weekdays": weekdays.map { .array($0.map { .int($0) }) } ?? .null, "times_per_week": .int(timesPerWeek),
         "suggested_min": .int(suggestedMin), "calendar_match_mode": .string(calendarMatchMode.rawValue),
         "calendar_match_value": .text(calendarMatchValue), "calendar_auto_complete": .bool(calendarAutoComplete)]
    }
}

/// O registro de um dia de um hábito.
public struct HabitLog: Codable, Hashable, Sendable {
    public var habitID: UUID
    public var date: Day
    public var value: Int
    /// Meta que valia naquele dia.
    public var target: Int
    public var skipped: Bool
    public var source: HabitSource
    public var blockStart: Date?
    public var blockMin: Int?
    public var appliedOps: [UUID]

    enum CodingKeys: String, CodingKey {
        case date, value, target, skipped, source
        case habitID = "habit_id", blockStart = "block_start", blockMin = "block_min", appliedOps = "applied_ops"
    }

    public init(habitID: UUID, date: Day, value: Int = 0, target: Int = 1, skipped: Bool = false) {
        self.habitID = habitID
        self.date = date
        self.value = value
        self.target = target
        self.skipped = skipped
        source = .manual
        appliedOps = []
    }
}

public enum HabitCellState: String, Sendable {
    case done, partial, skip, blank
    /// Não previsto, antes de existir ou no futuro.
    case off

    public var label: String {
        switch self {
        case .done: return "feito"
        case .partial: return "parcial"
        case .skip: return "folga"
        case .blank: return "em branco"
        case .off: return "não previsto"
        }
    }
}

public struct HabitData: Codable, Hashable, Sendable {
    public var habits: [Habit]
    public var logs: [HabitLog]
    /// Guardados só neste aparelho: o banco conectado não tem as tabelas de Hábitos.
    public var localOnly: Bool?

    public init(habits: [Habit] = [], logs: [HabitLog] = [], localOnly: Bool? = nil) {
        self.habits = habits
        self.logs = logs
        self.localOnly = localOnly
    }

    public static let weekdayNames = ["seg", "ter", "qua", "qui", "sex", "sáb", "dom"]
    public static let monthNames = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho",
                                    "agosto", "setembro", "outubro", "novembro", "dezembro"]

    /// 1 = segunda ... 7 = domingo.
    public static func weekday(_ day: Day) -> Int {
        (Calendar.app().component(.weekday, from: day.date(minute: 720)) + 5) % 7 + 1
    }

    public static func monday(_ day: Day) -> Day { day.adding(days: 1 - weekday(day)) }

    /// Do dia 1 até o último dia do mês de `day`.
    public static func month(of day: Day) -> [Day] {
        let first = Day(String(day.value.prefix(8)) + "01")
        let count = Calendar.app().range(of: .day, in: .month, for: first.date(minute: 720))?.count ?? 30
        return (0..<count).map { first.adding(days: $0) }
    }

    // MARK: consultas

    public var active: [Habit] {
        habits.filter { $0.archivedAt == nil }.sorted { ($0.position, $0.name) < ($1.position, $1.name) }
    }

    public func habit(_ id: UUID) -> Habit? { habits.first { $0.id == id } }

    public func log(_ id: UUID, _ day: Day) -> HabitLog? { logs.first { $0.habitID == id && $0.date == day } }

    public func rule(_ habit: Habit, on day: Day) -> (frequency: HabitFrequency, weekdays: [Int]?, times: Int?) {
        if day < habit.ruleSince, let old = habit.previousRules.first(where: { $0.from <= day && day <= $0.until }) {
            return (old.frequency, old.weekdays, old.timesPerWeek)
        }
        return (habit.frequency, habit.weekdays, habit.timesPerWeek)
    }

    public func isDue(_ habit: Habit, _ day: Day) -> Bool {
        let rule = rule(habit, on: day)
        return rule.frequency != .days || (rule.weekdays ?? []).contains(Self.weekday(day))
    }

    public func isSkipped(_ habit: Habit, _ day: Day) -> Bool { log(habit.id, day)?.skipped ?? false }

    public func value(_ habit: Habit, _ day: Day) -> Int { log(habit.id, day)?.value ?? 0 }

    public func target(_ habit: Habit, _ day: Day) -> Int { log(habit.id, day)?.target ?? habit.target }

    public func isDone(_ habit: Habit, _ day: Day) -> Bool {
        guard let log = log(habit.id, day) else { return false }
        return !log.skipped && log.value >= log.target
    }

    public func weekDone(_ habit: Habit, _ day: Day) -> Int {
        let start = Self.monday(day)
        return (0..<7).filter { isDone(habit, start.adding(days: $0)) }.count
    }

    /// Hábitos de um dia: o de "vezes na semana" aparece todo dia.
    public func todays(_ day: Day) -> [Habit] { active.filter { isDue($0, day) } }

    /// Feitos e total do dia; folga não entra na conta.
    public func summary(_ day: Day) -> (done: Int, total: Int) {
        let list = todays(day).filter { !isSkipped($0, day) }
        return (list.filter { isDone($0, day) }.count, list.count)
    }

    /// Quanto da pílula enche, de 0 a 1.
    public func progress(_ habit: Habit, _ day: Day) -> Double {
        if isDone(habit, day) { return 1 }
        if isSkipped(habit, day) { return 0 }
        if rule(habit, on: day).frequency == .weekly {
            return min(1, Double(weekDone(habit, day)) / Double(max(1, habit.timesPerWeek ?? 1)))
        }
        return min(1, Double(value(habit, day)) / Double(max(1, target(habit, day))))
    }

    public func state(_ habit: Habit, _ day: Day, today: Day) -> HabitCellState {
        if isSkipped(habit, day) { return .skip }
        if isDone(habit, day) { return .done }
        if value(habit, day) > 0 { return .partial }
        if day > today || day < Day(date: habit.createdAt) || !isDue(habit, day) { return .off }
        if rule(habit, on: day).frequency == .weekly && day < today { return .off }
        return .blank
    }

    // MARK: textos

    public func cadence(_ habit: Habit) -> String {
        switch habit.frequency {
        case .daily: return "Todo dia"
        case .weekly: return "\(habit.timesPerWeek ?? 1)× na semana"
        case .days:
            return (habit.weekdays ?? []).sorted().compactMap {
                (1...7).contains($0) ? Self.weekdayNames[$0 - 1] : nil
            }.joined(separator: ", ")
        }
    }

    public func shortText(_ habit: Habit, _ day: Day) -> String {
        if isSkipped(habit, day) { return "Folga" }
        if habit.frequency == .weekly { return "\(weekDone(habit, day))/\(habit.timesPerWeek ?? 1)" }
        if habit.kind == .count { return "\(value(habit, day))/\(target(habit, day))" }
        return isDone(habit, day) ? "Feito" : ""
    }

    public func todayText(_ habit: Habit, _ day: Day) -> String {
        if isSkipped(habit, day) { return "Folga hoje" }
        if habit.frequency == .weekly { return "\(weekDone(habit, day))/\(habit.timesPerWeek ?? 1) na semana" }
        if habit.kind == .count { return "\(value(habit, day))/\(target(habit, day)) \(habit.unit ?? "")" }
        return isDone(habit, day) ? "Feito" : cadence(habit)
    }

    /// Semanas batidas entre as últimas quatro completas. Folga reduz a meta da semana.
    public func weeks(_ habit: Habit, today: Day) -> (met: Int, total: Int) {
        let created = Day(date: habit.createdAt)
        var met = 0, total = 0
        for back in 1...4 {
            let start = Self.monday(today).adding(days: -7 * back)
            let days = (0..<7).map { start.adding(days: $0) }.filter { $0 >= created }
            let free = days.filter { !isSkipped(habit, $0) }.count
            let goal = min(habit.timesPerWeek ?? 1, free)
            if goal == 0 { continue }
            total += 1
            if days.filter({ isDone(habit, $0) }).count >= goal { met += 1 }
        }
        return (met, total)
    }

    /// Ritmo do mês, sem sequência que zera: hoje só conta quando já foi feito.
    public func rhythm(_ habit: Habit, today: Day) -> String {
        let created = Day(date: habit.createdAt)
        if habit.frequency == .weekly {
            let weeks = weeks(habit, today: today)
            if weeks.total > 0 { return "\(weeks.met) de \(weeks.total) semanas na meta" }
            return created == today ? "Começou hoje" : "\(weekDone(habit, today))/\(habit.timesPerWeek ?? 1) nesta semana"
        }
        var done = 0, expected = 0
        for day in Self.month(of: today) where day >= created && day <= today {
            guard isDue(habit, day), !isSkipped(habit, day) else { continue }
            if isDone(habit, day) { done += 1; expected += 1 } else if day < today { expected += 1 }
        }
        if expected == 0 { return created == today ? "Começou hoje" : "Nada previsto ainda" }
        let month = Int(today.value.dropFirst(5).prefix(2)) ?? 1
        return "\(done) de \(expected) dias em \(Self.monthNames[max(0, min(11, month - 1))])"
    }

    // MARK: sequência (TL-86)

    /// Dias (ou semanas, no "vezes na semana") seguidos até hoje, só pelos registros.
    /// Folga e dia não previsto não somam nem quebram; hoje e a semana atual só contam quando cumpridos.
    public func streak(_ habit: Habit, today: Day) -> Int {
        guard let first = logs.filter({ $0.habitID == habit.id }).map(\.date).min() else { return 0 }
        var count = 0
        if habit.frequency == .weekly {
            let created = Day(date: habit.createdAt)
            let current = Self.monday(today)
            var start = current
            while start >= Self.monday(first) {
                let days = (0..<7).map { start.adding(days: $0) }
                // na semana da criação a meta vale só para os dias que o hábito já existia
                let counted = days.filter { !(start == Self.monday(created) && $0 < created) }
                let times = rule(habit, on: days[6]).times ?? habit.timesPerWeek ?? 1
                let goal = min(times, counted.filter { !isSkipped(habit, $0) }.count)
                if goal > 0 {
                    if days.filter({ isDone(habit, $0) }).count >= goal {
                        count += 1
                    } else if start != current {
                        break
                    }
                }
                start = start.adding(days: -7)
            }
        } else {
            var day = today
            while day >= first {
                if isDue(habit, day), !isSkipped(habit, day) {
                    if isDone(habit, day) {
                        count += 1
                    } else if day != today {
                        break
                    }
                }
                day = day.adding(days: -1)
            }
        }
        return count
    }

    private func streakUnit(_ habit: Habit, _ count: Int) -> String {
        if habit.frequency == .weekly { return count == 1 ? "semana seguida" : "semanas seguidas" }
        return count == 1 ? "dia seguido" : "dias seguidos"
    }

    /// Só a partir de 2: nunca "0 dias" nem aviso de perda.
    public func streakText(_ habit: Habit, today: Day) -> String? {
        let count = streak(habit, today: today)
        return count < 2 ? nil : "\(count) \(streakUnit(habit, count))"
    }

    /// O que a sequência vira ao completar o dia ou dar folga nele. Nil quando não muda nada.
    public func streakPreview(_ habit: Habit, _ day: Day, skip: Bool, today: Day) -> String? {
        var after = self
        after.applyLog(habit.id, day, op: UUID(), delta: nil, set: skip ? nil : target(habit, day),
                       skipped: skip, source: .manual)
        let old = streak(habit, today: today), new = after.streak(habit, today: today)
        guard old != new else { return nil }
        let unit = streakUnit(habit, new)
        return skip ? "Com folga: \(new) \(unit)" : "Completando: \(old) → \(new) \(unit)"
    }

    /// "Segunda, 28 dez".
    public static func longDay(_ day: Day) -> String {
        let names = ["Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado", "Domingo"]
        return names[weekday(day) - 1] + ", " + shortDay(day)
    }

    /// "28 dez".
    public static func shortDay(_ day: Day) -> String {
        let month = Int(day.value.dropFirst(5).prefix(2)) ?? 1
        return "\(Int(day.value.suffix(2)) ?? 0) " + monthNames[max(0, min(11, month - 1))].prefix(3)
    }

    /// Dia 1 do mês que fica `months` meses antes ou depois do mês de `day`.
    public static func monthStart(_ day: Day, shifted months: Int) -> Day {
        let first = Day(String(day.value.prefix(8)) + "01")
        let date = Calendar.app().date(byAdding: .month, value: months, to: first.date(minute: 720))
        return date.map { Day(date: $0) } ?? first
    }

    /// Uma linha para o briefing da manhã.
    public func briefingLine(_ day: Day) -> String? {
        let list = todays(day)
        guard !list.isEmpty else { return nil }
        var line = list.count == 1 ? "1 hábito hoje" : "\(list.count) hábitos hoje"
        if let steady = list.first(where: {
            $0.frequency == .weekly && weeks($0, today: day).total == 4 && weeks($0, today: day).met == 4
        }) { line += " · \(steady.name): 4 semanas mantendo" }
        return line
    }

    // MARK: mudanças locais (as mesmas regras do banco)

    private mutating func edit(_ id: UUID, _ day: Day, _ change: (inout HabitLog) -> Void) {
        guard let habit = habit(id) else { return }
        if let i = logs.firstIndex(where: { $0.habitID == id && $0.date == day }) {
            change(&logs[i])
        } else {
            var log = HabitLog(habitID: id, date: day, target: habit.target)
            change(&log)
            logs.append(log)
        }
    }

    mutating func applyLog(_ id: UUID, _ day: Day, op: UUID, delta: Int?, set: Int?, skipped: Bool?,
                           source: HabitSource) {
        edit(id, day) { log in
            guard !log.appliedOps.contains(op) else { return }
            log.value = max(0, set ?? log.value + (delta ?? 0))
            log.skipped = skipped ?? (((set ?? 0) > 0 || (delta ?? 0) > 0) ? false : log.skipped)
            log.source = source
            log.appliedOps.append(op)
        }
    }

    mutating func book(_ id: UUID, _ day: Day, start: Date?, minutes: Int?) {
        let suggested = habit(id)?.suggestedMin
        edit(id, day) { log in
            log.blockStart = start
            log.blockMin = start == nil ? nil : (minutes ?? suggested)
        }
    }

    /// Edição de um hábito. Mudou a frequência: a regra antiga fica valendo até ontem.
    static func keepingRule(before: Habit, after: Habit, today: Day) -> Habit {
        var result = after
        if before.frequency != after.frequency || before.weekdays != after.weekdays
            || before.timesPerWeek != after.timesPerWeek {
            if before.ruleSince < today {
                result.previousRules.append(HabitRule(from: before.ruleSince, until: today.adding(days: -1),
                                                      frequency: before.frequency, weekdays: before.weekdays,
                                                      timesPerWeek: before.timesPerWeek))
            }
            result.ruleSince = today
        }
        return result
    }
}

/// Hábitos de quem está conectado a um banco sem a migração 002: ficam neste aparelho.
public enum HabitLocalStore {
    public static let key = "habits.local"

    public static func load(_ defaults: UserDefaults = .standard) -> HabitData {
        var data = defaults.data(forKey: key).flatMap { try? TLJSON.decoder.decode(HabitData.self, from: $0) } ?? HabitData()
        data.localOnly = true
        return data
    }

    public static func save(_ data: HabitData, to defaults: UserDefaults = .standard) {
        if let encoded = try? TLJSON.encoder.encode(data) { defaults.set(encoded, forKey: key) }
    }
}
