import XCTest
@testable import TasklineCore

final class MonthAgendaTests: XCTestCase {
    private func event(_ key: String, _ day: String, _ start: Int, _ end: Int, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(eventKey: key, title: key, startsAt: Day(day).date(minute: start),
                      endsAt: Day(day).date(minute: end), allDay: allDay)
    }

    func testWeeksCoverTheMonthFromMonday() {
        let weeks = MonthGrid.weeks(of: Day("2026-12-28"))
        XCTAssertEqual(weeks.count, 5)
        XCTAssertEqual(weeks.first?.first, Day("2026-11-30"))
        XCTAssertEqual(weeks.last?.last, Day("2027-01-03"))
        // fevereiro que começa na segunda cabe em 4 semanas
        XCTAssertEqual(MonthGrid.weeks(of: Day("2027-02-10")).count, 4)
    }

    func testMonthNavigationStartsOnTheFirst() {
        XCTAssertEqual(MonthGrid.adding(months: 1, to: Day("2026-12-31")), Day("2027-01-01"))
        XCTAssertEqual(MonthGrid.adding(months: -1, to: Day("2027-03-31")), Day("2027-02-01"))
    }

    func testEntriesByDayWithConflictsAndBusyTime() {
        var snapshot = Snapshot()
        snapshot.events = [
            event("b", "2026-12-28", 14 * 60, 15 * 60),
            event("c", "2026-12-28", 14 * 60 + 30, 16 * 60),
            event("a", "2026-12-28", 9 * 60, 10 * 60),
            // dia inteiro termina na meia-noite seguinte e não vaza para o outro dia
            event("feriado", "2026-12-28", 0, 24 * 60, allDay: true),
        ]
        var due = TaskItem(title: "sem hora", dueDate: Day("2026-12-28"))
        due.status = .done
        let canceled = TaskItem(title: "cancelada", status: .canceled, dueDate: Day("2026-12-28"))
        snapshot.tasks = [due, canceled]

        let days = MonthGrid.days(snapshot, in: MonthGrid.weeks(of: Day("2026-12-01")).flatMap { $0 })
        let day = days[Day("2026-12-28")] ?? MonthDay()

        XCTAssertEqual(day.entries.map(\.title), ["feriado", "a", "b", "c", "sem hora"])
        XCTAssertEqual(day.groups.map { $0.map(\.title) }, [["feriado"], ["a"], ["b", "c"], ["sem hora"]])
        XCTAssertEqual(day.conflicts, 1)
        XCTAssertEqual(day.busyMinutes(on: Day("2026-12-28")), 180)
        XCTAssertEqual(day.colors, ["slate"])
        XCTAssertNil(days[Day("2026-12-29")])
    }

    func testEventSpanningDaysAppearsOnEach() {
        var snapshot = Snapshot()
        snapshot.events = [CalendarEvent(eventKey: "viagem", title: "viagem",
                                         startsAt: Day("2026-11-28").date(minute: 600),
                                         endsAt: Day("2026-12-02").date(minute: 600))]
        let days = MonthGrid.days(snapshot, in: MonthGrid.weeks(of: Day("2026-12-01")).flatMap { $0 })
        XCTAssertEqual(days.keys.sorted().map(\.value), ["2026-11-30", "2026-12-01", "2026-12-02"])
    }
}
