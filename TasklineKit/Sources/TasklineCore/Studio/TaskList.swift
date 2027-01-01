import Foundation

/// As regras da lista de tarefas (Agenda › Tarefas no iPhone, Agenda › Lista e a coluna "Sem hora" no Mac).
public enum TaskList {
    public enum Mode: String, CaseIterable, Identifiable, Sendable {
        case open = "Abertas", blocked = "Bloqueadas", agent = "Com agente", archive = "Arquivo"
        public var id: String { rawValue }
    }

    public enum Bucket: String, CaseIterable, Sendable {
        case overdue = "Atrasadas", today = "Hoje", next = "Próximas", undated = "Sem data"
    }

    public struct Group: Identifiable {
        public let bucket: Bucket
        public let tasks: [TaskItem]
        public var id: String { bucket.rawValue }
    }

    public static func includes(_ task: TaskItem, _ mode: Mode) -> Bool {
        guard task.deletedAt == nil else { return false }
        switch mode {
        case .open: return task.isOpen
        case .blocked: return task.isOpen && task.blocker != nil
        case .agent: return task.isOpen && task.holder != nil
        case .archive: return !task.isOpen
        }
    }

    /// Prazo vencido é atraso mesmo com hora marcada; depois vale a hora marcada ou o prazo.
    public static func bucket(_ task: TaskItem, today: Day) -> Bucket {
        let due = task.dueDate
        let scheduled = task.scheduledAt.map { Day(date: $0) }
        if let due, due < today { return .overdue }
        if due == today || scheduled == today { return .today }
        if let scheduled { return scheduled > today || due != nil ? .next : .overdue }
        return due == nil ? .undated : .next
    }

    private static func order(_ task: TaskItem) -> (String, Double, String) {
        let scheduled = task.scheduledAt.map { Day(date: $0).value }
        let day = [scheduled, task.dueDate?.value].compactMap { $0 }.min() ?? "9999"
        return (day, task.scheduledAt?.timeIntervalSince1970 ?? .greatestFiniteMagnitude, task.title.lowercased())
    }

    public static func sorted(_ tasks: [TaskItem]) -> [TaskItem] { tasks.sorted { order($0) < order($1) } }

    /// Só as seções que têm algo.
    public static func groups(_ tasks: [TaskItem], today: Day) -> [Group] {
        let sorted = sorted(tasks)
        return Bucket.allCases.compactMap { bucket in
            let found = sorted.filter { self.bucket($0, today: today) == bucket }
            return found.isEmpty ? nil : Group(bucket: bucket, tasks: found)
        }
    }
}
