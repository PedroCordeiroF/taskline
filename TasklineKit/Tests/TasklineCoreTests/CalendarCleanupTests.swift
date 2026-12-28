import XCTest
@testable import TasklineCore

final class CalendarCleanupTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ id: String, _ title: String, calendar: String = "a", location: String? = nil,
                       minutes: Int = 60) -> LocalEvent {
        LocalEvent(externalID: id, calendarKey: calendar, title: title, start: start,
                   end: start.addingTimeInterval(Double(minutes) * 60), location: location)
    }

    func testCanceledTitles() {
        XCTAssertTrue(CalendarCleanup.isCanceled(title: "Canceled event with note: reunião"))
        XCTAssertTrue(CalendarCleanup.isCanceled(title: "  CANCELED: alinhamento"))
        XCTAssertTrue(CalendarCleanup.isCanceled(title: "Cancelado: alinhamento"))
        XCTAssertFalse(CalendarCleanup.isCanceled(title: "Revisar pedidos cancelados"))
        XCTAssertEqual(CalendarCleanup.clean([event("1", "Canceled: x"), event("2", "Planejamento")]).map(\.externalID), ["2"])
    }

    func testDuplicatesKeepTheMostComplete() {
        let cleaned = CalendarCleanup.clean([event("1", "Academia"), event("2", " academia ", calendar: "b", location: "Sala 1"),
                                             event("3", "Academia", minutes: 30)])
        XCTAssertEqual(cleaned.map(\.externalID), ["2", "3"])
    }

    func testDuplicateChoiceDoesNotDependOnOrder() {
        let a = event("1", "Academia"), b = event("2", "Academia", calendar: "b")
        XCTAssertEqual(CalendarCleanup.clean([a, b]), CalendarCleanup.clean([b, a]))
    }

    func testAgendaFindsEventAndReplacesCloud() {
        let kept = event("1", "Academia", location: "Sala 1")
        let agenda = LocalAgenda([kept, event("2", "Academia")])
        var snapshot = Snapshot()
        snapshot.events = [CalendarEvent(eventKey: "c", title: "Canceled: x", startsAt: start, endsAt: start),
                           CalendarEvent(eventKey: "d", title: "Nuvem", startsAt: start, endsAt: start),
                           CalendarEvent(eventKey: "e", title: "nuvem", startsAt: start, endsAt: start)]
        XCTAssertEqual(agenda.display(snapshot, useLocal: true).events.map(\.eventKey), [kept.key])
        XCTAssertEqual(agenda.display(snapshot, useLocal: false).events.map(\.eventKey), ["d"])
        XCTAssertEqual(agenda.event(for: "event:" + kept.key), kept)
    }

    func testMirrorKeepsBusyWhenDuplicated() {
        let mirrored = CalendarMirror.events(from: [event("1", "Consulta", location: "Sala 1"),
                                                    event("2", "Consulta", calendar: "b"),
                                                    event("3", "Canceled: y")],
                                             modes: ["a": .title, "b": .busy])
        XCTAssertEqual(mirrored.map(\.title), ["Ocupado"])
    }

    func testNextMeetingSkipsFinished() {
        let items = [AgendaItem(id: "old", kind: .meeting, title: "a", start: start.addingTimeInterval(-7200), end: start.addingTimeInterval(-3600)),
                     AgendaItem(id: "later", kind: .meeting, title: "b", start: start.addingTimeInterval(3600), end: start.addingTimeInterval(7200)),
                     AgendaItem(id: "soon", kind: .meeting, title: "c", start: start, end: start.addingTimeInterval(1800))]
        XCTAssertEqual(AgendaItem.nextMeetingID(items, after: start), "soon")
    }
}
