import XCTest
@testable import TasklineCore

final class V060AssistTests: XCTestCase {
    func testBarTitleSingularAndPlural() {
        XCTAssertEqual(LineTasks.barTitle(1), "Virar tarefa")
        XCTAssertEqual(LineTasks.barTitle(3), "Transformar em tarefas (3)")
    }

    func testWrapWithoutSelectionPutsCursorInsideAndUndoes() {
        let on = TextFormat.wrap("um ", NSRange(location: 3, length: 0), open: "**", close: "**")
        XCTAssertEqual(on.text, "****")
        XCTAssertEqual(on.selection, NSRange(location: 5, length: 0))
        let off = TextFormat.wrap("um ****", NSRange(location: 5, length: 0), open: "**", close: "**")
        XCTAssertEqual(off.range, NSRange(location: 3, length: 4))
        XCTAssertEqual(off.text, "")
    }

    func testStrikeHidesMarksAndStrikesContent() {
        let spans = MarkdownStyle.spans("um ~~dois~~ três")
        XCTAssertTrue(spans.contains { $0.kind == .strike && $0.range == NSRange(location: 5, length: 4) })
        XCTAssertEqual(spans.filter { $0.kind == .marker }.map(\.range),
                       [NSRange(location: 3, length: 2), NSRange(location: 9, length: 2)])
    }

    private func doc(_ id: String, _ title: String) -> StudioDoc {
        var meta = Frontmatter()
        meta["title"] = .text(title)
        return StudioDoc(id: id, meta: meta, body: "")
    }

    func testLinkQueryOnlyWhileOpen() {
        XCTAssertEqual(LinkSuggest.query(in: "Veja [[dep", cursor: 10)?.query, "dep")
        XCTAssertEqual(LinkSuggest.query(in: "Veja [[dep", cursor: 10)?.start, 5)
        XCTAssertNil(LinkSuggest.query(in: "Veja [[dep]] ", cursor: 13))
        XCTAssertNil(LinkSuggest.query(in: "```\n[[a", cursor: 7))
    }

    func testPrivateGoesLastInSharedNoteAndNeverInDemo() {
        let docs = [doc("human/deploy.md", "Deploy secreto"), doc("projects/kuroe/deps.md", "Dependências"),
                    doc("projects/kuroe/atual.md", "Atual")]
        let items = LinkSuggest.items("dep", docs: docs, projects: [], tasks: [], current: "projects/kuroe/atual.md", demo: false)
        XCTAssertEqual(items.map(\.title), ["Dependências", "Deploy secreto", "dep"])
        XCTAssertEqual(items[1].detail, "privada")
        XCTAssertEqual(items.last?.kind, .create)
        let demo = LinkSuggest.items("dep", docs: docs, projects: [], tasks: [], current: "projects/kuroe/atual.md", demo: true)
        XCTAssertFalse(demo.contains { $0.isPrivate })
    }

    func testDuplicateTitleShowsPathAndLimitHolds() {
        let docs = [doc("projects/a/plano.md", "Plano"), doc("projects/b/plano.md", "Plano")]
        let items = LinkSuggest.items("pla", docs: docs, projects: [], tasks: (1...20).map { "Plano \($0)" },
                                      current: "x", demo: false, limit: 4)
        XCTAssertEqual(items.count, 4)
        XCTAssertEqual(items[0].detail, "projects/a/plano")
        XCTAssertEqual(items[0].insert, "[[projects/a/plano]]")
    }

    func testWrapTogglesAndKeepsMarkers() {
        let on = TextFormat.wrap("um dois", NSRange(location: 3, length: 4), open: "**", close: "**")
        XCTAssertEqual(on.text, "**dois**")
        XCTAssertEqual(on.selection, NSRange(location: 5, length: 4))
        let off = TextFormat.wrap("um **dois**", NSRange(location: 5, length: 4), open: "**", close: "**")
        XCTAssertEqual(off.text, "dois")
        XCTAssertEqual(off.range, NSRange(location: 3, length: 8))
        let many = TextFormat.wrap("- a\n- b", NSRange(location: 0, length: 7), open: "~~", close: "~~")
        XCTAssertEqual(many.text, "- ~~a~~\n- ~~b~~")
    }

    func testLineStyles() {
        XCTAssertEqual(TextFormat.lines("- a\nb", NSRange(location: 0, length: 5), style: .check).text, "- [ ] a\n- [ ] b")
        XCTAssertEqual(TextFormat.lines("## t", NSRange(location: 1, length: 0), style: .paragraph).text, "t")
    }

    func testEligibleLines() {
        let text = "- [ ] a\n- [ ] [[task:x]] b\ntexto\n- [ ] \n- [x] c"
        XCTAssertEqual(LineTasks.eligible(text, NSRange(location: 0, length: (text as NSString).length)), [0, 4])
        XCTAssertEqual(LineTasks.eligible(text, NSRange(location: 0, length: 8)), [0])
    }

    func testCaretSurvivesPromotion() {
        let old = "- [ ] a\nfim", new = "- [ ] [[task:a-1]] a\nfim"
        XCTAssertEqual(Caret.moved((old as NSString).length, from: old, to: new), (new as NSString).length)
        XCTAssertEqual(Caret.moved(2, from: old, to: new), 2)
        XCTAssertEqual(Markdown.demote(new, slug: "a-1"), old)
    }

    func testBlankLineNextToImageIsHiddenButKept() {
        let body = "antes\n\n![](assets/a.png)\n\ndepois"
        var parts = NoteParts.split(body)
        XCTAssertEqual(NoteParts.trimmed(parts, 0).text, "antes")
        XCTAssertEqual(NoteParts.trimmed(parts, 2).text, "depois")
        let blank = NoteParts.trimmed(parts, 0)
        parts[0].text = blank.before + "antes!" + blank.after
        XCTAssertEqual(NoteParts.join(parts), "antes!\n\n![](assets/a.png)\n\ndepois")
    }

    func testReturnShortcutIsFreeAndRemappable() {
        var map = ShortcutMap()
        XCTAssertNil(map.problem(ShortcutAction.promoteTask.standard, for: .promoteTask))
        XCTAssertEqual(map.combo(.promoteTask).display, "⌘⇧↵")
        XCTAssertNil(map.set(KeyCombo("j"), for: .promoteTask))
        XCTAssertNil(map.reset(.promoteTask))
    }
}
