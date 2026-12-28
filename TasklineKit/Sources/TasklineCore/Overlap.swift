import Foundation

public enum AgendaKind: String, Sendable { case meeting, task }

/// Reunião ou bloco de tarefa com hora. O fim não conta: 10h às 11h e 11h às 12h não se sobrepõem.
public struct AgendaItem: Identifiable, Hashable, Sendable {
    public static let defaultTaskMinutes = 30

    public let id: String
    public let kind: AgendaKind
    public let title: String
    public let start: Date
    public let end: Date

    public init(id: String, kind: AgendaKind, title: String, start: Date, end: Date) {
        self.id = id
        self.kind = kind
        self.title = title
        self.start = start
        self.end = max(start, end)
    }

    /// Tarefa sem hora, cancelada, arquivada ou apagada não ocupa a agenda.
    public init?(task: TaskItem) {
        guard let start = task.scheduledAt, task.status != .canceled,
              task.deletedAt == nil, task.archivedAt == nil else { return nil }
        let minutes = task.durationMin ?? Self.defaultTaskMinutes
        self.init(id: "task:" + task.id.uuidString, kind: .task, title: task.title,
                  start: start, end: start.addingTimeInterval(Double(minutes) * 60))
    }

    /// A próxima reunião que ainda não acabou.
    public static func nextMeetingID(_ items: [AgendaItem], after now: Date) -> String? {
        items.filter { $0.kind == .meeting && $0.end > now }.min { $0.start < $1.start }?.id
    }

    /// Evento de dia inteiro é faixa no topo, não ocupa horas.
    public init?(event: LocalEvent) {
        guard !event.allDay else { return nil }
        self.init(id: "event:" + event.key, kind: .meeting, title: event.title, start: event.start, end: event.end)
    }
}

/// União de intervalos: a mesma hora nunca é contada duas vezes.
public enum IntervalUnion {
    public static func merge(_ intervals: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for next in intervals.filter({ $0.duration > 0 }).sorted(by: { $0.start < $1.start }) {
            if let last = result.last, next.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, next.end))
            } else {
                result.append(next)
            }
        }
        return result
    }

    /// Ocupado dentro da janela (ex.: o dia de trabalho).
    public static func busy(_ items: [AgendaItem], in window: DateInterval) -> [DateInterval] {
        merge(items.compactMap { item in
            let start = max(item.start, window.start), end = min(item.end, window.end)
            return start < end ? DateInterval(start: start, end: end) : nil
        })
    }

    public static func free(_ items: [AgendaItem], in window: DateInterval) -> [DateInterval] {
        var cursor = window.start
        var gaps: [DateInterval] = []
        for block in busy(items, in: window) {
            if block.start > cursor { gaps.append(DateInterval(start: cursor, end: block.start)) }
            cursor = block.end
        }
        if cursor < window.end { gaps.append(DateInterval(start: cursor, end: window.end)) }
        return gaps
    }

    public static func minutes(_ intervals: [DateInterval]) -> Int {
        Int(intervals.reduce(0) { $0 + $1.duration } / 60)
    }
}

/// Grupos de sobreposição (reuniões e tarefas juntas) e a coluna de cada item.
public enum OverlapLayout {
    public static let maxVisibleColumns = 3

    public struct Placed: Hashable, Sendable {
        public let item: AgendaItem
        public let columnIndex: Int
    }

    public struct Cluster: Sendable {
        /// Todos os itens do grupo, por horário. A lista do iPhone usa estes.
        public let items: [Placed]
        public let columnCount: Int
        /// Cabeçalho "Conflito" no iPhone e selo no Mac.
        public var isConflict: Bool { items.count > 1 }
        public var visibleColumnCount: Int { min(columnCount, OverlapLayout.maxVisibleColumns) }
        /// O que a grade do Mac desenha.
        public var visible: [Placed] { items.filter { $0.columnIndex < OverlapLayout.maxVisibleColumns } }
        /// O "+N".
        public var hiddenCount: Int { items.count - visible.count }
    }

    /// Itens com o mesmo `id` entram uma vez (convite repetido em dois calendários).
    /// Item sem duração fica de fora.
    public static func clusters(_ input: [AgendaItem]) -> [Cluster] {
        var seen = Set<String>()
        let sorted = input
            .filter { $0.end > $0.start }
            .sorted { ($0.start, $1.end, $0.id) < ($1.start, $0.end, $1.id) }
            .filter { seen.insert($0.id).inserted }
        var result: [Cluster] = []
        var placed: [Placed] = []
        var columnEnds: [Date] = []
        var clusterEnd = Date.distantPast

        func close() {
            if !placed.isEmpty { result.append(Cluster(items: placed, columnCount: columnEnds.count)) }
            placed = []
            columnEnds = []
        }

        for item in sorted {
            if item.start >= clusterEnd { close() }
            let column = columnEnds.firstIndex { $0 <= item.start } ?? columnEnds.count
            if column == columnEnds.count { columnEnds.append(item.end) } else { columnEnds[column] = item.end }
            placed.append(Placed(item: item, columnIndex: column))
            clusterEnd = max(clusterEnd, item.end)
        }
        close()
        return result
    }

    /// Quantos grupos em conflito há (topo de Hoje e pulso do Briefing).
    public static func conflictCount(_ items: [AgendaItem]) -> Int {
        clusters(items).filter(\.isConflict).count
    }
}
