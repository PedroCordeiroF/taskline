import Foundation

/// O que cabe no mapa: projeto grande vira "+N" e item de outro projeto é marcado como de fora.
public enum GraphDigest {
    /// Itens por projeto no cofre inteiro.
    public static let perProject = 8
    /// Acima disto, dentro do projeto, as concluídas viram "+N concluídas".
    public static let insideProject = 36

    /// Estados que nunca ficam escondidos.
    public static func needsAttention(_ state: GraphState?) -> Bool {
        switch state {
        case .waiting, .blocked, .stale, .proposal: return true
        case .done, nil: return false
        }
    }

    static func moreID(_ project: String) -> String { "more:" + StudioDoc.slug(project) }
    static func doneID(_ project: String) -> String { "done:" + StudioDoc.slug(project) }

    /// As duas pontas são de projetos diferentes.
    public static func crosses(_ edge: GraphEdge, projects: [String: String]) -> Bool {
        guard edge.kind != .belongs, let a = projects[edge.from], let b = projects[edge.to] else { return false }
        return StudioDoc.slug(a) != StudioDoc.slug(b)
    }

    /// Cofre inteiro: até `limit` itens por projeto e um disco "+N" com o resto.
    public static func vault(_ graph: StudioGraph, states: [String: GraphState], pinned: Set<String> = [],
                             limit: Int = perProject) -> StudioGraph {
        var projects: [String: String] = [:]
        for node in graph.nodes { if let p = node.project { projects[node.id] = p } }
        var linked: Set<String> = [], across: Set<String> = []
        for edge in graph.edges where edge.kind != .belongs {
            linked.insert(edge.from)
            linked.insert(edge.to)
            if crosses(edge, projects: projects) {
                across.insert(edge.from)
                across.insert(edge.to)
            }
        }
        var members: [String: [GraphNode]] = [:]
        for node in graph.nodes where node.kind != .project {
            if let p = node.project { members[StudioGraph.projectID(p), default: []].append(node) }
        }
        var hidden: Set<String> = []
        var extra: [(node: GraphNode, folder: String)] = []
        for folder in graph.nodes where folder.kind == .project {
            guard let all = members[folder.id] else { continue }
            let must = all.filter { needsAttention(states[$0.id]) || pinned.contains($0.id) }
            let kept = Set(must.map(\.id))
            // concluídas entram primeiro no "+N"; depois, quem não tem ligação
            func weight(_ n: GraphNode) -> Int {
                (states[n.id] == .done ? 4 : 0) + (across.contains(n.id) ? 0 : linked.contains(n.id) ? 1 : 2)
            }
            let rest = all.filter { !kept.contains($0.id) }.sorted {
                weight($0) != weight($1) ? weight($0) < weight($1) : ($0.title, $0.id) < ($1.title, $1.id)
            }
            let out = rest.dropFirst(max(0, limit - must.count))
            // um "+1" ocupa o mesmo que o próprio item
            guard out.count > 1 else { continue }
            hidden.formUnion(out.map(\.id))
            var node = GraphNode(id: moreID(folder.title), title: "", kind: .doc, project: folder.project)
            node.more = out.count
            extra.append((node, folder.id))
        }
        return without(graph, hidden, adding: extra)
    }

    /// Dentro de um projeto: marca quem é de fora e, se for muita coisa, recolhe as concluídas.
    public static func project(_ graph: StudioGraph, name: String, states: [String: GraphState], pinned: Set<String> = [],
                               expanded: Bool = false, limit: Int = insideProject) -> StudioGraph {
        let wanted = StudioDoc.slug(name)
        var out = graph
        // pasta de outro projeto não entra: o item de fora já diz de onde é
        out.nodes.removeAll { $0.kind == .project && StudioDoc.slug($0.title) != wanted }
        var foreign: Set<String> = []
        for i in out.nodes.indices where out.nodes[i].kind != .project {
            if let p = out.nodes[i].project, StudioDoc.slug(p) != wanted {
                out.nodes[i].outside = p
                foreign.insert(out.nodes[i].id)
            }
        }
        let present = Set(out.nodes.map(\.id))
        out.edges.removeAll {
            !present.contains($0.from) || !present.contains($0.to) || (foreign.contains($0.from) && foreign.contains($0.to))
        }
        let own = out.nodes.filter { $0.kind != .project && $0.outside == nil }
        guard !expanded, own.count > limit else { return out }
        let done = Set(own.filter { states[$0.id] == .done && !pinned.contains($0.id) }.map(\.id))
        guard done.count > 1, let folder = out.nodes.first(where: { $0.kind == .project }) else { return out }
        var node = GraphNode(id: doneID(name), title: "concluídas", kind: .doc, project: folder.project)
        node.more = done.count
        // quem só aparecia por causa de uma concluída recolhida sai junto
        let stays = Set(own.map(\.id)).subtracting(done)
        let orphans = foreign.filter { id in
            !out.edges.contains { ($0.from == id && stays.contains($0.to)) || ($0.to == id && stays.contains($0.from)) }
        }
        return without(out, done.union(orphans), adding: [(node, folder.id)])
    }

    private static func without(_ graph: StudioGraph, _ hidden: Set<String>,
                                adding: [(node: GraphNode, folder: String)]) -> StudioGraph {
        var out = graph
        out.nodes.removeAll { hidden.contains($0.id) }
        out.edges.removeAll { hidden.contains($0.from) || hidden.contains($0.to) }
        for item in adding {
            out.nodes.append(item.node)
            out.edges.append(GraphEdge(from: item.node.id, to: item.folder, kind: .belongs))
        }
        return out
    }
}
