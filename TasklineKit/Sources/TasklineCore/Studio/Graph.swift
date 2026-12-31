import Foundation

public enum GraphMode: String, CaseIterable, Identifiable, Sendable {
    case xray, impact, pulse
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .xray: return "Raio-X"
        case .impact: return "Impacto"
        case .pulse: return "Pulso"
        }
    }
    public var help: String {
        switch self {
        case .xray: return "Veja o que o agente vai receber antes de enviar."
        case .impact: return "O que ficou preso numa versão antiga de um conhecimento."
        case .pulse: return "Onde o projeto está vivo, parado ou esperando você."
        }
    }
}

public struct GraphNode: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case doc, knowledge, skill, task, project }
    public var id: String
    public var title: String
    public var kind: Kind
    public var project: String?
    public var isPrivate: Bool = false
}

public struct GraphEdge: Hashable, Sendable {
    public enum Kind: Sendable { case link, uses, belongs }
    /// `from` depende de (ou aponta para) `to`.
    public var from: String
    public var to: String
    public var kind: Kind
}

public struct StudioGraph: Sendable {
    public var nodes: [GraphNode] = []
    public var edges: [GraphEdge] = []

    public static func projectID(_ name: String) -> String { "project:" + StudioDoc.slug(name) }
    public static func taskID(_ task: UUID) -> String { "task:" + task.uuidString.lowercased() }

    /// `refs`: o que cada arquivo de tarefa cita com `[[…]]`.
    public init(docs: [StudioDoc], projects: [Project] = [], tasks: [TaskItem] = [], refs: [UUID: [String]] = [:]) {
        let docs = docs.filter { $0.folder != .templates }
        let links = LinkIndex(docs)
        let byTitle = links.names
        // o que já é aresta: procurar na lista a cada ligação crescia ao quadrado
        var seen: Set<[String]> = []
        func add(_ from: String, _ to: String, _ kind: GraphEdge.Kind) {
            guard from != to, seen.insert([from, to]).inserted else { return }
            edges.append(GraphEdge(from: from, to: to, kind: kind))
        }
        var projectNames = Dictionary(projects.map { (StudioDoc.slug($0.name), $0.name) }, uniquingKeysWith: { a, _ in a })
        for doc in docs { if let p = doc.project { projectNames[StudioDoc.slug(p)] = projectNames[StudioDoc.slug(p)] ?? p } }
        for name in projectNames.values.sorted() {
            nodes.append(GraphNode(id: Self.projectID(name), title: name, kind: .project, project: name))
        }
        let live = tasks.filter { $0.deletedAt == nil && $0.archivedAt == nil }
        // `[[título]]` que não é de nota pode ser de uma tarefa (a aberta ganha)
        var taskByTitle: [String: TaskItem] = [:]
        for task in live where taskByTitle[StudioDoc.slug(task.title)]?.isOpen != true {
            taskByTitle[StudioDoc.slug(task.title)] = task
        }
        var cited: [(doc: String, task: UUID)] = []
        for doc in docs {
            let kind: GraphNode.Kind = doc.kind == .skill ? .skill : doc.kind == .knowledge ? .knowledge : .doc
            nodes.append(GraphNode(id: doc.id, title: doc.title, kind: kind, project: doc.project, isPrivate: doc.isPrivate))
            if let p = doc.project { add(doc.id, Self.projectID(p), .belongs) }
            for p in doc.scope where p != "global" && doc.project == nil {
                if projectNames[StudioDoc.slug(p)] != nil { add(doc.id, Self.projectID(p), .belongs) }
            }
            for use in doc.uses {
                if let target = byTitle[StudioDoc.slug(use.title)] { add(doc.id, target, .uses) }
            }
            for link in Markdown.links(doc.body) {
                if let target = Wikilink.resolve(link, in: byTitle) {
                    add(doc.id, target, .link)
                } else if let task = Wikilink.key(link).flatMap({ taskByTitle[$0] }) {
                    cited.append((doc.id, task.id))
                }
            }
        }
        let linked = Set(docs.flatMap { Markdown.taskLinks($0.body).map(\.slug) })
        let notes = Dictionary(live.map { task in
            (task.id, (Wikilink.targets(task.description) + (refs[task.id] ?? [])).compactMap { Wikilink.resolve($0, in: byTitle) })
        }, uniquingKeysWith: { a, _ in a })
        let mentioned = Set(cited.map(\.task))
        // feita continua no mapa quando há nota ligada a ela
        let shown = live.filter {
            $0.isOpen || $0.externalRef.map(linked.contains) == true || mentioned.contains($0.id) || notes[$0.id]?.isEmpty == false
        }
        for task in shown {
            let project = projects.first { $0.id == task.projectID }?.name
            let id = Self.taskID(task.id)
            nodes.append(GraphNode(id: id, title: task.title, kind: .task, project: project))
            if let project { add(id, Self.projectID(project), .belongs) }
            if let ref = task.externalRef {
                for doc in links.promoted[ref] ?? [] { add(doc, id, .link) }
            }
            for citing in cited where citing.task == task.id { add(citing.doc, id, .link) }
            for note in notes[task.id] ?? [] where !seen.contains([note, id]) {
                add(id, note, .link)
            }
        }
    }

    public func node(_ id: String) -> GraphNode? { nodes.first { $0.id == id } }

    public func neighbors(_ id: String) -> Set<String> {
        Set(edges.compactMap { $0.from == id ? $0.to : $0.to == id ? $0.from : nil })
    }

    /// Quem depende deste, direta e indiretamente (distância 1, 2...).
    public func dependents(of id: String) -> [String: Int] {
        var out: [String: Int] = [:]
        var frontier = [id], distance = 0
        while !frontier.isEmpty {
            distance += 1
            var next: [String] = []
            for edge in edges where edge.kind != .belongs && frontier.contains(edge.to) && edge.from != id && out[edge.from] == nil {
                out[edge.from] = distance
                next.append(edge.from)
            }
            frontier = next
        }
        return out
    }

    /// Documentos que declararam usar uma revisão mais antiga do que a atual.
    public static func stale(_ docs: [StudioDoc]) -> [(doc: StudioDoc, source: StudioDoc, used: Int)] {
        let byTitle = Dictionary(docs.map { (StudioDoc.slug($0.title), $0) }, uniquingKeysWith: { a, _ in a })
        return docs.flatMap { doc in
            doc.uses.compactMap { use in
                guard let source = byTitle[StudioDoc.slug(use.title)], source.rev > use.rev else { return nil }
                return (doc, source, use.rev)
            }
        }
    }
}

public struct ProjectPulse: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    public var open: Int
    public var blocked: Int
    public var waiting: Int
    public var done: Int
    public var documents: Int
    public var mood: String {
        if waiting > 0 { return "Esperando você" }
        if blocked > 0 { return "Travado" }
        if open > 0 { return "Em andamento" }
        return done > 0 ? "Concluído" : "Sem tarefas"
    }
    /// Sem tarefas, sem notas e nada esperando: fica recolhido no fim do Início.
    public var isIdle: Bool { open + done + documents + waiting == 0 }
}

extension TaskItem {
    /// Bloqueio é uma linha "Bloqueio: motivo" na descrição (sem coluna nova no banco).
    public var blocker: String? {
        for line in description.components(separatedBy: "\n") where line.hasPrefix("Bloqueio:") {
            return line.dropFirst("Bloqueio:".count).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
}

extension ProjectPulse {
    public static func all(projects: [Project], tasks: [TaskItem], docs: [StudioDoc], proposals: [Proposal]) -> [ProjectPulse] {
        projects.filter { $0.archivedAt == nil }.map { project in
            let mine = tasks.filter { $0.projectID == project.id && $0.deletedAt == nil && $0.archivedAt == nil }
            let own = docs.filter { $0.project.map(StudioDoc.slug) == StudioDoc.slug(project.name) }
            return ProjectPulse(
                name: project.name,
                open: mine.filter(\.isOpen).count,
                blocked: mine.filter { $0.isOpen && $0.blocker != nil }.count,
                waiting: mine.filter { $0.isOpen && $0.agentState == .awaitingOK }.count
                    + proposals.filter { p in own.contains { $0.id == p.target } }.count,
                done: mine.filter { $0.status == .done }.count,
                // o mesmo que a página do projeto conta: os arquivos da pasta dele
                documents: own.filter { $0.id.hasPrefix("projects/") && !$0.id.hasSuffix("_project.md") }.count)
        }
    }
}

/// O que vai (e o que fica de fora) quando algo é enviado a um agente.
public struct ContextPack: Equatable, Sendable {
    public struct Item: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var reason: String
    }
    public var included: [Item] = []
    public var excluded: [Item] = []

    public init(subject: String, project: String?, linked: [String], docs: [StudioDoc]) {
        let linkedSlugs = Set(linked.map(StudioDoc.slug))
        for doc in docs where doc.folder != .templates && doc.id != subject {
            let isLinked = linkedSlugs.contains(StudioDoc.slug(doc.title)) || linkedSlugs.contains(StudioDoc.slug(doc.stem))
            let shared = doc.kind == .knowledge || doc.kind == .skill
            if doc.isPrivate {
                if isLinked { excluded.append(Item(id: doc.id, title: doc.title, reason: "Privado: nunca vai")) }
            } else if isLinked {
                included.append(Item(id: doc.id, title: doc.title, reason: "Citado aqui"))
            } else if shared, doc.applies(to: project) {
                let reason = doc.scope.contains("global") ? "Vale para tudo" : "Escopo do projeto"
                included.append(Item(id: doc.id, title: doc.title, reason: reason))
            } else if shared {
                excluded.append(Item(id: doc.id, title: doc.title, reason: "Escopo de outro projeto"))
            }
        }
        let privateCount = docs.filter { $0.folder == .mine && $0.id != subject }.count
        if privateCount > 0 {
            excluded.append(Item(id: "human/", title: "Minha área (\(privateCount) arquivos)", reason: "Nunca vai para agentes"))
        }
    }
}

/// Molas: empurra todos, puxa os ligados e traz para o centro. Nós fixados não se mexem.
public enum GraphLayout {
    public struct Point: Equatable, Sendable {
        public var x, y: Double
        public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    }

    /// Posição inicial em espiral, sempre igual para os mesmos nós.
    public static func seed(_ ids: [String], spacing: Double = 46) -> [String: Point] {
        var out: [String: Point] = [:]
        for (i, id) in ids.enumerated() {
            let angle = Double(i) * 2.399963, radius = spacing * (Double(i) + 0.6).squareRoot()
            out[id] = Point(radius * cos(angle), radius * sin(angle))
        }
        return out
    }

    /// Centraliza e estica para ocupar a área (meia largura e meia altura), sem deformar demais.
    public static func fit(_ positions: [String: Point], half: Point) -> [String: Point] {
        let xs = positions.values.map(\.x), ys = positions.values.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return positions }
        let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
        var sx = half.x / max((maxX - minX) / 2, 1), sy = half.y / max((maxY - minY) / 2, 1)
        let base = min(sx, sy, 2)
        sx = min(sx, base * 1.8)
        sy = min(sy, base * 1.8)
        return positions.mapValues { Point(($0.x - cx) * sx, ($0.y - cy) * sy) }
    }

    /// Afasta aos pares o que está um em cima do outro, sem sair da área.
    public static func separate(_ positions: [String: Point], cell: Point, half: Point) -> [String: Point] {
        var out = positions
        let ids = positions.keys.sorted()
        for _ in 0..<80 {
            var moved = false
            for (i, a) in ids.enumerated() {
                for b in ids.dropFirst(i + 1) {
                    var p = out[a]!, q = out[b]!
                    let ox = cell.x - abs(p.x - q.x), oy = cell.y - abs(p.y - q.y)
                    guard ox > 0.5, oy > 0.5 else { continue }
                    moved = true
                    // empurra pelo eixo em que falta menos
                    if ox / cell.x < oy / cell.y {
                        let push = (p.x < q.x ? -ox : ox) / 2
                        p.x += push; q.x -= push
                    } else {
                        let push = (p.y < q.y ? -oy : oy) / 2
                        p.y += push; q.y -= push
                    }
                    p.x = min(max(p.x, -half.x), half.x); p.y = min(max(p.y, -half.y), half.y)
                    q.x = min(max(q.x, -half.x), half.x); q.y = min(max(q.y, -half.y), half.y)
                    out[a] = p; out[b] = q
                }
            }
            if !moved { break }
        }
        return out
    }

    /// Espaço de cada item: ícone mais rótulo.
    public static let cell = Point(120, 56)

    /// Arruma o resultado das molas sem um item cobrir outro: cada um vai para a vaga livre mais próxima.
    /// `half` é meia largura e meia altura da área; se não couber, cresce para baixo.
    public static func declutter(_ positions: [String: Point], pinned: Set<String>, half: Point) -> [String: Point] {
        let columns = max(2, Int(half.x * 2 / cell.x))
        var rows = max(1, Int(half.y * 2 / cell.y))
        // metade a mais de vagas, para o desenho respirar
        while columns * rows < positions.count * 3 / 2 { rows += 1 }
        var free: [Point] = []
        for row in 0..<rows {
            // linhas alternadas deslocadas, para não parecer uma planilha
            let shift = row % 2 == 0 ? -0.2 : 0.2
            for column in 0..<columns {
                free.append(Point((Double(column) - Double(columns - 1) / 2 + shift) * cell.x,
                                  (Double(row) - Double(rows - 1) / 2) * cell.y))
            }
        }
        var out = positions.filter { pinned.contains($0.key) }
        for p in out.values { free.removeAll { abs($0.x - p.x) < cell.x && abs($0.y - p.y) < cell.y } }
        func distance(_ a: Point, _ b: Point) -> Double { (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) }
        let loose = positions.keys.filter { !pinned.contains($0) }.sorted {
            let a = distance(positions[$0]!, Point(0, 0)), b = distance(positions[$1]!, Point(0, 0))
            return a == b ? $0 < $1 : a < b
        }
        for id in loose {
            let target = positions[id]!
            guard let best = free.indices.min(by: { distance(free[$0], target) < distance(free[$1], target) }) else {
                out[id] = target
                continue
            }
            out[id] = free.remove(at: best)
        }
        return out
    }

    /// Um passo. Devolve o maior deslocamento (perto de zero = parou).
    @discardableResult
    public static func step(_ positions: inout [String: Point], edges: [GraphEdge], pinned: Set<String>, heat: Double = 1) -> Double {
        let ids = positions.keys.sorted()
        var force = Dictionary(uniqueKeysWithValues: ids.map { ($0, Point(0, 0)) })
        for (i, a) in ids.enumerated() {
            for b in ids[(i + 1)...] {
                let p = positions[a]!, q = positions[b]!
                var dx = p.x - q.x, dy = p.y - q.y
                if dx == 0, dy == 0 { dx = 1; dy = 1 }
                let d2 = max(dx * dx + dy * dy, 100), push = 5200 / d2
                let d = d2.squareRoot()
                force[a]!.x += dx / d * push; force[a]!.y += dy / d * push
                force[b]!.x -= dx / d * push; force[b]!.y -= dy / d * push
            }
        }
        for edge in edges {
            guard let p = positions[edge.from], let q = positions[edge.to] else { continue }
            let dx = q.x - p.x, dy = q.y - p.y
            let d = max((dx * dx + dy * dy).squareRoot(), 1), pull = (d - 90) * 0.02
            force[edge.from]!.x += dx / d * pull; force[edge.from]!.y += dy / d * pull
            force[edge.to]!.x -= dx / d * pull; force[edge.to]!.y -= dy / d * pull
        }
        var moved = 0.0
        for id in ids where !pinned.contains(id) {
            var p = positions[id]!, f = force[id]!
            f.x -= p.x * 0.006; f.y -= p.y * 0.006
            let length = (f.x * f.x + f.y * f.y).squareRoot()
            let limit = min(length, 9 * heat)
            if length > 0.0001 {
                p.x += f.x / length * limit
                p.y += f.y / length * limit
                moved = max(moved, limit)
            }
            positions[id] = p
        }
        return moved
    }
}
