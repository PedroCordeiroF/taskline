import Foundation

/// Tudo que as telas mostram. Vem do Supabase ou do modo Demo.
public struct Snapshot: Codable, Sendable {
    public var projects: [Project] = []
    public var tasks: [TaskItem] = []
    public var checklist: [ChecklistItem] = []
    public var attachments: [TaskAttachment] = []
    public var proposals: [AgentProposal] = []
    public var reviews: [DayReview] = []
    public var briefings: [DailyBriefing] = []
    public var events: [CalendarEvent] = []
    public var eventPrefs: [EventPrefs] = []
    public var calendarPrefs: [CalendarPref] = []
    /// Nil quando o banco ainda não tem Hábitos (migração 002): o app segue normal e esconde a parte.
    public var habitData: HabitData?
    public init() {}

    public func project(_ id: UUID?) -> Project? { projects.first { $0.id == id } }
    public func task(_ id: UUID?) -> TaskItem? { tasks.first { $0.id == id } }
    public func checklist(of taskID: UUID) -> [ChecklistItem] {
        checklist.filter { $0.taskID == taskID }.sorted { ($0.position, $0.title) < ($1.position, $1.title) }
    }
    public func links(of taskID: UUID) -> [TaskAttachment] { attachments.filter { $0.taskID == taskID } }
    public func briefing(_ day: Day) -> DailyBriefing? { briefings.first { $0.date == day } }
    public var liveTasks: [TaskItem] { tasks.filter { $0.deletedAt == nil } }
    public var pendingProposals: [AgentProposal] { proposals.filter { $0.status == .pending } }

    /// "Virar tarefa" já usado para essa pendência?
    public func briefingTask(ref: String) -> TaskItem? {
        liveTasks.first { $0.source == "briefing" && $0.externalRef == ref }
    }

    /// Reuniões e blocos de um dia, para a grade e para as horas ocupadas.
    public func agenda(on day: Day) -> [AgendaItem] {
        let start = day.date(), end = day.adding(days: 1).date()
        let meetings = events.filter { !$0.allDay && $0.startsAt < end && $0.endsAt > start }
            .map { AgendaItem(id: "event:" + $0.eventKey, kind: .meeting, title: $0.title, start: $0.startsAt, end: $0.endsAt) }
        let blocks = liveTasks.compactMap { AgendaItem(task: $0) }.filter { $0.start >= start && $0.start < end }
        return meetings + blocks
    }
}
