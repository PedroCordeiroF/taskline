import XCTest
@testable import TasklineCore

final class CurrentRowTests: XCTestCase {
    private func item(_ id: String, _ start: TimeInterval, _ end: TimeInterval) -> DayTimeline.Row {
        .single(AgendaItem(id: id, kind: .meeting, title: "Exemplo",
                           start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end)))
    }

    func testNowButtonPicksTheCurrentOrNextRowAndFallsBackToTheLast() {
        let rows = [item("a", 0, 100), item("b", 200, 300), item("c", 400, 500)]
        func at(_ seconds: TimeInterval) -> String? {
            DayTimeline.currentRowID(rows, now: Date(timeIntervalSince1970: seconds))
        }
        XCTAssertEqual(at(50), "a")
        XCTAssertEqual(at(150), "b")
        XCTAssertEqual(at(250), "b")
        XCTAssertEqual(at(900), "c")
        XCTAssertNil(DayTimeline.currentRowID([], now: Date()))
    }
}
