import Foundation

/// A elasticidade do mapa ao arrastar um item: molas nas ligações, empurrão entre
/// discos próximos e amortecimento. Só roda durante o arraste e até parar.
public struct GraphSpring: Sendable {
    public typealias Point = GraphLayout.Point

    public private(set) var positions: [String: Point]
    /// O item preso no dedo ou no mouse (`nil` depois de solto).
    public private(set) var held: String?
    public private(set) var settled = false

    /// Só quem está a até duas ligações do arrastado se mexe: o resto do mapa fica onde está.
    public let moving: [String]
    private let home: [String: Point]
    private var velocity: [String: Point] = [:]
    private let springs: [(a: String, b: String, rest: Double)]
    private var steps = 0

    static let stiffness = 0.06, anchor = 0.012, damping = 0.78
    /// Distância em que dois discos começam a se empurrar.
    static let space = 52.0
    /// Quantos itens se mexem de uma vez, no máximo.
    static let limit = 120

    public init(positions: [String: Point], edges: [GraphEdge], held: String) {
        self.positions = positions
        self.held = held
        var near: [String: [String]] = [:]
        for edge in edges where positions[edge.from] != nil && positions[edge.to] != nil {
            near[edge.from, default: []].append(edge.to)
            near[edge.to, default: []].append(edge.from)
        }
        var seen: Set<String> = [held]
        var order = [held], frontier = [held]
        for _ in 0..<2 {
            var next: [String] = []
            for id in frontier {
                for other in near[id] ?? [] where seen.insert(other).inserted { next.append(other) }
            }
            order += next
            frontier = next
        }
        let moving = Array(order.prefix(Self.limit))
        self.moving = moving
        let active = Set(moving)
        home = positions.filter { active.contains($0.key) }
        // o comprimento de descanso é o que está na tela: pegar um item não mexe em nada
        springs = edges.compactMap { edge in
            guard active.contains(edge.from) || active.contains(edge.to),
                  let a = positions[edge.from], let b = positions[edge.to] else { return nil }
            return (edge.from, edge.to, Self.length(a, b))
        }
    }

    private static func length(_ a: Point, _ b: Point) -> Double {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }

    public mutating func drag(to point: Point) {
        guard let held else { return }
        positions[held] = point
        settled = false
        steps = 0
    }

    public mutating func release() {
        held = nil
        steps = 0
    }

    /// Um quadro da simulação.
    public mutating func step() {
        var force: [String: Point] = [:]
        let active = Set(moving)
        func push(_ id: String, _ x: Double, _ y: Double) {
            guard active.contains(id), id != held else { return }
            let old = force[id] ?? Point(0, 0)
            force[id] = Point(old.x + x, old.y + y)
        }
        for spring in springs {
            let a = positions[spring.a]!, b = positions[spring.b]!
            let now = max(Self.length(a, b), 0.01)
            let pull = (now - spring.rest) * Self.stiffness / now
            push(spring.a, (b.x - a.x) * pull, (b.y - a.y) * pull)
            push(spring.b, (a.x - b.x) * pull, (a.y - b.y) * pull)
        }
        for id in moving where id != held {
            let at = positions[id]!, origin = home[id]!
            push(id, (origin.x - at.x) * Self.anchor, (origin.y - at.y) * Self.anchor)
            for (other, there) in positions where other != id {
                let dx = at.x - there.x, dy = at.y - there.y
                guard abs(dx) < Self.space, abs(dy) < Self.space else { continue }
                let distance = (dx * dx + dy * dy).squareRoot()
                guard distance < Self.space, distance > 0.01 else { continue }
                let away = (Self.space - distance) * 0.04 / distance
                push(id, dx * away, dy * away)
            }
        }
        var fastest = 0.0
        for id in moving where id != held {
            let f = force[id] ?? Point(0, 0), v = velocity[id] ?? Point(0, 0)
            let next = Point((v.x + f.x) * Self.damping, (v.y + f.y) * Self.damping)
            velocity[id] = next
            positions[id]!.x += next.x
            positions[id]!.y += next.y
            fastest = max(fastest, abs(next.x), abs(next.y))
        }
        steps += 1
        // parado, ou tempo demais tremendo: encerra, para não gastar processador em repouso
        settled = fastest < 0.08 || steps > 240
    }
}
