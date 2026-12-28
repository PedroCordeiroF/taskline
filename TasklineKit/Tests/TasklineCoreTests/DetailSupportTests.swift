import XCTest
@testable import TasklineCore

final class DetailSupportTests: XCTestCase {
    func testPopupIsTheDefaultPresentation() {
        XCTAssertEqual(DetailPresentation(stored: nil), .popup)
        XCTAssertEqual(DetailPresentation(stored: "??"), .popup)
        XCTAssertEqual(DetailPresentation(stored: "sidebar"), .sidebar)
        XCTAssertEqual(DetailPresentation.popup.other, .sidebar)
        XCTAssertEqual(DetailPresentation.sidebar.other, .popup)
    }

    func testEditorRejectsBlankTitleAndInsecureLink() {
        let base = TaskItem(title: "Exemplo")
        var draft = base
        draft.title = "   "
        draft.meetingURL = "http://example.com"
        draft.location = ""
        XCTAssertTrue(draft.editorChanges(from: base).fields.isEmpty)

        draft.meetingURL = "https://example.com"
        draft.location = String(repeating: "a", count: 400)
        let result = draft.editorChanges(from: base)
        XCTAssertEqual(result.clean.location?.count, 300)
        XCTAssertEqual(Set(result.fields.keys), ["meeting_url", "location"])
    }

    func testAccountNameAndEventIDFallbacks() {
        XCTAssertEqual(CalendarSourceKind.exchange.accountName("  "), "Exchange")
        XCTAssertEqual(CalendarSourceKind.exchange.accountName("Trabalho"), "Trabalho")
        XCTAssertEqual(CalendarSourceKind.stableEventID(external: "a", local: "b"), "a")
        XCTAssertEqual(CalendarSourceKind.stableEventID(external: "", local: "b"), "b")
        XCTAssertEqual(CalendarSourceKind.stableEventID(external: nil, local: "b"), "b")
        XCTAssertNil(CalendarSourceKind.stableEventID(external: nil, local: nil))
    }

    func testOnlyFullAccessCanReadEvents() {
        XCTAssertEqual(CalendarAccess.allCases.filter(\.canRead), [.full])
    }
}
