import XCTest
@testable import TasklineCore

/// v0.7.3: os atalhos por linha têm de dar o mesmo que a leitura da nota inteira.
final class V073CostTests: XCTestCase {
    let text = "- [ ] um\n```swift\n- [ ] exemplo\n[[x\n```\n  - [ ] dois [[No"

    func testEligibleIgnoresCodeAndKeepsLineNumbers() {
        let all = NSRange(location: 0, length: (text as NSString).length)
        XCTAssertEqual(LineTasks.eligible(text, all), [0, 5])
        XCTAssertEqual(LineTasks.eligible(text, NSRange(location: all.length, length: 0)), [5])
        let inside = (text as NSString).range(of: "exemplo")
        XCTAssertEqual(LineTasks.eligible(text, inside), [])
    }

    func testSuggestionsRespectFences() {
        XCTAssertEqual(LinkSuggest.query(in: text, cursor: (text as NSString).length)?.query, "No")
        let inside = NSMaxRange((text as NSString).range(of: "[[x"))
        XCTAssertNil(LinkSuggest.query(in: text, cursor: inside))
        XCTAssertNotNil(SlashMenu.query(in: "a\n/ta", cursor: 5))
        XCTAssertNil(SlashMenu.query(in: "```\n/ta", cursor: 7))
    }

    func testMemoFollowsTheText() {
        let long = String(repeating: "texto [[A]]\n", count: 80)
        XCTAssertEqual(Markdown.links(long).count, 80)
        XCTAssertEqual(Markdown.links(long + "[[B]]").count, 81)
        XCTAssertEqual(Markdown.links(long).count, 80)
        XCTAssertEqual(Markdown.blocks(long + "- [ ] z").count, 81)
        XCTAssertEqual(NoteParts.split(long).count, 1)
    }
}
