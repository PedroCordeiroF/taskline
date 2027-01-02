import Foundation

/// O que os AppModels do Mac e do iPhone oferecem para os Hábitos. A lógica fica aqui, uma vez só.
@MainActor
public protocol HabitHost: AnyObject {
    var snapshot: Snapshot { get }
    /// O que está na tela (com as reuniões do aparelho), para achar horário livre.
    var display: Snapshot { get }
    var now: Date { get }
    var today: Day { get }
    var localEvents: [LocalEvent] { get }
    /// Sugestões recusadas neste aparelho (`hábito|dia|evento`).
    var habitDismissed: Set<String> { get set }
    func perform(_ mutations: [Mutation])
    func habitToast(_ text: String, undo: [Mutation])
}

/// Sugestões recusadas, guardadas só no aparelho.
public enum HabitDismissals {
    private static let key = "habits.dismissed"
    public static func load() -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
    public static func save(_ value: Set<String>) {
        UserDefaults.standard.set(value.sorted().suffix(200).map { $0 }, forKey: key)
    }
}

/// Vínculo com o calendário: tudo no aparelho; o evento nunca sobe.
public enum HabitCalendar {
    private static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    public static func matches(_ habit: Habit, title: String) -> Bool {
        guard habit.calendarMatchMode != .none, let value = habit.calendarMatchValue else { return false }
        let wanted = words(value), found = words(title)
        guard !wanted.isEmpty else { return false }
        if habit.calendarMatchMode == .title { return wanted == found }
        return (" " + found.joined(separator: " ") + " ").contains(" " + wanted.joined(separator: " ") + " ")
    }

    /// Eventos de hoje que já terminaram e batem com a regra; o mais recente primeiro.
    public static func ended(_ habit: Habit, events: [LocalEvent], today: Day, now: Date) -> [LocalEvent] {
        guard habit.calendarMatchMode != .none else { return [] }
        return CalendarCleanup.clean(events)
            .filter { !$0.allDay && $0.end <= now && Day(date: $0.end) == today && matches(habit, title: $0.title) }
            .sorted { $0.end > $1.end }
    }

    public static func dismissal(_ habit: UUID, _ day: Day, _ event: LocalEvent) -> String {
        habit.uuidString.lowercased() + "|" + day.value + "|" + event.key
    }

    /// Mesma operação no Mac e no iPhone: o banco não soma duas vezes.
    public static func operation(_ habit: UUID, _ day: Day, _ event: LocalEvent) -> UUID {
        let hex = Array(SHA256.hex("habit|" + dismissal(habit, day, event)))
        func part(_ from: Int, _ to: Int) -> String { String(hex[from..<to]) }
        let text = [part(0, 8), part(8, 12), part(12, 16), part(16, 20), part(20, 32)].joined(separator: "-")
        return UUID(uuidString: text) ?? UUID()
    }
}

extension HabitHost {
    /// Nil: o banco ainda não tem as tabelas, então o app esconde Hábitos.
    public var habitData: HabitData? { snapshot.habitData }

    private func clock(_ date: Date) -> String {
        let c = Calendar.app().dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    public func habitTime(_ date: Date) -> String { clock(date) }

    private func log(_ habit: Habit, _ day: Day, op: UUID = UUID(), delta: Int? = nil, set: Int? = nil,
                     skipped: Bool? = nil, source: HabitSource = .manual) -> Mutation {
        .habitLog(habit: habit.id, date: day, op: op, delta: delta, set: set, skipped: skipped, source: source)
    }

    /// Um toque: marca ou soma um passo hoje; marcado, desmarca. Em dia passado, marca cheio.
    public func tapHabit(_ habit: Habit, on day: Day? = nil, source: HabitSource = .manual, op: UUID = UUID()) {
        guard let data = habitData else { return }
        let day = day ?? today
        let value = data.value(habit, day), target = data.target(habit, day), skipped = data.isSkipped(habit, day)
        if data.isDone(habit, day) {
            if day == today { dismissSuggestions(habit) }
            perform([log(habit, day, op: op, set: 0)])
            habitToast("\(habit.name): desmarcado\(dayNote(day))", undo: [log(habit, day, set: value, skipped: skipped)])
            return
        }
        var next = target
        if day == today, habit.kind == .count, value < target {
            let delta = min(habit.step, target - value)
            next = value + delta
            perform([log(habit, day, op: op, delta: delta, skipped: false, source: source)])
            habitToast(next >= target ? "\(habit.name): feito" : "\(habit.name): \(next)/\(target) \(habit.unit ?? "")",
                       undo: [log(habit, day, delta: -delta, skipped: skipped)])
        } else {
            perform([log(habit, day, op: op, set: max(next, value), skipped: false, source: source)])
            habitToast("\(habit.name): feito\(dayNote(day))", undo: [log(habit, day, set: value, skipped: skipped)])
        }
    }

    /// Toque num dia da grade.
    public func tapHabitCell(_ habit: Habit, on day: Day) {
        guard let data = habitData, day <= today else { return }
        if data.isDue(habit, day) {
            tapHabit(habit, on: day)
        } else {
            habitToast("Esse dia não estava previsto", undo: [])
        }
    }

    /// Botões − e + da ficha e do editor de um dia passado.
    public func adjustHabit(_ habit: Habit, by direction: Int, on day: Day? = nil) {
        guard let data = habitData else { return }
        let day = day ?? today
        guard day <= today else { return }
        let value = data.value(habit, day), target = data.target(habit, day)
        let next = max(0, min(target, value + direction * habit.step))
        guard next != value else { return }
        let skipped = data.isSkipped(habit, day)
        perform([log(habit, day, delta: next - value)])
        habitToast("\(habit.name): \(next)/\(target) \(habit.unit ?? "")\(dayNote(day))",
                   undo: [log(habit, day, delta: value - next, skipped: skipped)])
    }

    public func toggleSkip(_ habit: Habit, on day: Day? = nil) {
        guard let data = habitData else { return }
        let day = day ?? today
        guard day <= today else { return }
        let on = !data.isSkipped(habit, day)
        perform([log(habit, day, skipped: on)])
        let text = on ? (day == today ? ": folga hoje" : ": folga" + dayNote(day)) : ": folga cancelada" + dayNote(day)
        habitToast(habit.name + text, undo: [log(habit, day, skipped: !on)])
    }

    /// Nos dias passados o aviso diz qual dia mudou.
    private func dayNote(_ day: Day) -> String { day == today ? "" : " em " + HabitData.shortDay(day) }

    /// Blocos reservados de hoje. Não viram tarefa; o que não foi feito some no fim do dia.
    public func habitBlocks(on day: Day) -> [AgendaItem] {
        guard let data = habitData, day == today else { return [] }
        return data.active.compactMap { habit in
            guard let log = data.log(habit.id, day), let start = log.blockStart, let minutes = log.blockMin else { return nil }
            return AgendaItem(id: "habit:" + habit.id.uuidString, kind: .task, title: habit.name, start: start,
                              end: start.addingTimeInterval(Double(minutes) * 60))
        }.sorted { $0.start < $1.start }
    }

    /// "Reservar horário" (no primeiro buraco livre) ou "Tirar da agenda".
    public func toggleBooking(_ habit: Habit) {
        guard let data = habitData else { return }
        if let log = data.log(habit.id, today), let start = log.blockStart {
            perform([.bookHabit(habit: habit.id, date: today, start: nil, minutes: nil)])
            habitToast("\(habit.name) saiu da agenda",
                       undo: [.bookHabit(habit: habit.id, date: today, start: start, minutes: log.blockMin)])
            return
        }
        var window = Planner.workday(today)
        if now > window.start {
            let quarter = (now.timeIntervalSince1970 / 900).rounded(.up) * 900
            window = DateInterval(start: min(Date(timeIntervalSince1970: quarter), window.end), end: window.end)
        }
        let taken = display.agenda(on: today) + habitBlocks(on: today)
        let length = Double(habit.suggestedMin) * 60
        guard let gap = IntervalUnion.free(taken, in: window).first(where: { $0.duration >= length }) else {
            habitToast("Sem janela livre até 19:00", undo: [])
            return
        }
        perform([.bookHabit(habit: habit.id, date: today, start: gap.start, minutes: habit.suggestedMin)])
        habitToast("\(habit.name) reservado às \(clock(gap.start))",
                   undo: [.bookHabit(habit: habit.id, date: today, start: nil, minutes: nil)])
    }

    /// Evento que terminou e combina com o hábito: só sugere.
    public func habitSuggestion(_ habit: Habit) -> LocalEvent? {
        guard let data = habitData, data.isDue(habit, today), !data.isDone(habit, today),
              !data.isSkipped(habit, today) else { return nil }
        return HabitCalendar.ended(habit, events: localEvents, today: today, now: now)
            .first { !habitDismissed.contains(HabitCalendar.dismissal(habit.id, today, $0)) }
    }

    public func acceptSuggestion(_ habit: Habit) {
        guard let event = habitSuggestion(habit) else { return }
        tapHabit(habit, source: .calendar, op: HabitCalendar.operation(habit.id, today, event))
    }

    public func dismissSuggestions(_ habit: Habit) {
        let keys = HabitCalendar.ended(habit, events: localEvents, today: today, now: now)
            .map { HabitCalendar.dismissal(habit.id, today, $0) }
        if !keys.isEmpty { habitDismissed.formUnion(keys) }
    }

    /// Só para quem ligou "marcar sozinho" no hábito (desligado por padrão).
    public func runHabitAutoComplete() {
        guard let data = habitData else { return }
        for habit in data.active where habit.calendarAutoComplete {
            guard let event = habitSuggestion(habit) else { continue }
            let op = HabitCalendar.operation(habit.id, today, event)
            if data.log(habit.id, today)?.appliedOps.contains(op) == true { continue }
            tapHabit(habit, source: .calendar, op: op)
        }
    }

    /// Cria ou salva o que veio do editor.
    public func saveHabit(_ habit: Habit, isNew: Bool) {
        if isNew {
            guard let add = Mutation.add(.habits, habit) else { return }
            perform([add])
            habitToast("\(habit.name) criado", undo: [archive(habit, at: now)])
        } else {
            guard let old = habitData?.habit(habit.id) else { return }
            perform([.patch(.habits, id: habit.id.uuidString.lowercased(), habit.editableFields)])
            habitToast("Hábito salvo", undo: [.patch(.habits, id: habit.id.uuidString.lowercased(), old.editableFields)])
        }
    }

    private func archive(_ habit: Habit, at date: Date?) -> Mutation {
        .patch(.habits, id: habit.id.uuidString.lowercased(), ["archived_at": .date(date)])
    }

    /// Nada é apagado: arquivado some das telas e o histórico fica.
    public func archiveHabit(_ habit: Habit) {
        perform([archive(habit, at: now)])
        habitToast("\(habit.name) arquivado", undo: [archive(habit, at: nil)])
    }
}
