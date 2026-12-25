import Foundation

/// Mesma regra de `tasks_view` no banco.
public enum Urgency {
    public static let maxHighWithoutDate = 5

    public static func isOverdue(_ task: TaskItem, today: Day) -> Bool {
        task.isOpen && (task.dueDate.map { $0 < today } ?? false)
    }

    public static func isUrgent(_ task: TaskItem, today: Day) -> Bool {
        guard task.isOpen else { return false }
        if task.pinned { return true }
        if let due = task.dueDate { return due <= today }
        return task.priority == .high
    }

    /// Ordem: atrasada, vence hoje, fixada, alta sem prazo (no máximo 5 à vista).
    public static func urgent(_ tasks: [TaskItem], today: Day) -> (visible: [TaskItem], hidden: [TaskItem]) {
        func rank(_ t: TaskItem) -> Int {
            if let due = t.dueDate, due < today { return 0 }
            if t.dueDate == today { return 1 }
            return t.pinned ? 2 : 3
        }
        let all = tasks.filter { isUrgent($0, today: today) }.sorted {
            (rank($0), $0.dueDate?.value ?? "", $0.title) < (rank($1), $1.dueDate?.value ?? "", $1.title)
        }
        var high = 0
        var visible: [TaskItem] = []
        var hidden: [TaskItem] = []
        for task in all {
            if rank(task) == 3 { high += 1 }
            if rank(task) == 3, high > maxHighWithoutDate { hidden.append(task) } else { visible.append(task) }
        }
        return (visible, hidden)
    }
}
