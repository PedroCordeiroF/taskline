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
    /// Quantos itens este disco "+N" guarda (`nil` num item comum).
    public var more: Int? = nil
    /// Projeto de um item de fora, no mapa filtrado em outro projeto.
    public var outside: String? = nil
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

    /// O recorte que a tela mostra: uma lista fechada de itens, a vizinhança de um item,
    /// ou um projeto (com o que se liga a ele), sem os tipos escondidos.
    public func filtered(only: Set<String>? = nil, focus: String? = nil, project: String? = nil,
                         hidden: Set<GraphNode.Kind> = []) -> StudioGraph {
        var keep: Set<String>
        if let only {
            keep = only
        } else if let focus {
            keep = neighbors(focus).union([focus])
        } else {
            keep = Set(nodes.map(\.id))
            if let project {
                let wanted = StudioDoc.slug(project)
                let own = Set(nodes.filter { $0.project.map(StudioDoc.slug) == wanted }.map(\.id))
                keep = own
                for edge in edges {
                    if own.contains(edge.from) { keep.insert(edge.to) }
                    if own.contains(edge.to) { keep.insert(edge.from) }
                }
            }
            if !hidden.isEmpty { keep = Set(nodes.filter { keep.contains($0.id) && !hidden.contains($0.kind) }.map(\.id)) }
        }
        var out = self
        out.nodes.removeAll { !keep.contains($0.id) }
        out.edges.removeAll { !keep.contains($0.from) || !keep.contains($0.to) }
        return out
    }

    /// O que o item cita e quem cita o item (a pasta do projeto não conta).
    public func connections(of id: String) -> (cites: [GraphNode], citedBy: [GraphNode]) {
        let cites = Set(edges.filter { $0.from == id && $0.kind != .belongs }.map(\.to))
        let citedBy = Set(edges.filter { $0.to == id && $0.kind != .belongs }.map(\.from))
        return (nodes.filter { cites.contains($0.id) }, nodes.filter { citedBy.contains($0.id) })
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
        // cada nota é lida uma vez, não uma vez por projeto
        let byProject = Dictionary(grouping: docs.filter { $0.project != nil }) { StudioDoc.slug($0.project ?? "") }
        return projects.filter { $0.archivedAt == nil }.map { project in
            let mine = tasks.filter { $0.projectID == project.id && $0.deletedAt == nil && $0.archivedAt == nil }
            let own = byProject[StudioDoc.slug(project.name)] ?? []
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

/// Pontos do mapa e o modo em andares ("Camadas").
public enum GraphLayout {
    public struct Point: Equatable, Sendable {
        public var x, y: Double
        public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    }

    /// Andares: projetos, conhecimento e skills, notas, tarefas.
    public static func layers(_ nodes: [GraphNode]) -> [String: Point] {
        let order: [[GraphNode.Kind]] = [[.project], [.knowledge, .skill], [.doc], [.task]]
        var out: [String: Point] = [:]
        var y = 0.0
        for kinds in order {
            let row = nodes.filter { kinds.contains($0.kind) }
            let columns = min(max(Int(Double(row.count).squareRoot() * 2), 3), 8)
            for (i, node) in row.enumerated() {
                out[node.id] = Point((Double(i % columns) - Double(min(row.count, columns) - 1) / 2) * 140, y + Double(i / columns) * 84)
            }
            if !row.isEmpty { y += Double((row.count + columns - 1) / columns) * 84 + 40 }
        }
        let middle = ((out.values.map(\.y).max() ?? 0) + (out.values.map(\.y).min() ?? 0)) / 2
        return out.mapValues { Point($0.x, $0.y - middle) }
    }
}
