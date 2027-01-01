import XCTest
@testable import TasklineCore

final class GraphDigestTests: XCTestCase {
    private func folder(_ name: String) -> GraphNode {
        GraphNode(id: StudioGraph.projectID(name), title: name, kind: .project, project: name)
    }

    private func item(_ id: String, _ project: String?) -> GraphNode {
        GraphNode(id: id, title: "Item número \(id)", kind: .doc, project: project)
    }

    /// Projeto "Kuroe" com `count` itens, todos presos à pasta.
    private func project(_ count: Int, extra: [GraphNode] = [], links: [(String, String)] = []) -> StudioGraph {
        let items = (0..<count).map { item("k\($0)", "Kuroe") }
        var graph = StudioGraph(docs: [])
        graph.nodes = [folder("Kuroe")] + items + extra
        graph.edges = items.map { GraphEdge(from: $0.id, to: StudioGraph.projectID("Kuroe"), kind: .belongs) }
        graph.edges += links.map { GraphEdge(from: $0.0, to: $0.1, kind: .link) }
        return graph
    }

    private func assertNoOverlap(_ graph: StudioGraph, _ arranged: GraphOrbit.Arrangement,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let byID = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })
        let all = arranged.positions.map { id, at in
            (id, GraphOrbit.boxes(byID[id]!, side: arranged.labels[id]!)[0].moved(at))
        }
        for (i, a) in all.enumerated() {
            for b in all.dropFirst(i + 1) {
                XCTAssertFalse(a.1.touches(b.1, gap: 0), "\(a.0) em cima de \(b.0)", file: file, line: line)
            }
        }
    }

    func testPlusNNeverHidesAttentionAndHidesDoneFirst() {
        var states: [String: GraphState] = ["k0": .waiting, "k1": .blocked, "k2": .stale, "k3": .proposal]
        for i in 4..<10 { states["k\(i)"] = .done }
        let out = GraphDigest.vault(project(20), states: states)
        let ids = Set(out.nodes.map(\.id))
        XCTAssertTrue(Set(["k0", "k1", "k2", "k3"]).isSubset(of: ids))
        XCTAssertTrue((4..<10).allSatisfy { !ids.contains("k\($0)") })
        XCTAssertEqual(out.nodes.first { $0.more != nil }?.more, 12)
        XCTAssertEqual(out.nodes.filter { $0.kind == .doc && $0.more == nil }.count, GraphDigest.perProject)
        XCTAssertTrue(out.edges.allSatisfy { ids.contains($0.from) && ids.contains($0.to) })
    }

    func testPlusNKeepsEveryAttentionItemBeyondTheLimit() {
        let states = Dictionary(uniqueKeysWithValues: (0..<12).map { ("k\($0)", GraphState.blocked) })
        let ids = Set(GraphDigest.vault(project(16), states: states).nodes.map(\.id))
        XCTAssertTrue((0..<12).allSatisfy { ids.contains("k\($0)") })
    }

    func testNoPlusOneAndPinnedItemShows() {
        XCTAssertNil(GraphDigest.vault(project(9), states: [:]).nodes.first { $0.more != nil })
        let ids = Set(GraphDigest.vault(project(30), states: [:], pinned: ["k29"]).nodes.map(\.id))
        XCTAssertTrue(ids.contains("k29"))
    }

    func testTwoRingsSeparateAttentionAndCitersFromTheRest() {
        let graph = GraphDigest.project(project(30, links: [("k1", "k2"), ("k3", "k4")]), name: "Kuroe", states: ["k0": .waiting])
        let arranged = GraphOrbit.rings(graph, states: ["k0": .waiting], aspect: 1.4)
        func reach(_ id: String) -> Double {
            let p = arranged.positions[id]!
            return ((p.x / 1.4) * (p.x / 1.4) + p.y * p.y).squareRoot()
        }
        let inner = ["k0", "k1", "k3"].map(reach), outer = (5..<30).map { reach("k\($0)") }
        XCTAssertLessThan(inner.max()!, outer.min()!)
        XCTAssertEqual(arranged.parents["k2"], "k1")
        XCTAssertEqual(arranged.positions.count, 31)
        assertNoOverlap(graph, arranged)
    }

    func testOtherProjectsAreMarkedAtTheEdgeAndCrossingIsKnown() {
        let graph = project(6, extra: [folder("Site novo"), item("x", "Site novo"), item("y", "Site novo")],
                            links: [("k0", "x"), ("y", "k1"), ("x", "y")])
        let out = GraphDigest.project(graph, name: "Kuroe", states: [:])
        XCTAssertNil(out.node(StudioGraph.projectID("Site novo")))
        XCTAssertEqual(out.node("x")?.outside, "Site novo")
        XCTAssertNil(out.node("k0")?.outside)
        XCTAssertFalse(out.edges.contains { $0.from == "x" && $0.to == "y" })
        XCTAssertTrue(GraphDigest.crosses(GraphEdge(from: "k0", to: "x", kind: .link), projects: ["k0": "Kuroe", "x": "Site novo"]))
        XCTAssertFalse(GraphDigest.crosses(GraphEdge(from: "k0", to: "k1", kind: .link), projects: ["k0": "Kuroe", "k1": "kuroe"]))
        let arranged = GraphOrbit.rings(out, states: [:])
        let far = (2..<6).map { i in arranged.positions["k\(i)"]! }.map { abs($0.y) }.max()!
        for id in ["x", "y"] {
            let p = arranged.positions[id]!
            XCTAssertGreaterThan((p.x * p.x + p.y * p.y).squareRoot(), far)
        }
        assertNoOverlap(out, arranged)
    }

    func testDoneCollapsesOnlyInBigProjects() {
        let states = Dictionary(uniqueKeysWithValues: (0..<20).map { ("k\($0)", GraphState.done) })
        XCTAssertNil(GraphDigest.project(project(36), name: "Kuroe", states: states).nodes.first { $0.more != nil })
        let big = GraphDigest.project(project(50), name: "Kuroe", states: states)
        XCTAssertEqual(big.nodes.first { $0.more != nil }?.more, 20)
        XCTAssertEqual(big.nodes.first { $0.more != nil }?.title, "concluídas")
        XCTAssertNil(GraphDigest.project(project(50), name: "Kuroe", states: states, expanded: true).nodes.first { $0.more != nil })
        assertNoOverlap(big, GraphOrbit.rings(big, states: states))
    }

    func testUnlinkedItemsGetTheirOwnArea() {
        let graph = project(5, extra: [item("solto1", nil), item("solto2", nil)])
        let arranged = GraphOrbit.arrange(graph)
        let area = arranged.looseArea!
        for (id, p) in arranged.positions {
            let inside = p.x > area.minX && p.x < area.maxX && p.y > area.minY && p.y < area.maxY
            XCTAssertEqual(inside, id.hasPrefix("solto"), id)
        }
    }

    func testIPadKeepsTheMapAndIPhoneDoesNot() {
        XCTAssertFalse(DeviceKind.phone.hasMap)
        XCTAssertTrue(DeviceKind.pad.hasMap)
        XCTAssertTrue(ShortcutAction.graph.onTouch(.pad))
        XCTAssertTrue(ShortcutAction.map.onTouch(.pad))
        XCTAssertFalse(ShortcutAction.graph.onTouch(.phone))
        XCTAssertFalse(ShortcutAction.refresh.onTouch(.pad))
        XCTAssertTrue(Palette.commands(on: .pad).contains { $0.id == "map" })
        XCTAssertFalse(Palette.commands(on: .phone).contains { $0.id == "map" })
    }
}
