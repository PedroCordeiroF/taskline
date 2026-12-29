import Foundation

public enum DBTable: String, Codable, Sendable {
    case projects, tasks
    case checklist = "checklist_items"
    case attachments = "task_attachments"
    case eventPrefs = "event_prefs"
    case calendarPrefs = "calendar_prefs"
    case habits

    public var keyColumn: String {
        switch self {
        case .eventPrefs: return "event_key"
        case .calendarPrefs: return "calendar_key"
        default: return "id"
        }
    }
}

/// Toda mudança do app. Vale na tela na hora e depois sobe para o Supabase.
public enum Mutation: Codable, Sendable {
    case insert(DBTable, JSONObject)
    case upsert(DBTable, JSONObject)
    case patch(DBTable, id: String, JSONObject)
    case delete(DBTable, id: String)
    case markBriefingRead(date: Day, at: Date)
    case closeDay(date: Day, note: String)
    case decideProposal(id: UUID, accept: Bool, edit: JSONObject?, localTaskID: UUID)
    case undoProposal(id: UUID)
    case taskFromBriefing(date: Day, ref: String, projectID: UUID?, localTaskID: UUID)
    /// Registro do dia de um hábito: soma (`delta`) ou valor (`set`). `op` impede somar duas vezes.
    case habitLog(habit: UUID, date: Day, op: UUID, delta: Int?, set: Int?, skipped: Bool?, source: HabitSource)
    /// Horário reservado para o hábito (`start` nulo tira da agenda). Não vira tarefa.
    case bookHabit(habit: UUID, date: Day, start: Date?, minutes: Int?)

    public var isHabit: Bool {
        switch self {
        case .habitLog, .bookHabit: return true
        case .insert(let table, _), .upsert(let table, _), .patch(let table, _, _), .delete(let table, _): return table == .habits
        default: return false
        }
    }

    public var localTaskID: UUID? {
        switch self {
        case .decideProposal(_, _, _, let id): return id
        case .taskFromBriefing(_, _, _, let id): return id
        default: return nil
        }
    }

    /// Troca o id provisório pelo id que o banco devolveu.
    public func replacingID(_ old: UUID, with new: UUID) -> Mutation {
        guard let data = try? TLJSON.encoder.encode(self), var text = String(data: data, encoding: .utf8) else { return self }
        text = text.replacingOccurrences(of: old.uuidString, with: new.uuidString, options: .caseInsensitive)
        return (try? TLJSON.decoder.decode(Mutation.self, from: Data(text.utf8))) ?? self
    }

    public static func add<T: Encodable>(_ table: DBTable, _ value: T) -> Mutation? {
        (try? TLJSON.object(value)).map { .insert(table, $0) }
    }
}

extension Snapshot {
    public mutating func apply(_ mutation: Mutation, now: Date = Date()) {
        switch mutation {
        case .insert(let table, let row), .upsert(let table, let row):
            put(table, row)
        case .patch(let table, let id, let fields):
            change(table, id: id, fields, now: now)
        case .delete(let table, let id):
            remove(table, id: id)
        case .markBriefingRead(let date, let at):
            if let i = briefings.firstIndex(where: { $0.date == date }) { briefings[i].readAt = at }
        case .closeDay(let date, let note):
            closeDay(date, note: note)
        case .decideProposal(let id, let accept, let edit, let localID):
            decide(id, accept: accept, edit: edit, localID: localID, now: now)
        case .undoProposal(let id):
            undo(id, now: now)
        case .taskFromBriefing(let date, let ref, let projectID, let localID):
            fromBriefing(date, ref: ref, projectID: projectID, localID: localID, now: now)
        case .habitLog(let habit, let date, let op, let delta, let set, let skipped, let source):
            habitData?.applyLog(habit, date, op: op, delta: delta, set: set, skipped: skipped, source: source)
        case .bookHabit(let habit, let date, let start, let minutes):
            habitData?.book(habit, date, start: start, minutes: minutes)
        }
    }

    private mutating func put(_ table: DBTable, _ row: JSONObject) {
        switch table {
        case .projects: Self.put(&projects, row) { $0.id == $1.id }
        case .tasks: Self.put(&tasks, row) { $0.id == $1.id }
        case .checklist: Self.put(&checklist, row) { $0.id == $1.id }
        case .attachments: Self.put(&attachments, row) { $0.id == $1.id }
        case .eventPrefs: Self.put(&eventPrefs, row) { $0.eventKey == $1.eventKey }
        case .calendarPrefs: Self.put(&calendarPrefs, row) { $0.calendarKey == $1.calendarKey }
        case .habits:
            guard var data = habitData else { return }
            Self.put(&data.habits, row) { $0.id == $1.id }
            habitData = data
        }
    }

    private static func put<T: Codable>(_ list: inout [T], _ row: JSONObject, same: (T, T) -> Bool) {
        guard let value = try? TLJSON.value(T.self, from: row) else { return }
        if let i = list.firstIndex(where: { same($0, value) }) { list[i] = value } else { list.append(value) }
    }

    private static func merge<T: Codable>(_ value: T, _ fields: JSONObject) -> T {
        guard var row = try? TLJSON.object(value) else { return value }
        for (key, field) in fields {
            if field == .null { row.removeValue(forKey: key) } else { row[key] = field }
        }
        return (try? TLJSON.value(T.self, from: row)) ?? value
    }

    private mutating func change(_ table: DBTable, id: String, _ fields: JSONObject, now: Date) {
        let uuid = UUID(uuidString: id)
        switch table {
        case .projects:
            if let i = projects.firstIndex(where: { $0.id == uuid }) { projects[i] = Self.merge(projects[i], fields) }
        case .tasks:
            guard let i = tasks.firstIndex(where: { $0.id == uuid }) else { return }
            let before = tasks[i]
            var after = Self.merge(before, fields)
            if after.status != .done {
                after.completedAt = nil
            } else if before.status != .done {
                after.completedAt = now
            }
            tasks[i] = after
        case .checklist:
            if let i = checklist.firstIndex(where: { $0.id == uuid }) { checklist[i] = Self.merge(checklist[i], fields) }
        case .attachments:
            if let i = attachments.firstIndex(where: { $0.id == uuid }) { attachments[i] = Self.merge(attachments[i], fields) }
        case .eventPrefs:
            if let i = eventPrefs.firstIndex(where: { $0.eventKey == id }) { eventPrefs[i] = Self.merge(eventPrefs[i], fields) }
        case .calendarPrefs:
            if let i = calendarPrefs.firstIndex(where: { $0.calendarKey == id }) { calendarPrefs[i] = Self.merge(calendarPrefs[i], fields) }
        case .habits:
            if let i = habitData?.habits.firstIndex(where: { $0.id == uuid }), let before = habitData?.habits[i] {
                habitData?.habits[i] = HabitData.keepingRule(before: before, after: Self.merge(before, fields),
                                                             today: Day(date: now))
            }
        }
    }

    private mutating func remove(_ table: DBTable, id: String) {
        let uuid = UUID(uuidString: id)
        switch table {
        case .checklist: checklist.removeAll { $0.id == uuid }
        case .attachments: attachments.removeAll { $0.id == uuid }
        case .eventPrefs: eventPrefs.removeAll { $0.eventKey == id }
        case .calendarPrefs: calendarPrefs.removeAll { $0.calendarKey == id }
        case .tasks, .projects, .habits: break  // nunca se apaga: usa deleted_at / archived_at
        }
    }

    private mutating func closeDay(_ date: Day, note: String) {
        let done = liveTasks.filter { $0.status == .done && $0.completedAt.map { Day(date: $0) } == date }.count
        let pending = liveTasks.filter { task in
            task.isOpen && ((task.dueDate.map { $0 <= date } ?? false) || task.scheduledAt.map { Day(date: $0) } == date)
        }.count
        reviews.removeAll { $0.date == date }
        reviews.append(DayReview(date: date, doneCount: done, pendingCount: pending, note: note))
    }

    private static let proposalFields = ["title", "description", "project_id", "due_date", "due_time",
                                         "scheduled_at", "duration_min", "priority"]

    private mutating func decide(_ id: UUID, accept: Bool, edit: JSONObject?, localID: UUID, now: Date) {
        guard let i = proposals.firstIndex(where: { $0.id == id }), proposals[i].status == .pending else { return }
        guard accept else {
            proposals[i].status = .discarded
            return
        }
        let proposal = proposals[i]
        var data = proposal.payload.merging(edit ?? [:]) { _, new in new }
        data = data.filter { Self.proposalFields.contains($0.key) }
        if let taskID = proposal.taskID, let j = tasks.firstIndex(where: { $0.id == taskID }) {
            let keys = proposal.kind == .deadline ? ["due_date", "due_time"] : ["scheduled_at", "duration_min"]
            let old = (try? TLJSON.object(tasks[j])) ?? [:]
            proposals[i].previous = Dictionary(uniqueKeysWithValues: keys.map { ($0, old[$0] ?? .null) })
            tasks[j] = Self.merge(tasks[j], data.filter { keys.contains($0.key) })
        } else {
            guard let title = data["title"]?.stringValue else { return }
            var task = TaskItem(id: localID, title: title)
            task.createdAt = now
            task = Self.merge(task, data)
            task.source = "agent:" + proposal.agent
            task.agentName = proposal.agent
            task.agentState = .mine
            tasks.append(task)
            proposals[i].previous = ["created": .bool(true)]
            proposals[i].taskID = localID
        }
        proposals[i].status = edit == nil ? .accepted : .edited
    }

    private mutating func undo(_ id: UUID, now: Date) {
        guard let i = proposals.firstIndex(where: { $0.id == id }), proposals[i].status != .pending else { return }
        let previous = proposals[i].previous ?? [:]
        if proposals[i].status != .discarded, let taskID = proposals[i].taskID,
           let j = tasks.firstIndex(where: { $0.id == taskID }) {
            if previous["created"] != nil {
                tasks[j].deletedAt = now
                proposals[i].taskID = nil
            } else {
                tasks[j] = Self.merge(tasks[j], previous)
            }
        }
        proposals[i].status = .pending
        proposals[i].previous = nil
    }

    private mutating func fromBriefing(_ date: Day, ref: String, projectID: UUID?, localID: UUID, now: Date) {
        guard let item = briefing(date)?.payload.agentPending?.first(where: { $0.ref == ref }) else { return }
        if let i = tasks.firstIndex(where: { $0.source == "briefing" && $0.externalRef == ref }) {
            tasks[i].deletedAt = nil
            tasks[i].archivedAt = nil
            return
        }
        var task = TaskItem(id: localID, title: item.title, projectID: projectID)
        task.description = [item.status, item.nextStep].compactMap { $0 }.joined(separator: "\n")
        task.source = "briefing"
        task.externalRef = ref
        task.agentName = item.agent
        task.agentState = .mine
        task.createdAt = now
        tasks.append(task)
    }

    /// Próxima ocorrência no modo Demo. No Supabase quem faz isso é o banco.
    public func nextOccurrence(of task: TaskItem, today: Day) -> TaskItem? {
        guard let every = task.recurInterval, every > 0, let unit = task.recurUnit else { return nil }
        let calendar = Calendar.app()
        let start = (task.dueDate ?? today).date(minute: 720)
        var next = start
        var steps = 0
        repeat {
            steps += 1
            let amount = every * steps
            let added: Date?
            switch unit {
            case .hours: added = calendar.date(byAdding: .hour, value: amount, to: start)
            case .days: added = calendar.date(byAdding: .day, value: amount, to: start)
            case .weeks: added = calendar.date(byAdding: .day, value: 7 * amount, to: start)
            case .months: added = calendar.date(byAdding: .month, value: amount, to: start)
            case .years: added = calendar.date(byAdding: .year, value: amount, to: start)
            }
            next = added ?? start.addingTimeInterval(Double(amount) * 86_400)
        } while Day(date: next) < today && steps < 1000
        var copy = task
        copy.id = UUID()
        copy.status = .todo
        copy.completedAt = nil
        copy.dueDate = Day(date: next)
        copy.scheduledAt = task.scheduledAt.map { $0.addingTimeInterval(next.timeIntervalSince(start)) }
        copy.remindAt = nil
        return copy
    }
}
