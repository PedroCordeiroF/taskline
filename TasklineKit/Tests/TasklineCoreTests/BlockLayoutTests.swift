import XCTest
@testable import TasklineCore

final class BlockLayoutTests: XCTestCase {
    private let day = Day("2030-03-13")

    private func item(_ id: String, _ from: Int, _ to: Int) -> AgendaItem {
        AgendaItem(id: id, kind: .meeting, title: id, start: day.date(minute: from), end: day.date(minute: to))
    }

    private var window: DateInterval { Planner.workday(day, from: 7 * 60, to: 21 * 60) }

    /// Nenhum par de blocos desenhados divide tempo e coluna ao mesmo tempo.
    private func assertNoCollision(_ groups: [BlockLayout.Group], file: StaticString = #filePath, line: UInt = #line) {
        let all = groups.enumerated().flatMap { index, group in group.blocks.map { (index, $0) } }
        for (i, a) in all.enumerated() {
            XCTAssertGreaterThanOrEqual(a.1.start, window.start, file: file, line: line)
            XCTAssertLessThanOrEqual(a.1.end, window.end, file: file, line: line)
            for b in all.dropFirst(i + 1) where a.1.start < b.1.end && b.1.start < a.1.end {
                XCTAssertEqual(a.0, b.0, "grupos diferentes se cruzam", file: file, line: line)
                XCTAssertNotEqual(a.1.column, b.1.column, "\(a.1.item.id) cobre \(b.1.item.id)", file: file, line: line)
            }
        }
    }

    func testConsecutiveQuartersStayInOneColumn() {
        let groups = BlockLayout.groups([item("a", 600, 615), item("b", 615, 630)], window: window, minimumMinutes: 15)
        XCTAssertEqual(groups.count, 2)
        XCTAssertFalse(groups.contains(where: \.isConflict))
        XCTAssertEqual(groups.map(\.columns), [1, 1])
        assertNoCollision(groups)
    }

    func testVeryShortItemsSplitWithoutFakeConflict() {
        let groups = BlockLayout.groups([item("a", 600, 605), item("b", 605, 610)], window: window, minimumMinutes: 15)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].columns, 2)
        XCTAssertFalse(groups[0].isConflict)
        assertNoCollision(groups)
    }

    func testShortItemAtEndOfWindowDoesNotCoverThePreviousOne() {
        let groups = BlockLayout.groups([item("a", 1230, 1255), item("b", 1255, 1260)], window: window, minimumMinutes: 15)
        XCTAssertEqual(groups[0].columns, 2)
        assertNoCollision(groups)
    }

    func testTwoThreeAndFiveAtOnce() {
        for count in 2...5 {
            let items = (0..<count).map { item("i\($0)", 600 + $0 * 5, 720) }
            let group = BlockLayout.groups(items, window: window, minimumMinutes: 15)[0]
            XCTAssertEqual(group.columns, min(count, 3))
            XCTAssertEqual(group.hiddenCount, max(count - 3, 0))
            XCTAssertTrue(group.isConflict)
            assertNoCollision([group])
        }
    }

    func testNarrowColumnLimitsColumns() {
        XCTAssertEqual(BlockLayout.columnLimit(needed: 2, width: 63), 2)
        XCTAssertEqual(BlockLayout.columnLimit(needed: 3, width: 63), 1)
        XCTAssertEqual(BlockLayout.columnLimit(needed: 5, width: 90), 2)
        XCTAssertEqual(BlockLayout.columnLimit(needed: 5, width: 200), 3)
        XCTAssertEqual(BlockLayout.columnLimit(needed: 1, width: 10), 1)
    }

    func testDenseDayNeverCollides() {
        let items = (0..<60).map { item("n\($0)", 420 + ($0 * 37) % 800, 420 + ($0 * 37) % 800 + 5 + ($0 * 11) % 90) }
        for minimum in [0, 15, 30] {
            assertNoCollision(BlockLayout.groups(items, window: window, minimumMinutes: minimum))
        }
    }
}
