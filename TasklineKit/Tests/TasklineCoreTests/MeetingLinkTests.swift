import XCTest
@testable import TasklineCore

final class MeetingLinkTests: XCTestCase {
    private func find(_ notes: String, url: String? = nil) -> String? {
        MeetingLink.find(url: url.flatMap { URL(string: $0) }, location: nil, notes: notes)
    }

    func testKnownServices() {
        XCTAssertEqual(find("Entre em https://meet.google.com/abc-defg-hij."), "https://meet.google.com/abc-defg-hij")
        XCTAssertEqual(find("<https://us02web.zoom.us/j/123?pwd=x>"), "https://us02web.zoom.us/j/123?pwd=x")
        XCTAssertNotNil(find("", url: "https://zoom.us/j/1"))
        XCTAssertNotNil(find("https://discord.com/channels/1/2"))
    }

    func testOtherLinksAreIgnored() {
        XCTAssertNil(find("Treino: https://app.exemplo.com/registro"))
        XCTAssertNil(find("https://evil-zoom.us/j/1"))
        XCTAssertNil(find("https://zoom.us.exemplo.com/j/1"))
        XCTAssertNil(find("http://meet.google.com/abc"))
        XCTAssertNil(find("https://discord.com/download"))
        XCTAssertNil(find("", url: "https://exemplo.com/agenda"))
    }

    func testSkipsOrdinaryLinkBeforeTheMeeting() {
        XCTAssertEqual(find("Pauta https://exemplo.com/doc sala https://meet.jit.si/sala", url: "https://exemplo.com"),
                       "https://meet.jit.si/sala")
    }

    func testOutlookSafeLinks() {
        XCTAssertEqual(find("https://nam.safelinks.protection.outlook.com/?url=https%3A%2F%2Fteams.microsoft.com%2Fl%2Fmeetup-join%2F1&data=x"),
                       "https://teams.microsoft.com/l/meetup-join/1")
    }
}
