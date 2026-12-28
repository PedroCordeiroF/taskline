import XCTest
@testable import TasklineCore

final class OverlapTests: XCTestCase {
    private func at(_ hour: Double) -> Date { Date(timeIntervalSince1970: hour * 3600) }
    private func item(_ id: String, _ from: Double, _ to: Double, _ kind: AgendaKind = .meeting) -> AgendaItem {
        AgendaItem(id: id, kind: kind, title: id, start: at(from), end: at(to))
    }
    private var workday: DateInterval { DateInterval(start: at(8), end: at(18)) }

    func testTwoSimultaneousMeetings() {
        let items = [item("a", 10, 11), item("b", 10, 11)]
        let cluster = OverlapLayout.clusters(items)[0]
        XCTAssertEqual(cluster.columnCount, 2)
        XCTAssertEqual(cluster.items.map(\.columnIndex), [0, 1])
        XCTAssertEqual(OverlapLayout.conflictCount(items), 1)
        XCTAssertEqual(IntervalUnion.minutes(IntervalUnion.busy(items, in: workday)), 60)
        XCTAssertEqual(IntervalUnion.minutes(IntervalUnion.free(items, in: workday)), 540)
    }

    func testThreeSimultaneousAndCap() {
        var items = [item("a", 10, 11), item("b", 10, 11), item("c", 10, 11)]
        XCTAssertEqual(OverlapLayout.clusters(items)[0].hiddenCount, 0)
        items += [item("d", 10, 11), item("e", 10, 11)]
        let cluster = OverlapLayout.clusters(items)[0]
        XCTAssertEqual(cluster.columnCount, 5)
        XCTAssertEqual(cluster.visibleColumnCount, 3)
        XCTAssertEqual(cluster.hiddenCount, 2)
    }

    func testMeetingAndTask() throws {
        var task = TaskItem(title: "Relatório")
        task.scheduledAt = at(10.5)
        task.durationMin = 60
        let items = [item("a", 10, 11), try XCTUnwrap(AgendaItem(task: task))]
        XCTAssertEqual(OverlapLayout.clusters(items)[0].columnCount, 2)
        XCTAssertEqual(IntervalUnion.minutes(IntervalUnion.busy(items, in: workday)), 90)
        XCTAssertEqual(IntervalUnion.minutes(IntervalUnion.free(items, in: workday)), 510)
    }

    func testChainReusesColumnAndCountsOnce() {
        let items = [item("a", 9, 11), item("b", 10, 12), item("c", 11, 13), item("d", 15, 16)]
        let clusters = OverlapLayout.clusters(items)
        XCTAssertEqual(clusters.count, 2)
        XCTAssertEqual(clusters[0].columnCount, 2)
        XCTAssertEqual(clusters[0].items.map(\.columnIndex), [0, 1, 0])
        XCTAssertFalse(clusters[1].isConflict)
        XCTAssertEqual(IntervalUnion.minutes(IntervalUnion.busy(items, in: workday)), 300)
    }

    func testBackToBackIsNotConflict() {
        let items = [item("a", 10, 11), item("b", 11, 12)]
        XCTAssertEqual(OverlapLayout.conflictCount(items), 0)
        XCTAssertEqual(IntervalUnion.busy(items, in: workday).count, 1)
    }

    func testPartialOverlapFromReportedScreen() {
        let items = [item("tarefa", 10.75, 11.5), item("reuniao", 11, 12)]
        let clusters = OverlapLayout.clusters(items)
        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].columnCount, 2)
        XCTAssertEqual(clusters[0].items.map(\.columnIndex), [0, 1])
    }

    func testConsecutiveQuarterHoursAreNotConflict() {
        let items = [item("a", 10, 10.25), item("b", 10.25, 10.5)]
        XCTAssertEqual(OverlapLayout.clusters(items).map(\.columnCount), [1, 1])
        XCTAssertEqual(OverlapLayout.conflictCount(items), 0)
    }

    func testClipsToWindowAndIgnoresDuplicates() {
        let items = [item("a", 7, 9), item("a", 7, 9), item("b", 17, 20)]
        XCTAssertEqual(OverlapLayout.conflictCount(items), 0)
        XCTAssertEqual(IntervalUnion.minutes(IntervalUnion.busy(items, in: workday)), 120)
    }

    func testWhatDoesNotOccupyTime() {
        XCTAssertNil(AgendaItem(task: TaskItem(title: "sem hora")))
        XCTAssertNil(AgendaItem(event: LocalEvent(externalID: "x", calendarKey: "c", title: "feriado",
                                                  start: at(0), end: at(24), allDay: true)))
    }
}
