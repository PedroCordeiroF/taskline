import Foundation

/// Como os vizinhos de um item se distribuem em volta dele. É aqui que entra, depois, a regra
/// para pastas grandes (2º anel ou "+N"), sem mexer no resto do desenho.
public protocol OrbitRule: Sendable {
    /// Ângulos (radianos) e raio do anel. `back` é a direção de quem está no centro do anel de cima
    /// (`nil` no item do meio).
    func ring(count: Int, back: Double?) -> (angles: [Double], radius: Double)
}

/// Um anel só, com todos à mesma distância angular; o raio cresce para ninguém encostar.
public struct EqualRing: OrbitRule {
    public var minimum: Double
    public var spacing: Double
    public init(minimum: Double = 112, spacing: Double = 108) {
        self.minimum = minimum
        self.spacing = spacing
    }

    public func ring(count: Int, back: Double?) -> (angles: [Double], radius: Double) {
        guard count > 0 else { return ([], minimum) }
        // a ligação com quem está acima ocupa uma vaga, para nenhum filho cair em cima dela
        let slots = count + (back == nil ? 0 : 1)
        let step = 2 * Double.pi / Double(slots)
        let first: Double
        if let back {
            first = back + step
        } else if count == 1 {
            first = Double.pi / 2
        } else if count == 2 {
            first = 0
        } else {
            first = -Double.pi / 2 + step / 2
        }
        let angles: [Double] = (0..<count).map { first + Double($0) * step }
        return (angles, max(minimum, Double(slots) * spacing / (2 * Double.pi)))
    }
}

/// Lado do nome em volta do disco.
public enum LabelSide: Sendable, CaseIterable { case below, above, left, right }

/// Posições por regra: a pasta do projeto no centro, os itens em volta, e quem é citado em volta
/// de quem cita. Mesmo conteúdo, mesmo desenho.
public enum GraphOrbit {
    public typealias Point = GraphLayout.Point

    /// Meia largura e meia altura que um item ocupa, contando o nome.
    static let halfItem = Point(68, 52)
    /// Raio do item sem ninguém em volta.
    static let leaf = 54.0

    public static func layout(_ graph: StudioGraph, rule: some OrbitRule = EqualRing(), aspect: Double = 1.4) -> [String: Point] {
        guard !graph.nodes.isEmpty else { return [:] }
        let byID = Dictionary(graph.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func order(_ a: String, _ b: String) -> Bool {
            let x = byID[a]!, y = byID[b]!
            let ranks = (rank(x.kind), rank(y.kind))
            if ranks.0 != ranks.1 { return ranks.0 < ranks.1 }
            let names = (StudioDoc.slug(x.title), StudioDoc.slug(y.title))
            return names.0 == names.1 ? a < b : names.0 < names.1
        }
        /// A pasta do item, se ela está no desenho.
        func home(_ node: GraphNode) -> String? {
            guard node.kind != .project, let name = node.project else { return nil }
            let id = StudioGraph.projectID(name)
            return byID[id] == nil ? nil : id
        }

        // quem pode ficar no meio de quem: item do mesmo projeto (ou qualquer um, para item sem pasta)
        var citers: [String: [String]] = [:]
        var cites: [String: [String]] = [:]
        for edge in graph.edges where edge.kind != .belongs {
            guard let from = byID[edge.from], let to = byID[edge.to], from.kind != .project, to.kind != .project else { continue }
            cites[from.id, default: []].append(to.id)
            if home(to) == nil || home(from) == home(to) { citers[to.id, default: []].append(from.id) }
        }

        var children: [String: [String]] = [:]
        var placed: Set<String> = []
        var roots: [String] = []
        var queue: [String] = []
        var head = 0
        func take(_ id: String, under parent: String?) {
            guard placed.insert(id).inserted else { return }
            if let parent { children[parent, default: []].append(id) } else { roots.append(id) }
            queue.append(id)
        }
        func spread() {
            while head < queue.count {
                let parent = queue[head]
                head += 1
                if byID[parent]!.kind == .project { continue }
                for next in (cites[parent] ?? []).sorted(by: order)
                where !placed.contains(next) && citers[next]?.contains(parent) == true {
                    take(next, under: parent)
                }
            }
        }

        let folders = graph.nodes.filter { $0.kind == .project }.map(\.id).sorted(by: order)
        for folder in folders { take(folder, under: nil) }
        let members = graph.nodes.filter { $0.kind != .project }.map(\.id).sorted(by: order)
        for id in members {
            if let folder = home(byID[id]!), citers[id] == nil { take(id, under: folder) }
        }
        spread()
        // citações em círculo dentro do projeto: o primeiro volta para a pasta
        for id in members where !placed.contains(id) {
            if let folder = home(byID[id]!) {
                take(id, under: folder)
                spread()
            }
        }
        // item de outro projeto (pasta fora do desenho) que cita alguém daqui fica em volta do citado
        for id in members where !placed.contains(id) && byID[id]!.project != nil && citers[id] == nil {
            if let target = (cites[id] ?? []).sorted(by: order).first(where: { placed.contains($0) }) { take(id, under: target) }
        }
        spread()
        // sem pasta: quem cita outros vira centro do próprio grupo
        for id in members where !placed.contains(id) && citers[id] == nil && cites[id] != nil {
            take(id, under: nil)
            spread()
        }
        var loose: [String] = []
        for id in members where !placed.contains(id) {
            if cites[id] == nil && citers[id] == nil {
                placed.insert(id)
                loose.append(id)
            } else {
                take(id, under: nil)
                spread()
            }
        }

        // raio de cada ramo, de baixo para cima
        var radius: [String: Double] = [:]
        var distance: [String: Double] = [:]
        for id in queue.reversed() {
            guard let below = children[id] else { radius[id] = leaf; continue }
            let (_, ring) = rule.ring(count: below.count, back: byID[id]!.kind == .project || roots.contains(id) ? nil : 0)
            let slots = below.count + (byID[id]!.kind == .project || roots.contains(id) ? 0 : 1)
            let half = sin(Double.pi / Double(max(slots, 2)))
            let widest = below.map { radius[$0]! }.max()!
            var reach = leaf
            for child in below {
                let own = radius[child]!
                var far = ring
                if own > leaf {
                    // o ramo vai mais longe, até não passar por cima dos vizinhos
                    let neighbor = below.count > 1 ? widest : leaf
                    far = max(ring + own - leaf, slots > 2 ? (own + min(neighbor, own)) / (2 * half) : 0)
                }
                distance[child] = far
                reach = max(reach, far + own)
            }
            radius[id] = reach
        }

        // posição dentro do grupo, de cima para baixo
        var local: [String: Point] = [:]
        var back: [String: Double] = [:]
        var groups: [[String]] = []
        for root in roots {
            local[root] = Point(0, 0)
            var group = [root]
            var at = 0
            while at < group.count {
                let id = group[at]
                at += 1
                guard let below = children[id] else { continue }
                let angles = rule.ring(count: below.count, back: back[id]).angles
                for (child, angle) in zip(below, angles) {
                    let center = local[id]!
                    local[child] = Point(center.x + distance[child]! * cos(angle), center.y + distance[child]! * sin(angle))
                    back[child] = angle + Double.pi
                    group.append(child)
                }
            }
            groups.append(group)
        }
        return pack(groups, loose: loose, local: local, aspect: aspect)
    }

    private static func rank(_ kind: GraphNode.Kind) -> Int {
        switch kind {
        case .project: return 0
        case .doc: return 1
        case .knowledge: return 2
        case .skill: return 3
        case .task: return 4
        }
    }

    /// Grupos em fileiras, na ordem em que vieram; os soltos numa fileira no fim.
    private static func pack(_ groups: [[String]], loose: [String], local: [String: Point], aspect: Double) -> [String: Point] {
        struct Box { var ids: [String]; var minX, minY, width, height: Double }
        let boxes = groups.map { ids -> Box in
            let xs = ids.map { local[$0]!.x }, ys = ids.map { local[$0]!.y }
            let minX = xs.min()! - halfItem.x, minY = ys.min()! - halfItem.y
            return Box(ids: ids, minX: minX, minY: minY, width: xs.max()! + halfItem.x - minX, height: ys.max()! + halfItem.y - minY)
        }
        let area = boxes.reduce(0) { $0 + $1.width * $1.height } + Double(loose.count) * halfItem.x * halfItem.y * 4
        let width = max(boxes.map(\.width).max() ?? 0, (area * max(aspect, 0.3)).squareRoot() * 1.1)
        var rows: [[Box]] = [[]]
        var used = 0.0
        for box in boxes {
            if used + box.width > width, !rows[rows.count - 1].isEmpty {
                rows.append([])
                used = 0
            }
            rows[rows.count - 1].append(box)
            used += box.width
        }
        var out: [String: Point] = [:]
        var top = 0.0
        for row in rows where !row.isEmpty {
            let tall = row.map(\.height).max()!
            var left = -row.reduce(0) { $0 + $1.width } / 2
            for box in row {
                let dx = left - box.minX, dy = top + (tall - box.height) / 2 - box.minY
                for id in box.ids { out[id] = Point(local[id]!.x + dx, local[id]!.y + dy) }
                left += box.width
            }
            top += tall
        }
        let perRow = max(1, Int(width / (halfItem.x * 2)))
        var at = 0
        while at < loose.count {
            let row = loose[at..<min(at + perRow, loose.count)]
            for (i, id) in row.enumerated() {
                out[id] = Point((Double(i) - Double(row.count - 1) / 2) * halfItem.x * 2, top + halfItem.y)
            }
            top += halfItem.y * 2
            at += perRow
        }
        let middle = top / 2
        return out.mapValues { Point($0.x, $0.y - middle) }
    }

    /// O nome vai para o lado livre: o que fica mais longe das linhas do item.
    public static func labelSides(_ graph: StudioGraph, positions: [String: Point]) -> [String: LabelSide] {
        var directions: [String: [Double]] = [:]
        for edge in graph.edges {
            guard let a = positions[edge.from], let b = positions[edge.to] else { continue }
            directions[edge.from, default: []].append(atan2(b.y - a.y, b.x - a.x))
            directions[edge.to, default: []].append(atan2(a.y - b.y, a.x - b.x))
        }
        // na ordem de preferência
        let sides: [(LabelSide, Double)] = [(.below, Double.pi / 2), (.above, -Double.pi / 2), (.left, Double.pi), (.right, 0)]
        var out: [String: LabelSide] = [:]
        for node in graph.nodes {
            let lines = directions[node.id] ?? []
            let scored = sides.map { side, angle in
                (side, lines.map { abs(atan2(sin($0 - angle), cos($0 - angle))) }.min() ?? Double.pi)
            }
            out[node.id] = scored.first { $0.1 >= 0.9 }?.0 ?? scored.max { $0.1 < $1.1 }!.0
        }
        return out
    }
}

/// O que o anel em volta do disco diz.
public enum GraphState: Sendable, Equatable { case proposal, done, waiting, blocked, stale }

/// Um mapa pronto para desenhar: filtrado, com estado, posição e lado do nome já calculados.
public struct GraphScene: Sendable {
    public var graph: StudioGraph
    public var states: [String: GraphState]
    public var positions: [String: GraphLayout.Point]
    public var labels: [String: LabelSide]
    /// Meia largura e meia altura do desenho.
    public var half: GraphLayout.Point

    public init(graph: StudioGraph, docs: [StudioDoc], tasks: [TaskItem], proposals: Set<String>,
                layered: Bool = false, aspect: Double = 1.4) {
        self.graph = graph
        // uma passada em cada lista, em vez de uma busca por item a cada quadro
        var states: [String: GraphState] = [:]
        for item in StudioGraph.stale(docs) { states[item.doc.id] = .stale }
        for task in tasks {
            let id = StudioGraph.taskID(task.id)
            if task.status == .done { states[id] = .done }
            else if task.agentState == .awaitingOK { states[id] = .waiting }
            else if task.blocker != nil { states[id] = .blocked }
        }
        for id in proposals { states[id] = .proposal }
        self.states = states
        positions = layered ? GraphLayout.layers(graph.nodes) : GraphOrbit.layout(graph, aspect: aspect)
        labels = GraphOrbit.labelSides(graph, positions: positions)
        half = GraphLayout.Point((positions.values.map { abs($0.x) }.max() ?? 0) + GraphOrbit.halfItem.x,
                                 (positions.values.map { abs($0.y) }.max() ?? 0) + GraphOrbit.halfItem.y)
    }
}
