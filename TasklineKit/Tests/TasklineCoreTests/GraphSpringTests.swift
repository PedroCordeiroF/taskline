import XCTest
@testable import TasklineCore

/// TL-77: os ligados acompanham o arraste como molas e o mapa volta ao repouso.
final class GraphSpringTests: XCTestCase {
    private let positions: [String: GraphLayout.Point] = [
        "a": .init(0, 0), "b": .init(100, 0), "c": .init(200, 0), "d": .init(300, 0), "longe": .init(0, 600),
    ]
    private let edges = [GraphEdge(from: "a", to: "b", kind: .link), GraphEdge(from: "b", to: "c", kind: .link),
                         GraphEdge(from: "c", to: "d", kind: .link)]

    private func settle(_ spring: inout GraphSpring) -> Int {
        var frames = 0
        repeat {
            spring.step()
            frames += 1
        } while !spring.settled && frames < 1000
        return frames
    }

    func testPickingAnItemUpMovesNothing() {
        var spring = GraphSpring(positions: positions, edges: edges, held: "a")
        spring.step()
        XCTAssertEqual(spring.positions, positions)
        XCTAssertTrue(spring.settled)
    }

    func testNeighboursFollowAndFarOnesStay() {
        var spring = GraphSpring(positions: positions, edges: edges, held: "a")
        spring.drag(to: .init(-200, 0))
        for _ in 0..<60 { spring.step() }
        XCTAssertLessThan(spring.positions["b"]!.x, 60)
        XCTAssertLessThan(spring.positions["b"]!.x, spring.positions["c"]!.x)
        // a três ligações ou sem ligação: parado
        XCTAssertEqual(spring.positions["d"], positions["d"])
        XCTAssertEqual(spring.positions["longe"], positions["longe"])
        XCTAssertEqual(spring.positions["a"], .init(-200, 0))
    }

    func testItComesToRestAfterLettingGo() {
        var spring = GraphSpring(positions: positions, edges: edges, held: "a")
        spring.drag(to: .init(-400, 250))
        spring.release()
        XCTAssertLessThanOrEqual(settle(&spring), 241)
        XCTAssertNil(spring.held)
    }
}
