import Foundation

/// Geometria da agenda em grade (Semana do Mac e régua de arraste do iPhone).
/// Garante que dois blocos desenhados nunca ocupem o mesmo espaço.
public enum BlockLayout {
    public struct Block: Sendable {
        public let item: AgendaItem
        /// Trecho desenhado: recortado na janela e, se preciso, esticado até a altura mínima.
        public let start: Date
        public let end: Date
        public let column: Int
    }

    public struct Group: Sendable {
        public let blocks: [Block]
        /// Todos os itens do grupo, inclusive os que ficaram no "+N".
        public let items: [AgendaItem]
        public let columns: Int
        /// Sobreposição real de horário, não a criada pela altura mínima.
        public let isConflict: Bool
        public var hiddenCount: Int { items.count - blocks.count }
        public var start: Date { blocks.first?.start ?? .distantPast }
    }

    /// Um bloco mais curto que `minimumMinutes` ganha altura; se isso o faria encostar no vizinho,
    /// os dois vão para colunas diferentes em vez de um cobrir o outro.
    public static func groups(_ agenda: [AgendaItem], window: DateInterval, minimumMinutes: Int = 0,
                              maxColumns: Int = OverlapLayout.maxVisibleColumns) -> [Group] {
        let minimum = min(Double(max(minimumMinutes, 0)) * 60, window.duration)
        var real: [String: AgendaItem] = [:]
        var drawn: [AgendaItem] = []
        for item in agenda where item.end > item.start && item.start < window.end && item.end > window.start {
            if real[item.id] != nil { continue }
            real[item.id] = item
            var start = max(item.start, window.start)
            let end = min(max(min(item.end, window.end), start.addingTimeInterval(minimum)), window.end)
            start = min(start, end.addingTimeInterval(-minimum))
            drawn.append(AgendaItem(id: item.id, kind: item.kind, title: item.title, start: start, end: end))
        }
        let limit = max(maxColumns, 1)
        return OverlapLayout.clusters(drawn).map { cluster in
            let items = cluster.items.compactMap { real[$0.item.id] }
            let blocks = cluster.items.filter { $0.columnIndex < limit }.compactMap { placed in
                real[placed.item.id].map {
                    Block(item: $0, start: placed.item.start, end: placed.item.end, column: placed.columnIndex)
                }
            }
            return Group(blocks: blocks, items: items, columns: min(cluster.columnCount, limit),
                         isConflict: DayTimeline.overlap(items) != nil)
        }
    }

    /// Quantas colunas cabem na largura sem esmagar os cards (até três). Havendo "+N", `badge` é reservado.
    public static func columnLimit(needed: Int, width: Double, minimumWidth: Double = 28, badge: Double = 30) -> Int {
        let wanted = min(needed, OverlapLayout.maxVisibleColumns)
        if needed == wanted, Double(wanted) * minimumWidth <= width { return max(wanted, 1) }
        let fits = Int((width - badge) / minimumWidth)
        return max(min(fits, wanted), 1)
    }
}
