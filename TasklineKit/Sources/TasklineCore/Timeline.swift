import Foundation

/// Linha do dia do iPhone: janelas livres, itens sozinhos e grupos em conflito.
public enum DayTimeline {
    public enum Row: Identifiable, Hashable, Sendable {
        case free(DateInterval)
        case single(AgendaItem)
        /// `overlap` é o trecho em que os itens de fato se sobrepõem.
        case conflict(overlap: DateInterval, items: [AgendaItem])

        public var id: String {
            switch self {
            case .free(let gap): return "free:\(Int(gap.start.timeIntervalSince1970))"
            case .single(let item): return item.id
            case .conflict(_, let items): return "conflict:" + items.map(\.id).joined(separator: "|")
            }
        }

        public var end: Date {
            switch self {
            case .free(let gap): return gap.end
            case .single(let item): return item.end
            case .conflict(_, let items): return items.map(\.end).max() ?? .distantPast
            }
        }

        public var start: Date {
            switch self {
            case .free(let gap): return gap.start
            case .single(let item): return item.start
            case .conflict(_, let items): return items.first?.start ?? .distantPast
            }
        }
    }

    /// Do primeiro ao último pedaço em que há dois ou mais itens ao mesmo tempo.
    public static func overlap(_ items: [AgendaItem]) -> DateInterval? {
        var shared: [DateInterval] = []
        for (index, a) in items.enumerated() {
            for b in items.dropFirst(index + 1) {
                let start = max(a.start, b.start), end = min(a.end, b.end)
                if start < end { shared.append(DateInterval(start: start, end: end)) }
            }
        }
        guard let first = shared.map(\.start).min(), let last = shared.map(\.end).max() else { return nil }
        return DateInterval(start: first, end: last)
    }

    /// Linha para onde o botão "Agora" leva: a atual ou a próxima; passado o dia, a última.
    public static func currentRowID(_ rows: [Row], now: Date) -> String? {
        (rows.first { $0.end > now } ?? rows.last)?.id
    }

    /// `done`: itens concluídos aparecem, mas não geram conflito.
    public static func rows(_ agenda: [AgendaItem], window: DateInterval, done: Set<String> = [],
                            minimumGap: TimeInterval = 15 * 60) -> [Row] {
        let finished = agenda.filter { done.contains($0.id) }
        var rows: [Row] = finished.map { .single($0) }
        for cluster in OverlapLayout.clusters(agenda.filter { !done.contains($0.id) }) {
            let items = cluster.items.map(\.item)
            if let shared = overlap(items) {
                rows.append(.conflict(overlap: shared, items: items))
            } else {
                rows.append(contentsOf: items.map { .single($0) })
            }
        }
        rows += IntervalUnion.free(agenda, in: window).filter { $0.duration >= minimumGap }.map { .free($0) }
        return rows.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
}

/// Régua de um dia usada ao arrastar no iPhone: altura na tela vira horário.
public struct DayRuler: Equatable, Sendable {
    public var top: Double
    public var bottom: Double
    public var startMinute: Int
    public var endMinute: Int

    public init(top: Double, bottom: Double, startMinute: Int = 7 * 60, endMinute: Int = 21 * 60) {
        self.top = top
        self.bottom = max(bottom, top + 1)
        self.startMinute = startMinute
        self.endMinute = endMinute
    }

    public func y(minute: Int) -> Double {
        let fraction = Double(minute - startMinute) / Double(endMinute - startMinute)
        return top + (bottom - top) * min(max(fraction, 0), 1)
    }

    public func minute(y: Double) -> Int {
        let fraction = min(max((y - top) / (bottom - top), 0), 1)
        return startMinute + Int(fraction * Double(endMinute - startMinute))
    }

    /// Encaixe magnético: horário redondo, sempre dentro de uma janela livre.
    /// `nil` quando o dedo está sobre um compromisso ou a janela não comporta a tarefa.
    public func snap(minute: Int, duration: Int, free: [ClosedRange<Int>], step: Int = 15) -> Int? {
        guard let gap = free.first(where: { $0.contains(minute) && $0.upperBound - $0.lowerBound >= duration }) else { return nil }
        let rounded = Int((Double(minute) / Double(step)).rounded()) * step
        return min(max(rounded, gap.lowerBound), gap.upperBound - duration)
    }

    /// Janelas livres do dia, em minutos depois da meia-noite.
    public func free(_ agenda: [AgendaItem], dayStart: Date) -> [ClosedRange<Int>] {
        let window = DateInterval(start: dayStart.addingTimeInterval(Double(startMinute) * 60),
                                  end: dayStart.addingTimeInterval(Double(endMinute) * 60))
        return IntervalUnion.free(agenda, in: window).map { gap in
            Int(gap.start.timeIntervalSince(dayStart) / 60)...Int(gap.end.timeIntervalSince(dayStart) / 60)
        }
    }
}
