import XCTest
@testable import TasklineCore

final class CalendarSourcesTests: XCTestCase {
    func testSummaryAddsUpAccountsOfTheSameKind() {
        let text = CalendarSourceKind.summary([(.subscribed, 1), (.iCloud, 3), (.exchange, 2), (.exchange, 1)])
        XCTAssertEqual(text, "Fontes: iCloud (3), Exchange (3), Assinaturas (1)")
    }

    func testMissingExchangeShowsAsZero() {
        XCTAssertEqual(CalendarSourceKind.summary([(.iCloud, 3)]), "Fontes: iCloud (3), Exchange (0)")
        XCTAssertEqual(CalendarSourceKind.summary([]), "Fontes: Exchange (0)")
    }
}
