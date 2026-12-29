import XCTest
@testable import TasklineCore

final class EditingTests: XCTestCase {
    func testSlashQueryAndFilter() {
        XCTAssertEqual(SlashMenu.query(in: "/h1", cursor: 3)?.query, "h1")
        XCTAssertEqual(SlashMenu.query(in: "oi /ta", cursor: 6)?.start, 3)
        XCTAssertNil(SlashMenu.query(in: "https://x", cursor: 9))
        XCTAssertNil(SlashMenu.query(in: "a/b", cursor: 3))
        XCTAssertNil(SlashMenu.query(in: "```\n/h1", cursor: 7))
        XCTAssertEqual(SlashMenu.filter("h1").map(\.id), ["h1"])
        XCTAssertEqual(SlashMenu.filter("titulo").first?.id, "h1")
        XCTAssertEqual(SlashMenu.filter("código").first?.id, "codigo")
        XCTAssertTrue(SlashMenu.filter("zzz").isEmpty)
    }

    func testSlashBlockGoesToItsOwnLine() {
        let h1 = SlashMenu.filter("h1")[0]
        XCTAssertEqual(SlashMenu.replacement(h1, in: "/h1", start: 0).text, "# ")
        XCTAssertEqual(SlashMenu.replacement(h1, in: "oi /h1", start: 3).text, "\n# ")
        XCTAssertEqual(SlashMenu.replacement(h1, in: "oi\n  /h1", start: 5).text, "# ")
    }

    func testPartsShowMediaInPlaceAndKeepTheFile() {
        let body = "Antes\n\n![foto](assets/a.png)\n\n```mermaid\nA --> B\n```\nDepois"
        let parts = NoteParts.split(body)
        XCTAssertEqual(parts.filter(\.isMedia).count, 2)
        XCTAssertEqual(NoteParts.join(parts), body)
        XCTAssertEqual(parts.last?.line, 7)
        let only = NoteParts.split("![[x.png]]")
        XCTAssertEqual(only.map(\.isVirtual), [true, false, true])
        XCTAssertEqual(NoteParts.join(only), "![[x.png]]")
        XCTAssertEqual(NoteParts.split("```\n![a](b.png)\n```").filter(\.isMedia).count, 0)
        XCTAssertEqual(NoteParts.join(NoteParts.split("")), "")
    }

    func testCompleteTableIsDrawnInPlace() {
        let body = "Antes\n| A | B |\n| --- | --- |\n| 1 | 2 |\nDepois"
        let parts = NoteParts.split(body)
        XCTAssertEqual(parts.filter(\.isMedia).map(\.line), [1])
        XCTAssertEqual(NoteParts.join(parts), body)
        XCTAssertEqual(NoteParts.split("| A |\n| --- |").filter(\.isMedia).count, 0)
    }

    func testImageBlocks() {
        XCTAssertEqual(Markdown.blocks("![a](b.png \"t\")").first?.kind, .image(path: "b.png", alt: "a"))
        XCTAssertEqual(Markdown.blocks("![[d.excalidraw]]").first?.kind, .drawing(path: "d.excalidraw"))
    }

    func testCaptureProjectSuggestion() {
        let home = Project(name: "Casa Nova")
        let projects = [home, Project(name: "Estudos")]
        XCTAssertEqual(QuickCapture.suggestions(for: "pintar #cas", projects: projects).map(\.id), [home.id])
        XCTAssertEqual(QuickCapture.suggestions(for: "pintar #", projects: projects).count, 2)
        XCTAssertTrue(QuickCapture.suggestions(for: "pintar #cas ", projects: projects).isEmpty)
        let done = QuickCapture.complete("pintar #cas", with: home)
        XCTAssertEqual(done, "pintar #CasaNova ")
        XCTAssertEqual(QuickCapture.parse(done, today: Day("2026-01-05"), projects: projects).projectID, home.id)
    }
}
