import XCTest
@testable import TasklineCore

final class TimelineTests: XCTestCase {
    private let day = Day("2030-03-13")

    private func item(_ id: String, _ from: Int, _ to: Int) -> AgendaItem {
        AgendaItem(id: id, kind: .meeting, title: id, start: day.date(minute: from), end: day.date(minute: to))
    }

    private var window: DateInterval { Planner.workday(day, from: 8 * 60, to: 12 * 60) }

    func testRowsMixFreeSingleAndConflict() {
        let rows = DayTimeline.rows([item("a", 540, 600), item("b", 570, 660), item("c", 690, 720)], window: window)
        XCTAssertEqual(rows.map(\.id), ["free:\(Int(day.date(minute: 480).timeIntervalSince1970))", "conflict:a|b",
                                        "free:\(Int(day.date(minute: 660).timeIntervalSince1970))", "c"])
        guard case .conflict(let shared, _) = rows[1] else { return XCTFail() }
        XCTAssertEqual(shared, DateInterval(start: day.date(minute: 570), end: day.date(minute: 600)))
    }

    func testBackToBackAndDoneDoNotConflict() {
        XCTAssertNil(DayTimeline.overlap([item("a", 600, 660), item("b", 660, 720)]))
        let rows = DayTimeline.rows([item("a", 540, 600), item("b", 540, 600)], window: window, done: ["b"])
        XCTAssertFalse(rows.contains { if case .conflict = $0 { return true } else { return false } })
    }

    func testRulerMapsAndSnaps() {
        let ruler = DayRuler(top: 100, bottom: 940, startMinute: 420, endMinute: 1260)
        XCTAssertEqual(ruler.minute(y: 100), 420)
        XCTAssertEqual(ruler.minute(y: 2000), 1260)
        XCTAssertEqual(ruler.y(minute: 840), 520)
        let free = ruler.free([item("a", 600, 660)], dayStart: day.date())
        XCTAssertEqual(free, [420...600, 660...1260])
        XCTAssertEqual(ruler.snap(minute: 473, duration: 30, free: free), 480)
        XCTAssertEqual(ruler.snap(minute: 595, duration: 30, free: free), 570)
        XCTAssertNil(ruler.snap(minute: 630, duration: 30, free: free))
        XCTAssertNil(ruler.snap(minute: 500, duration: 300, free: [420...600]))
    }
}
