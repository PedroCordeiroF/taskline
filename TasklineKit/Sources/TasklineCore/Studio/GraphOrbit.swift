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
    public init(minimum: Double = 96, spacing: Double = 72) {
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
/// de quem cita. Nenhum disco nem nome cai em cima de outro. Mesmo conteúdo, mesmo desenho.
public enum GraphOrbit {
    public typealias Point = GraphLayout.Point

    /// O desenho pronto: posições, lado de cada nome e em volta de quem cada item ficou.
    public struct Arrangement: Sendable {
        public var positions: [String: Point] = [:]
        public var labels: [String: LabelSide] = [:]
        public var parents: [String: String] = [:]
        /// Onde ficam os itens sem ligação, separados dos projetos.
        public var looseArea: Box? = nil
    }

    /// Retângulo que um disco ou um nome ocupa.
    public struct Box: Sendable {
        public var minX, minY, maxX, maxY: Double
        func moved(_ p: Point) -> Box { Box(minX: minX + p.x, minY: minY + p.y, maxX: maxX + p.x, maxY: maxY + p.y) }
        public func touches(_ o: Box, gap: Double = 0) -> Bool {
            minX < o.maxX + gap && o.minX < maxX + gap && minY < o.maxY + gap && o.minY < maxY + gap
        }
        /// A linha de `a` a `b` passa por dentro?
        func crossed(_ a: Point, _ b: Point) -> Bool {
            var t0 = 0.0, t1 = 1.0
            let dx = b.x - a.x, dy = b.y - a.y
            for (p, q) in [(-dx, a.x - minX), (dx, maxX - a.x), (-dy, a.y - minY), (dy, maxY - a.y)] {
                if p == 0 { if q < 0 { return false } } else if p < 0 { t0 = max(t0, q / p) } else { t1 = min(t1, q / p) }
            }
            return t0 < t1
        }
    }

    #if os(macOS)
    static let letter = 6.6, folderLetter = 8.6, line = 15.0
    #else
    static let letter = 6.6, folderLetter = 8.6, line = 15.0
    #endif

    /// Disco e nome de um item, com o centro do disco em (0, 0). Segue as medidas da tela.
    public static func boxes(_ node: GraphNode, side: LabelSide) -> [Box] {
        let folder = node.kind == .project
        let r = folder ? 20.0 : 15.0
        let most = side == .below || side == .above ? 128.0 : 112.0
        let text = Double(node.title.count) * (folder ? folderLetter : letter) + 4
        var wide = min(most, text), tall = text > most ? line * 2 + 2 : line + 2
        // "em <Projeto>" é mais uma linha
        if let outside = node.outside {
            wide = min(most, max(wide, Double(outside.count + 3) * letter + 4))
            tall += line
        }
        // o "+N" do cofre não tem nome embaixo
        if node.title.isEmpty { return [Box(minX: -r - 8, minY: -r - 8, maxX: r + 8, maxY: r + 8),
                                        Box(minX: 0, minY: 0, maxX: 0, maxY: 0)] }
        let label: Box
        switch side {
        case .below: label = Box(minX: -wide / 2, minY: r + 4, maxX: wide / 2, maxY: r + 4 + tall)
        case .above: label = Box(minX: -wide / 2, minY: -r - 4 - tall, maxX: wide / 2, maxY: -r - 4)
        case .left: label = Box(minX: -r - 6 - wide, minY: -tall / 2, maxX: -r - 6, maxY: tall / 2)
        case .right: label = Box(minX: r + 6, minY: -tall / 2, maxX: r + 6 + wide, maxY: tall / 2)
        }
        return [Box(minX: -r - 8, minY: -r - 8, maxX: r + 8, maxY: r + 8), label]
    }

    /// Retângulo que envolve todos os discos e nomes.
    public static func bounds(_ graph: StudioGraph, positions: [String: Point], labels: [String: LabelSide]) -> Box {
        var out: Box?
        for node in graph.nodes {
            guard let at = positions[node.id] else { continue }
            for box in boxes(node, side: labels[node.id] ?? .below).map({ $0.moved(at) }) {
                let all = out ?? box
                out = Box(minX: min(all.minX, box.minX), minY: min(all.minY, box.minY),
                          maxX: max(all.maxX, box.maxX), maxY: max(all.maxY, box.maxY))
            }
        }
        return out ?? Box(minX: 0, minY: 0, maxX: 0, maxY: 0)
    }

    private static func clash(_ a: [Box], _ b: [Box], gap: Double) -> Bool {
        a.contains { x in b.contains { x.touches($0, gap: gap) } }
    }

    /// O nome fica do lado sem linha, o mais virado para fora.
    private static func side(outward: Double?, lines: [Double]) -> LabelSide {
        let sides: [(LabelSide, Double)] = [(.below, Double.pi / 2), (.above, -Double.pi / 2), (.left, Double.pi), (.right, 0)]
        func apart(_ a: Double, _ b: Double) -> Double { abs(atan2(sin(a - b), cos(a - b))) }
        var best: (side: LabelSide, cost: Double) = (.below, .infinity)
        for (order, item) in sides.enumerated() {
            let clear = lines.map { apart($0, item.1) }.min() ?? Double.pi
            // em cima e embaixo o nome é mais estreito que a distância entre vizinhos; só por isso vale um pouco mais
            let cost = (clear >= 0.75 ? 0 : 10 + (0.75 - clear)) + (outward.map { apart($0, item.1) } ?? 0) + Double(order) * 0.05
            if cost < best.cost { best = (item.0, cost) }
        }
        return best.side
    }

    public static func layout(_ graph: StudioGraph, rule: some OrbitRule = EqualRing(), aspect: Double = 1.4) -> [String: Point] {
        arrange(graph, rule: rule, aspect: aspect).positions
    }

    public static func arrange(_ graph: StudioGraph, rule: some OrbitRule = EqualRing(), aspect: Double = 1.4) -> Arrangement {
        guard !graph.nodes.isEmpty else { return Arrangement() }
        let byID = Dictionary(graph.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func order(_ a: String, _ b: String) -> Bool {
            let x = byID[a]!, y = byID[b]!
            let ranks = (rank(x.kind), rank(y.kind))
            if ranks.0 != ranks.1 { return ranks.0 < ranks.1 }
            let names = (StudioDoc.slug(x.title), StudioDoc.slug(y.title))
            return names.0 == names.1 ? a < b : names.0 < names.1
        }
        /// A pasta do item, se ela está no desenho.
        var belongs: [String: String] = [:]
        for edge in graph.edges where edge.kind == .belongs {
            guard let from = byID[edge.from], let to = byID[edge.to] else { continue }
            if to.kind == .project { belongs[from.id] = to.id } else if from.kind == .project { belongs[to.id] = from.id }
        }
        func home(_ node: GraphNode) -> String? {
            guard node.kind != .project else { return nil }
            if let name = node.project, byID[StudioGraph.projectID(name)] != nil { return StudioGraph.projectID(name) }
            return belongs[node.id]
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

        // direção e raio do anel de cada filho, de cima para baixo
        var angle: [String: Double] = [:]
        var ringOf: [String: Double] = [:]
        for id in queue {
            guard let below = children[id] else { continue }
            let (angles, ring) = rule.ring(count: below.count, back: angle[id].map { $0 + Double.pi })
            ringOf[id] = ring
            for (child, value) in zip(below, angles) { angle[child] = value }
        }
        var parents: [String: String] = [:]
        for (parent, below) in children { for child in below { parents[child] = parent } }
        var labels: [String: LabelSide] = [:]
        var shape: [String: [Box]] = [:]
        for id in queue + loose {
            var lines = (children[id] ?? []).map { angle[$0]! }
            if let out = angle[id] { lines.append(out + Double.pi) }
            let chosen = side(outward: angle[id], lines: lines)
            labels[id] = chosen
            shape[id] = boxes(byID[id]!, side: chosen)
        }

        // de baixo para cima: as folhas num anel só; cada ramo sai só o bastante para não cair em cima de nada
        var branch: [String: [(id: String, at: Point)]] = [:]
        for id in queue.reversed() {
            var placedHere: [(id: String, at: Point)] = [(id, Point(0, 0))]
            var taken = shape[id]!
            var wires: [(Point, Point)] = []
            let below = children[id] ?? []
            let leaves = below.filter { branch[$0]!.count == 1 }
            if !leaves.isEmpty {
                var far = ringOf[id]!
                var tries = 0
                while tries < 400 {
                    var seen = shape[id]!
                    var rays: [Point] = []
                    var names: [Box] = []
                    let free = leaves.allSatisfy { child in
                        let at = Point(far * cos(angle[child]!), far * sin(angle[child]!))
                        let mine = shape[child]!.map { $0.moved(at) }
                        if clash(mine, seen, gap: 6) { return false }
                        // a linha de um não passa sobre o nome de outro
                        if names.contains(where: { $0.crossed(Point(0, 0), at) })
                            || rays.contains(where: { mine[1].crossed(Point(0, 0), $0) }) { return false }
                        rays.append(at)
                        names.append(mine[1])
                        seen += mine
                        return true
                    }
                    if free { break }
                    far += max(8, far * 0.04)
                    tries += 1
                }
                for child in leaves {
                    let at = Point(far * cos(angle[child]!), far * sin(angle[child]!))
                    branch[child] = nil
                    placedHere.append((child, at))
                    taken += shape[child]!.map { $0.moved(at) }
                    wires.append((Point(0, 0), at))
                }
            }
            // os ramos menores primeiro, para os maiores é que se afastarem
            let trees = below.enumerated()
                .filter { branch[$0.element] != nil }
                .sorted { a, b in
                    let x = branch[a.element]!.count, y = branch[b.element]!.count
                    return x == y ? a.offset < b.offset : x < y
                }
            for (_, child) in trees {
                let items = branch.removeValue(forKey: child)!
                let mine = items.flatMap { item in shape[item.id]!.map { $0.moved(item.at) } }
                let own = items.dropFirst().compactMap { item -> (Point, Point)? in
                    guard let up = parents[item.id], let from = items.first(where: { $0.id == up })?.at else { return nil }
                    return (from, item.at)
                }
                var spot: Point?
                var fallback: Point?
                var step = 0
                // primeiro sem caixa em cima de caixa nem linha sobre nome; um pequeno desvio de ângulo ajuda
                while spot == nil, step < 300 {
                    let far = ringOf[id]! + Double(step) * 12
                    for turn in [0, 0.12, -0.12, 0.26, -0.26, 0.42, -0.42] {
                        let a = angle[child]! + turn
                        let at = Point(far * cos(a), far * sin(a))
                        let moved = mine.map { $0.moved(at) }
                        if clash(moved, taken, gap: 8) { continue }
                        if fallback == nil { fallback = at }
                        let crossed = taken.dropFirst(2).contains { $0.crossed(Point(0, 0), at) }
                            // nem a linha que chega ao ramo passa sobre um nome do próprio ramo
                            || moved.dropFirst(2).contains { $0.crossed(Point(0, 0), at) }
                            || wires.contains { wire in moved.contains { $0.crossed(wire.0, wire.1) } }
                            || own.contains { wire in
                                let from = Point(wire.0.x + at.x, wire.0.y + at.y), to = Point(wire.1.x + at.x, wire.1.y + at.y)
                                return taken.contains { $0.crossed(from, to) }
                            }
                        if !crossed {
                            spot = at
                            break
                        }
                    }
                    step += 1
                    if step > 60, fallback != nil { break }
                }
                let at = spot ?? fallback ?? Point(0, (taken.map(\.maxY).max() ?? 0) - (mine.map(\.minY).min() ?? 0) + 8)
                placedHere += items.map { ($0.id, Point($0.at.x + at.x, $0.at.y + at.y)) }
                taken += mine.map { $0.moved(at) }
                wires.append((Point(0, 0), at))
                wires += own.map { (Point($0.0.x + at.x, $0.0.y + at.y), Point($0.1.x + at.x, $0.1.y + at.y)) }
            }
            branch[id] = placedHere
        }
        var local: [String: Point] = [:]
        let groups = roots.map { root -> [String] in
            let items = branch[root]!
            for item in items { local[item.id] = item.at }
            return items.map(\.id)
        }
        var positions = pack(groups, loose: groups.isEmpty ? loose : [], local: local, shape: shape,
                             parents: parents, aspect: aspect)
        var area: Box?
        if !groups.isEmpty, !loose.isEmpty {
            for id in loose { labels[id] = .below; shape[id] = boxes(byID[id]!, side: .below) }
            area = shelf(loose, positions: &positions, shape: shape, aspect: aspect)
        }
        clearNames(graph, positions: positions, parents: parents, labels: &labels)
        return Arrangement(positions: positions, labels: labels, parents: parents, looseArea: area)
    }

    /// Os itens sem ligação numa área própria, ao lado ou embaixo dos projetos (o que couber melhor).
    private static func shelf(_ loose: [String], positions: inout [String: Point], shape: [String: [Box]],
                              aspect: Double) -> Box {
        let all = positions.flatMap { id, at in (shape[id] ?? []).map { $0.moved(at) } }
        let minX = all.map(\.minX).min()!, maxX = all.map(\.maxX).max()!
        let minY = all.map(\.minY).min()!, maxY = all.map(\.maxY).max()!
        let beside = (maxX - minX) / max(maxY - minY, 1) < aspect
        let cell = (w: 140.0, h: 86.0), pad = 12.0, head = 22.0
        let columns = beside ? max(1, (loose.count * Int(cell.h) + Int(maxY - minY) - 1) / max(Int(maxY - minY), 1))
            : min(loose.count, max(1, Int((maxX - minX) / cell.w)))
        let rows = (loose.count + columns - 1) / columns
        let width = Double(columns) * cell.w + pad * 2, height = Double(rows) * cell.h + pad * 2 + head
        let left = beside ? maxX + 32 : (minX + maxX) / 2 - width / 2
        let top = beside ? (minY + maxY) / 2 - height / 2 : maxY + 32
        for (i, id) in loose.enumerated() {
            positions[id] = Point(left + pad + (Double(i % columns) + 0.5) * cell.w,
                                  top + pad + head + Double(i / columns) * cell.h + 23)
        }
        return Box(minX: left, minY: top, maxX: left + width, maxY: top + height)
    }

    /// Dentro de um projeto: a pasta no meio e dois anéis. Dentro, o que pede atenção e quem cita;
    /// fora, o resto, com o citado na direção de quem cita. Itens de outros projetos ficam na borda.
    public static func rings(_ graph: StudioGraph, states: [String: GraphState], aspect: Double = 1.4) -> Arrangement {
        guard let folder = graph.nodes.first(where: { $0.kind == .project }) else { return arrange(graph, aspect: aspect) }
        let byID = Dictionary(graph.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func order(_ a: GraphNode, _ b: GraphNode) -> Bool {
            if (a.more == nil) != (b.more == nil) { return a.more == nil }
            if rank(a.kind) != rank(b.kind) { return rank(a.kind) < rank(b.kind) }
            let names = (StudioDoc.slug(a.title), StudioDoc.slug(b.title))
            return names.0 == names.1 ? a.id < b.id : names.0 < names.1
        }
        let members = graph.nodes.filter { $0.id != folder.id && $0.outside == nil }.sorted(by: order)
        let strangers = graph.nodes.filter { $0.outside != nil }.sorted(by: order)
        var cites: [String: [String]] = [:], citedBy: [String: [String]] = [:]
        for edge in graph.edges where edge.kind != .belongs {
            cites[edge.from, default: []].append(edge.to)
            citedBy[edge.to, default: []].append(edge.from)
        }
        var inner = members.filter { GraphDigest.needsAttention(states[$0.id]) || cites[$0.id] != nil }
        var outer = members.filter { m in !inner.contains { $0.id == m.id } }
        if inner.isEmpty { (inner, outer) = (outer, []) }
        // ligados ficam vizinhos no anel: a linha entre eles não atravessa o nome da pasta
        var queue = inner, chained: [GraphNode] = []
        while !queue.isEmpty {
            let last = chained.last.map { Set((cites[$0.id] ?? []) + (citedBy[$0.id] ?? [])) } ?? []
            let next = queue.firstIndex { last.contains($0.id) } ?? 0
            chained.append(queue.remove(at: next))
        }
        inner = chained

        let stretch = min(max(aspect, 1), 1.6)
        var out = Arrangement()
        out.positions[folder.id] = Point(0, 0)
        out.labels[folder.id] = .below
        var taken = boxes(folder, side: .below)
        var angle: [String: Double] = [:]
        func point(_ a: Double, _ radius: Double) -> Point { Point(radius * stretch * cos(a), radius * sin(a)) }
        func label(_ a: Double) -> LabelSide { side(outward: a, lines: [a + Double.pi]) }

        /// Afasta o anel até nenhum disco nem nome encostar em outro.
        func place(_ ring: [(node: GraphNode, angle: Double)], from start: Double) -> Double {
            guard !ring.isEmpty else { return start }
            let around: Double = Double.pi * (1 + stretch)
            var radius: Double = max(start, Double(ring.count) * 70 / around)
            for attempt in 0..<200 {
                var seen = taken
                let free = ring.allSatisfy { item in
                    let mine = boxes(item.node, side: label(item.angle)).map { $0.moved(point(item.angle, radius)) }
                    if clash(mine, seen, gap: 4) { return false }
                    seen += mine
                    return true
                }
                if free || attempt == 199 { break }
                radius += max(8, radius * 0.04)
            }
            for item in ring {
                let at = point(item.angle, radius), chosen = label(item.angle)
                angle[item.node.id] = item.angle
                out.positions[item.node.id] = at
                out.labels[item.node.id] = chosen
                taken += boxes(item.node, side: chosen).map { $0.moved(at) }
            }
            return radius
        }

        func slot(_ i: Int, of count: Int, shift: Double) -> Double {
            let step: Double = 2 * Double.pi / Double(count)
            let turn: Double = (Double(i) + shift) * step
            return turn - Double.pi / 2
        }
        var first: [(node: GraphNode, angle: Double)] = []
        for (i, node) in inner.enumerated() { first.append((node: node, angle: slot(i, of: inner.count, shift: 0.5))) }
        let near = place(first, from: 100)
        // vagas iguais no anel de fora: o citado pega a mais perto de quem cita, o resto preenche
        func apart(_ a: Double, _ b: Double) -> Double { abs(atan2(sin(a - b), cos(a - b))) }
        let held = (inner + [folder]).compactMap { node -> (id: String, boxes: [Box])? in
            guard let at = out.positions[node.id], let chosen = out.labels[node.id] else { return nil }
            return (node.id, boxes(node, side: chosen).map { $0.moved(at) })
        }
        /// A linha até essa vaga não passa por cima de disco nem nome do anel de dentro.
        func clear(_ node: GraphNode, _ a: Double) -> Bool {
            let citers = (citedBy[node.id] ?? []).filter { angle[$0] != nil }
            let to = point(a, near + 90)
            return (citers.isEmpty ? [folder.id] : citers).allSatisfy { anchor in
                let from = out.positions[anchor]!
                return !held.contains { other in other.id != anchor && other.boxes.contains { $0.crossed(from, to) } }
            }
        }
        let spacing = min(0.24, Double.pi / Double(max(outer.count, 1)))
        let turns = (1...16).flatMap { [Double($0) * 0.07, Double($0) * -0.07] }
        /// O anel de fora girado em `shift` vagas, e quantas linhas ainda passam por cima de alguém.
        func arranged(_ shift: Double) -> (ring: [(node: GraphNode, angle: Double)], blocked: Int) {
            var slots: [Double] = outer.indices.map { slot($0, of: outer.count, shift: shift) }
            var ring: [(node: GraphNode, angle: Double)] = []
            var waiting: [GraphNode] = []
            for node in outer {
                guard let citer = citedBy[node.id]?.sorted().first(where: { angle[$0] != nil }), let wanted = angle[citer],
                      let best = slots.indices.min(by: { apart(slots[$0], wanted) < apart(slots[$1], wanted) })
                else { waiting.append(node); continue }
                ring.append((node, slots.remove(at: best)))
            }
            for (node, slot) in zip(waiting, slots) { ring.append((node, slot)) }
            var blocked = 0
            for i in ring.indices where !clear(ring[i].node, ring[i].angle) {
                let node = ring[i].node, wanted = ring[i].angle
                if let turn = turns.first(where: { turn in
                    clear(node, wanted + turn) && ring.indices.allSatisfy { $0 == i || apart(ring[$0].angle, wanted + turn) >= spacing }
                }) { ring[i].angle = wanted + turn } else { blocked += 1 }
            }
            return (ring, blocked)
        }
        var best = arranged(0.25)
        for shift in (1...19).map({ 0.25 + Double($0) * 0.05 }) where best.blocked > 0 {
            let next = arranged(shift)
            if next.blocked < best.blocked { best = next }
        }
        let second = best.ring
        let far = place(second, from: near + 90)

        // de fora: na direção de quem cita (ou de quem é citado), um pouco além do último anel
        var edge = (second.isEmpty ? near : far) + 90
        for node in strangers {
            let links = (citedBy[node.id] ?? []) + (cites[node.id] ?? [])
            let base = links.sorted().compactMap { angle[$0] }.first ?? Double.pi / 2
            var placed = false
            for step in 0..<40 where !placed {
                for turn in [0, 0.18, -0.18, 0.36, -0.36, 0.6, -0.6] {
                    let a = base + turn, at = point(a, edge + Double(step) * 14), chosen = label(a)
                    let mine = boxes(node, side: chosen).map { $0.moved(at) }
                    if clash(mine, taken, gap: 6), !(step == 39 && turn == -0.6) { continue }
                    out.positions[node.id] = at
                    out.labels[node.id] = chosen
                    taken += mine
                    placed = true
                    break
                }
            }
            edge = max(edge, near + 90)
        }

        // o citado pende de quem cita; os outros, da pasta
        let mine = Set(members.map(\.id))
        for node in members {
            out.parents[node.id] = citedBy[node.id]?.sorted().first { mine.contains($0) && byID[$0] != nil } ?? folder.id
        }
        // duas citando uma à outra não podem ficar soltas da pasta
        for node in members {
            var walk = node.id, seen: Set<String> = []
            while let up = out.parents[walk], up != folder.id {
                if !seen.insert(walk).inserted { out.parents[walk] = folder.id; break }
                walk = up
            }
        }
        clearNames(graph, positions: out.positions, parents: out.parents, labels: &out.labels)
        return out
    }

    /// Nome atravessado por uma linha muda de lado, se houver um lado livre.
    private static func clearNames(_ graph: StudioGraph, positions: [String: Point], parents: [String: String],
                                   labels: inout [String: LabelSide]) {
        // em mapa grande os nomes nem aparecem de longe; a conta não compensa
        guard graph.nodes.count <= 150 else { return }
        let wires = graph.edges.compactMap { edge -> (Point, Point)? in
            guard edge.kind != .belongs || parents[edge.from] == edge.to || parents[edge.to] == edge.from,
                  let a = positions[edge.from], let b = positions[edge.to] else { return nil }
            return (a, b)
        }
        func placed(_ node: GraphNode, _ side: LabelSide) -> [Box] {
            boxes(node, side: side).map { $0.moved(positions[node.id]!) }
        }
        var shapes: [String: [Box]] = [:]
        for node in graph.nodes where positions[node.id] != nil { shapes[node.id] = placed(node, labels[node.id] ?? .below) }
        // a linha dos outros em cima do nome pesa mais que a do próprio item
        func crossings(_ label: Box, _ at: Point) -> Int {
            wires.filter { label.crossed($0.0, $0.1) }.reduce(0) { $0 + ($1.0 == at || $1.1 == at ? 1 : 10) }
        }
        for node in graph.nodes.sorted(by: { $0.id < $1.id }) {
            guard let now = shapes[node.id], let at = positions[node.id] else { continue }
            var best = crossings(now[1], at)
            for side in LabelSide.allCases where best > 0 {
                let next = placed(node, side)
                let count = crossings(next[1], at)
                if count < best, !shapes.contains(where: { $0.key != node.id && clash([next[1]], $0.value, gap: 2) }) {
                    best = count
                    labels[node.id] = side
                    shapes[node.id] = next
                }
            }
        }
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

    /// O maior grupo no meio e os outros no lugar livre mais perto, esticado na forma da janela.
    /// Vale o que cada item ocupa (não o retângulo do grupo), então um grupo aproveita o canto do outro.
    private static func around(_ groups: [[String]], local: [String: Point], shape: [String: [Box]],
                               parents: [String: String], aspect: Double) -> [String: Point] {
        let wide = max(aspect, 0.3), step = 16.0
        var offsets: [(x: Double, y: Double)] = []
        for i in -90...90 {
            for j in -90...90 { offsets.append((Double(i) * step, Double(j) * step)) }
        }
        func cost(_ p: (x: Double, y: Double)) -> Double { (p.x / wide) * (p.x / wide) + p.y * p.y }
        offsets.sort { cost($0) != cost($1) ? cost($0) < cost($1) : ($0.y, $0.x) < ($1.y, $1.x) }
        let order = groups.indices.sorted {
            groups[$0].count == groups[$1].count ? $0 < $1 : groups[$0].count > groups[$1].count
        }
        var out: [String: Point] = [:]
        var taken: [Box] = []
        var wires: [(Point, Point)] = []
        for index in order {
            let ids = groups[index]
            let mine = ids.flatMap { id in shape[id]!.map { $0.moved(local[id]!) } }
            let minX = mine.map(\.minX).min()!, maxX = mine.map(\.maxX).max()!
            let minY = mine.map(\.minY).min()!, maxY = mine.map(\.maxY).max()!
            let mx = (minX + maxX) / 2, my = (minY + maxY) / 2
            let own = ids.compactMap { id -> (Point, Point)? in
                parents[id].map { (local[$0]!, local[id]!) }
            }
            // longe dos outros e sem linha de um grupo passando sobre nome de outro
            let spot = offsets.first { offset in
                let shift = Point(offset.x - mx, offset.y - my)
                let moved = mine.map { $0.moved(shift) }
                if clash(moved, taken, gap: 24) { return false }
                if wires.contains(where: { wire in moved.contains { $0.crossed(wire.0, wire.1) } }) { return false }
                return !own.contains { wire in
                    let from = Point(wire.0.x + shift.x, wire.0.y + shift.y), to = Point(wire.1.x + shift.x, wire.1.y + shift.y)
                    return taken.contains { $0.crossed(from, to) }
                }
            }
            // sem vaga na grade (não acontece com poucos itens): logo abaixo de tudo
            let at = spot ?? (0, (taken.map(\.maxY).max() ?? 0) + 24 - (minY - my))
            let shift = Point(at.x - mx, at.y - my)
            for id in ids { out[id] = Point(local[id]!.x + shift.x, local[id]!.y + shift.y) }
            taken += mine.map { $0.moved(shift) }
            wires += own.map { (Point($0.0.x + shift.x, $0.0.y + shift.y), Point($0.1.x + shift.x, $0.1.y + shift.y)) }
        }
        return out
    }

    /// Mapa grande: grupos em fileiras, na ordem em que vieram; os soltos em fileiras no fim.
    private static func pack(_ groups: [[String]], loose: [String], local: [String: Point], shape: [String: [Box]],
                             parents: [String: String], aspect: Double) -> [String: Point] {
        if groups.reduce(0, { $0 + $1.count }) + loose.count <= 80 {
            var at = local
            for id in loose { at[id] = Point(0, 0) }
            return around(groups + loose.map { [$0] }, local: at, shape: shape, parents: parents, aspect: aspect)
        }
        var at = local
        for id in loose { at[id] = Point(0, 0) }
        let frames = (groups + loose.map { [$0] }).map { ids -> (ids: [String], box: Box) in
            let all = ids.flatMap { id in shape[id]!.map { $0.moved(at[id]!) } }
            return (ids, Box(minX: all.map(\.minX).min()! - 12, minY: all.map(\.minY).min()! - 12,
                             maxX: all.map(\.maxX).max()! + 12, maxY: all.map(\.maxY).max()! + 12))
        }
        let area = frames.reduce(0) { $0 + ($1.box.maxX - $1.box.minX) * ($1.box.maxY - $1.box.minY) }
        let width = max(frames.map { $0.box.maxX - $0.box.minX }.max() ?? 0, (area * max(aspect, 0.3)).squareRoot() * 1.1)
        var rows: [[(ids: [String], box: Box)]] = [[]]
        var used = 0.0
        for frame in frames {
            let size = frame.box.maxX - frame.box.minX
            if used + size > width, !rows[rows.count - 1].isEmpty {
                rows.append([])
                used = 0
            }
            rows[rows.count - 1].append(frame)
            used += size
        }
        var out: [String: Point] = [:]
        var top = 0.0
        for row in rows where !row.isEmpty {
            let tall = row.map { $0.box.maxY - $0.box.minY }.max()!
            var left = -row.reduce(0) { $0 + $1.box.maxX - $1.box.minX } / 2
            for frame in row {
                let dx = left - frame.box.minX, dy = top + (tall - (frame.box.maxY - frame.box.minY)) / 2 - frame.box.minY
                for id in frame.ids { out[id] = Point(at[id]!.x + dx, at[id]!.y + dy) }
                left += frame.box.maxX - frame.box.minX
            }
            top += tall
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
        // o que já ocupa cada quadrado do mapa, para não comparar cada nome com todos os itens
        var taken: [Int: [(x: Double, y: Double, w: Double, h: Double, owner: String, cost: Double)]] = [:]
        func cells(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> [Int] {
            var keys: [Int] = []
            for i in Int((x / 160).rounded(.down))...Int(((x + w) / 160).rounded(.down)) {
                for j in Int((y / 80).rounded(.down))...Int(((y + h) / 80).rounded(.down)) { keys.append(i &* 100_003 &+ j) }
            }
            return keys
        }
        func occupy(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ owner: String, _ cost: Double) {
            for key in cells(x, y, w, h) { taken[key, default: []].append((x, y, w, h, owner, cost)) }
        }
        for node in graph.nodes {
            if let p = positions[node.id] { occupy(p.x * 0.8 - 17, p.y * 0.8 - 17, 34, 34, node.id, 10) }
        }
        for node in graph.nodes.sorted(by: { $0.id < $1.id }) {
            guard let at = positions[node.id] else { continue }
            // um pouco mais apertado que o tamanho real, que é como o mapa costuma abrir
            let x = at.x * 0.8, y = at.y * 0.8
            let lines = directions[node.id] ?? []
            let r = node.kind == .project ? 20.0 : 15.0
            let wide = min(128, Double(node.title.count) * 6.5 + 4), tall = node.title.count > 20 ? 30.0 : 16.0
            func area(_ side: LabelSide) -> (x: Double, y: Double, w: Double, h: Double) {
                switch side {
                case .below: return (x - wide / 2, y + r + 4, wide, tall)
                case .above: return (x - wide / 2, y - r - 4 - tall, wide, tall)
                case .left: return (x - r - 6 - wide, y - tall / 2, wide, tall)
                case .right: return (x + r + 6, y - tall / 2, wide, tall)
                }
            }
            var best: (side: LabelSide, cost: Double) = (.below, .infinity)
            for (order, item) in sides.enumerated() {
                let box = area(item.0)
                let clear = lines.map { abs(atan2(sin($0 - item.1), cos($0 - item.1))) }.min() ?? Double.pi
                var cost = Double(order) * 0.1 + (clear >= 0.9 ? 0 : 2 + (0.9 - clear))
                // disco coberto pesa mais que nome encostado em nome
                var seen: Set<String> = []
                for key in cells(box.x, box.y, box.w, box.h) {
                    for other in taken[key] ?? [] where other.owner != node.id
                        && box.x < other.x + other.w && box.x + box.w > other.x
                        && box.y < other.y + other.h && box.y + box.h > other.y
                        && seen.insert("\(other.cost) \(other.owner)").inserted {
                        cost += other.cost
                    }
                }
                if cost < best.cost { best = (item.0, cost) }
            }
            out[node.id] = best.side
            let label = area(best.side)
            occupy(label.x, label.y, label.w, label.h, node.id, 5)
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
    /// As linhas que aparecem: a pasta só se liga a quem fica em volta dela; o citado pende de quem cita.
    public var lines: [GraphEdge]
    /// O que o desenho ocupa, contando os nomes.
    public var bounds: GraphOrbit.Box
    /// Ligações entre projetos diferentes: tracejadas.
    public var crossing: Set<GraphEdge>
    public var looseArea: GraphOrbit.Box?

    /// `collapsing`: a tela cheia do Mapa, que resume projeto grande. `project`: o filtro dela.
    public init(graph full: StudioGraph, docs: [StudioDoc], tasks: [TaskItem], proposals: Set<String>,
                layered: Bool = false, aspect: Double = 1.4, collapsing: Bool = false, project: String? = nil,
                pinned: Set<String> = [], expanded: Bool = false) {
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
        var graph = full
        if collapsing, !layered {
            if let project {
                graph = GraphDigest.project(full, name: project, states: states, pinned: pinned, expanded: expanded)
            } else {
                graph = GraphDigest.vault(full, states: states, pinned: pinned)
            }
        }
        self.graph = graph
        var owners: [String: String] = [:]
        for node in graph.nodes where node.kind != .project { if let p = node.project { owners[node.id] = p } }
        crossing = Set(graph.edges.filter { GraphDigest.crosses($0, projects: owners) })
        looseArea = nil
        if layered {
            positions = GraphLayout.layers(graph.nodes)
            labels = GraphOrbit.labelSides(graph, positions: positions)
            lines = graph.edges
        } else {
            let arranged = collapsing && project != nil ? GraphOrbit.rings(graph, states: states, aspect: aspect)
                : GraphOrbit.arrange(graph, aspect: aspect)
            looseArea = arranged.looseArea
            positions = arranged.positions
            labels = arranged.labels
            lines = graph.edges.filter { edge in
                guard edge.kind == .belongs else { return true }
                return arranged.parents[edge.from] == edge.to || arranged.parents[edge.to] == edge.from
            }
        }
        var box = GraphOrbit.bounds(graph, positions: positions, labels: labels)
        if let area = looseArea {
            box = GraphOrbit.Box(minX: min(box.minX, area.minX), minY: min(box.minY, area.minY),
                                 maxX: max(box.maxX, area.maxX), maxY: max(box.maxY, area.maxY))
        }
        bounds = box
    }
}
