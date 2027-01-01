import XCTest
@testable import TasklineCore

final class GraphOrbitTests: XCTestCase {
    private func doc(_ path: String, _ title: String, project: String? = "Kuroe", body: String = "") -> StudioDoc {
        StudioDoc(path: path, source: "---\ntitle: \(title)\n" + (project.map { "project: \($0)\n" } ?? "") + "---\n\n" + body)
    }

    private func distance(_ a: GraphLayout.Point, _ b: GraphLayout.Point) -> Double {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }

    private var sample: [StudioDoc] {
        [doc("projects/kuroe/a.md", "Alfa", body: "[[Delta]] [[Eco]]"),
         doc("projects/kuroe/b.md", "Bravo"),
         doc("projects/kuroe/c.md", "Charlie"),
         doc("projects/kuroe/d.md", "Delta"),
         doc("projects/kuroe/e.md", "Eco"),
         doc("projects/casa/f.md", "Foxtrot", project: "Casa"),
         doc("base/solta.md", "Solta", project: nil)]
    }

    func testFolderInTheMiddleAndCitedAroundWhoCites() {
        let graph = StudioGraph(docs: sample)
        let at = GraphOrbit.layout(graph)
        XCTAssertEqual(at.count, graph.nodes.count)
        let folder = at[StudioGraph.projectID("Kuroe")]!
        let ring = ["a", "b", "c"].map { distance(at["projects/kuroe/\($0).md"]!, folder) }
        // quem não é citado fica em volta da pasta; folhas à mesma distância
        XCTAssertEqual(ring[1], ring[2], accuracy: 0.01)
        // quem é citado fica em volta de quem cita, mais perto dele do que da pasta
        let citer = at["projects/kuroe/a.md"]!
        for id in ["projects/kuroe/d.md", "projects/kuroe/e.md"] {
            XCTAssertLessThan(distance(at[id]!, citer), distance(at[id]!, folder))
        }
    }

    func testSameContentSamePicture() {
        let first = GraphOrbit.layout(StudioGraph(docs: sample))
        let again = GraphOrbit.layout(StudioGraph(docs: Array(sample.reversed())))
        XCTAssertEqual(first, again)
    }

    func testBigVaultKeepsItemsApart() {
        var docs: [StudioDoc] = []
        for p in 0..<6 {
            for i in 0..<(p == 0 ? 60 : 14) {
                // uma citação a cada três, em cadeia, e um círculo no fim
                let cite = i % 3 == 0 ? "[[P\(p) \(i + 1)]] [[P\(p) \(i + 2)]]" : i == 13 ? "[[P\(p) 12]]" : ""
                docs.append(doc("projects/p\(p)/\(i).md", "P\(p) \(i)", project: "P\(p)", body: cite))
            }
        }
        let graph = StudioGraph(docs: docs)
        let at = GraphOrbit.layout(graph)
        XCTAssertEqual(at.count, graph.nodes.count)
        let ids = at.keys.sorted()
        var close: [String] = []
        for (i, a) in ids.enumerated() {
            for b in ids.dropFirst(i + 1) where distance(at[a]!, at[b]!) < 50 { close.append("\(a) \(b)") }
        }
        XCTAssertEqual(close, [])
    }

    private func overlaps(_ graph: StudioGraph, _ scene: GraphScene) -> [String] {
        let shapes = graph.nodes.map { node in
            (node.id, GraphOrbit.boxes(node, side: scene.labels[node.id]!).map { box in
                let at = scene.positions[node.id]!
                return GraphOrbit.Box(minX: box.minX + at.x, minY: box.minY + at.y, maxX: box.maxX + at.x, maxY: box.maxY + at.y)
            })
        }
        var found: [String] = []
        for (i, a) in shapes.enumerated() {
            for b in shapes.dropFirst(i + 1) where a.1.contains(where: { x in b.1.contains { x.touches($0) } }) {
                found.append("\(a.0) × \(b.0)")
            }
        }
        return found
    }

    func testNamesAndDiscsNeverOverlapAndAreInsideTheBounds() {
        var docs: [StudioDoc] = []
        for (p, count) in [14, 3, 1, 5, 2, 1, 4].enumerated() {
            for i in 0..<count {
                let cite = i % 5 == 0 && count > 3 ? "[[Atualização de versão \(p) \(i + 1)]] [[Atualização de versão \(p) \(i + 2)]]" : ""
                docs.append(doc("projects/p\(p)/\(i).md", "Atualização de versão \(p) \(i)", project: "Projeto \(p)", body: cite))
            }
        }
        docs.append(doc("base/a.md", "Assinatura Apple", project: nil))
        let graph = StudioGraph(docs: docs)
        for aspect in [0.5, 1.0, 1.75] {
            let scene = GraphScene(graph: graph, docs: docs, tasks: [], proposals: [], aspect: aspect)
            XCTAssertEqual(overlaps(graph, scene), [])
            for node in graph.nodes {
                let at = scene.positions[node.id]!
                XCTAssertGreaterThanOrEqual(at.x - 15, scene.bounds.minX)
                XCTAssertLessThanOrEqual(at.x + 15, scene.bounds.maxX)
                XCTAssertGreaterThanOrEqual(at.y - 15, scene.bounds.minY)
                XCTAssertLessThanOrEqual(at.y + 15, scene.bounds.maxY)
            }
        }
    }

    /// O mapa do projeto no Demo, com as notas da fumaça: a linha de um não passa por cima de outro.
    func testProjectMapLinesDoNotCrossOtherDiscsOrNames() throws {
        let vault = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: vault.root) }
        try StudioDemo.seed(vault, today: Day("2027-01-01"))
        for (name, title, body) in [("tabela", "Plano da entrega", ""), ("sumiu", "Ideias de interface", ""),
                                    ("leitura", "Revisão da semana", ""), ("multi", "Próximos passos", ""),
                                    ("auto", "Roteiro do lançamento", ""),
                                    ("ligacoes", "Ideias para a semana", "[[Plano da entrega]] [[Roteiro do lançamento]] [[Tom de voz]]"),
                                    ("ata", "Ata de segunda", "[[Ideias para a semana]]")] {
            try vault.write("projects/kuroe/\(name).md", "---\ntype: note\ntitle: \(title)\n---\n\n\(body)\n")
        }
        let docs = vault.docs()
        let demo = Demo.snapshot(today: Day("2027-01-01"))
        let graph = StudioGraph(docs: docs, projects: demo.projects, tasks: demo.tasks).filtered(project: "Kuroe")
        for aspect in [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0] {
            let scene = GraphScene(graph: graph, docs: docs, tasks: demo.tasks, proposals: [], aspect: aspect,
                                   collapsing: true, project: "Kuroe")
            var crossed: [String] = []
            for line in scene.lines {
                for node in scene.graph.nodes where node.id != line.from && node.id != line.to {
                    let at = scene.positions[node.id]!
                    // o disco (sem a folga em volta) e o nome
                    let r = node.kind == .project ? 20.0 : 15.0
                    let disc = GraphOrbit.Box(minX: at.x - r, minY: at.y - r, maxX: at.x + r, maxY: at.y + r)
                    let name = GraphOrbit.boxes(node, side: scene.labels[node.id]!)[1].moved(at)
                    if [disc, name].contains(where: { $0.crossed(scene.positions[line.from]!, scene.positions[line.to]!) }) {
                        crossed.append("\(line.from) \(line.to) × \(node.title)")
                    }
                }
            }
            XCTAssertEqual(crossed, [], "formato \(aspect)")
        }
    }

    func testFolderLinesOnlyToWhoNobodyCites() {
        let graph = StudioGraph(docs: sample)
        let scene = GraphScene(graph: graph, docs: sample, tasks: [], proposals: [])
        let folder = StudioGraph.projectID("Kuroe")
        let linked = Set(scene.lines.filter { $0.kind == .belongs && ($0.from == folder || $0.to == folder) }
            .map { $0.from == folder ? $0.to : $0.from })
        XCTAssertEqual(linked, ["projects/kuroe/a.md", "projects/kuroe/b.md", "projects/kuroe/c.md"])
    }

    func testCitationCyclesAndLooseItemsAreAllPlaced() {
        let docs = [doc("x.md", "Um", project: nil, body: "[[Dois]]"), doc("y.md", "Dois", project: nil, body: "[[Um]]"),
                    doc("z.md", "Três", project: nil)]
        let at = GraphOrbit.layout(StudioGraph(docs: docs))
        XCTAssertEqual(at.count, 3)
        XCTAssertGreaterThan(distance(at["x.md"]!, at["y.md"]!), 60)
    }

    func testLabelGoesToTheFreeSide() {
        var graph = StudioGraph(docs: [])
        graph.nodes = ["a", "b"].map { GraphNode(id: $0, title: $0, kind: .doc) }
        graph.edges = [GraphEdge(from: "a", to: "b", kind: .link)]
        let sides = GraphOrbit.labelSides(graph, positions: ["a": .init(0, 0), "b": .init(0, 100)])
        XCTAssertEqual(sides["a"], .above)
        XCTAssertEqual(sides["b"], .below)
    }

    func testProjectScopeAndConnections() {
        var docs = sample
        docs[5] = doc("projects/casa/f.md", "Foxtrot", project: "Casa", body: "[[Bravo]]")
        let graph = StudioGraph(docs: docs)
        let scoped = graph.filtered(project: "Kuroe")
        XCTAssertTrue(scoped.nodes.contains { $0.id == "projects/casa/f.md" })
        XCTAssertFalse(scoped.nodes.contains { $0.id == "base/solta.md" })
        // o item de fora orbita o citado, em vez de ficar solto
        let at = GraphOrbit.layout(scoped)
        XCTAssertLessThan(distance(at["projects/casa/f.md"]!, at["projects/kuroe/b.md"]!), 200)
        let links = graph.connections(of: "projects/kuroe/b.md")
        XCTAssertEqual(links.citedBy.map(\.id), ["projects/casa/f.md"])
        XCTAssertTrue(links.cites.isEmpty)
    }

    func testSceneStates() {
        var blocked = TaskItem(title: "Travada")
        blocked.description = "Bloqueio: conta"
        let graph = StudioGraph(docs: [], tasks: [blocked])
        let scene = GraphScene(graph: graph, docs: [], tasks: [blocked], proposals: [])
        XCTAssertEqual(scene.states[StudioGraph.taskID(blocked.id)], .blocked)
        XCTAssertEqual(scene.positions.count, 1)
    }

    /// Medição da Onda 1: só imprime (roda no Linux e no CI).
    func testMeasureLargeMap() {
        var docs: [StudioDoc] = []
        for i in 0..<600 {
            let p = i % 12
            docs.append(doc("projects/p\(p)/\(i).md", "Nota \(i)", project: "P\(p)", body: i % 4 == 0 ? "[[Nota \(i + 12)]]" : ""))
        }
        let graph = StudioGraph(docs: docs)
        let start = Date()
        let scene = GraphScene(graph: graph, docs: docs, tasks: [], proposals: [])
        print("ONDA1 sobreposições no desenho grande: \(overlaps(graph, scene).count)")
        print("ONDA1 desenho de \(scene.positions.count) itens: \(Int(Date().timeIntervalSince(start) * 1000)) ms")
    }
}
