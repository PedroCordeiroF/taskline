import XCTest
@testable import TasklineCore

final class MeetingDetailTests: XCTestCase {
    func testRemoteMeetingsNeverReachTheMap() {
        for raw in [nil, "", "  ", "Sl", "Google Meet", "meet.google.com/abc-defg-hij", "Microsoft Teams Meeting",
                    "Reunião do Microsoft Teams", "REUNIÃO ONLINE", "Online", "Zoom", "Zoom Meeting ID: 123 456 789",
                    "Remoto", "Videoconferência", "Ligação", "A definir", "Link no convite", "(Teams)",
                    "https://example.zoom.us/j/1", "Entrar em www.example.org/sala", "123 456 789",
                    "+55 (21) 90000-0000", "Microsoft Teams; Online"] {
            XCTAssertNil(PhysicalPlace.clean(raw), raw ?? "nil")
        }
    }

    func testRealAddressesStay() {
        XCTAssertEqual(PhysicalPlace.clean("  Praça Central  "), "Praça Central")
        XCTAssertEqual(PhysicalPlace.clean("Rua Exemplo, 100 - Centro"), "Rua Exemplo, 100 - Centro")
        XCTAssertEqual(PhysicalPlace.clean("Zoom Café"), "Zoom Café")
        XCTAssertEqual(PhysicalPlace.clean("Av. Paulista, 1000, São Paulo"), "Av. Paulista, 1000, São Paulo")
        XCTAssertEqual(PhysicalPlace.clean("Rua Exemplo, 10, 8º andar, sala 2"), "Rua Exemplo, 10, 8º andar, sala 2")
    }

    func testInternalRoomsAreTextOnly() {
        for room in ["ORG-8°-Sala de Reunião [ORG]", "ORG-8°-Sala de Reunião [ORG] (10)", "Auditório Azul",
                     "Sala 301", "Bloco B, 2º andar", "ORG [12]"] {
            XCTAssertNil(PhysicalPlace.clean(room), room)
            XCTAssertEqual(PhysicalPlace.physical(room), room)
        }
        XCTAssertEqual(PhysicalPlace.physical("Microsoft Teams Meeting; Auditório Azul"), "Auditório Azul")
        XCTAssertNil(PhysicalPlace.physical("Google Meet"))
    }

    func testMapResultNeedsStreetAndSameCountry() {
        func accepts(_ input: String, street: Bool = true, country: String?) -> Bool {
            PhysicalPlace.accepts(input: input, hasStreetDetail: street, country: country, deviceRegion: "BR")
        }
        XCTAssertTrue(accepts("Av. Paulista, 1000", country: "BR"))
        XCTAssertFalse(accepts("Av. Paulista, 1000", street: false, country: "BR"))
        XCTAssertFalse(accepts("Hotel Exemplo", country: "KZ"))
        XCTAssertFalse(accepts("Hotel Exemplo", country: nil))
        XCTAssertTrue(accepts("10 Main St, Lisboa, Portugal", country: "PT"))
    }

    func testDetailShowsConflictsAndOnlyRealPlacesAndLinks() {
        let day = Day("2026-12-28")
        var snapshot = Snapshot()
        snapshot.events = [
            CalendarEvent(eventKey: "a", title: "Revisão", startsAt: day.date(minute: 600), endsAt: day.date(minute: 660)),
            CalendarEvent(eventKey: "b", title: "Outra", startsAt: day.date(minute: 630), endsAt: day.date(minute: 690)),
            CalendarEvent(eventKey: "c", title: "Depois", startsAt: day.date(minute: 660), endsAt: day.date(minute: 700)),
        ]
        let event = LocalEvent(externalID: "a", calendarKey: "k", title: "Revisão", start: day.date(minute: 600),
                               end: day.date(minute: 660), location: "Google Meet",
                               notes: "Pauta https://meet.google.com/abc-defg-hij")
        let detail = MeetingDetail.make(itemID: "event:a", display: snapshot, event: event, calendarName: "Trabalho")
        XCTAssertEqual(detail?.conflicts, ["Outra"])
        XCTAssertNil(detail?.place)
        XCTAssertEqual(detail?.link, "https://meet.google.com/abc-defg-hij")
        XCTAssertNil(MeetingDetail.make(itemID: "event:zz", display: snapshot, event: nil, calendarName: nil))
    }
}
