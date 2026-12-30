import XCTest
@testable import TasklineCore

final class V060OrganizeTests: XCTestCase {
    func testColorsByTagNameAndByPropertyOption() {
        var colors = PropertyColors()
        XCTAssertNil(colors.color("tags", "mac"))
        XCTAssertEqual(colors.color("status", "Em revisão"), "peach")
        colors.set("coral", "tags", "mac")
        colors.set(nil, "status", "Em revisão")
        XCTAssertEqual(colors.color("tags", "mac"), "coral")
        XCTAssertNil(colors.color("status", "Em revisão"))
        XCTAssertNil(colors.color("fase", "mac"))
        XCTAssertNil(PropertyColors(["tag:x": "#ff0000"]).color("tags", "x"))
    }

    func testReorderKeepsUnknownFieldsInTheFile() {
        let source = "---\ntitle: A\ntags: [x]\nminha: coisa\nstatus: Rascunho\n---\n\nTexto"
        var doc = StudioDoc(path: "projects/k/a.md", source: source)
        let shown = PropertyNames.visible(type: "note", keys: doc.meta.keys, hidden: [])
        XCTAssertEqual(shown, ["type", "tags", "minha", "status", "project", "scope"])
        let next = PropertyNames.moved(shown, "status", to: "tags")
        XCTAssertEqual(next, ["type", "status", "tags", "minha", "project", "scope"])
        doc.meta.reorder(next)
        XCTAssertEqual(doc.meta.keys, ["status", "tags", "minha", "title"])
        XCTAssertEqual(doc.meta.text("minha"), "coisa")
        XCTAssertEqual(doc.body, "Texto")
    }

    func testAssigneeRoundTripsThroughTheTaskFile() throws {
        var task = TaskItem(title: "Revisar")
        task.assignee = Assignee.me
        let text = TaskFile.render(task, checklist: [], links: [], projects: [])
        XCTAssertTrue(text.contains("assignee: \"eu\""))
        XCTAssertEqual(TaskFile.parse(text, projects: [])?.task.assignee, "eu")
        var cleared = task
        cleared.assignee = nil
        XCTAssertEqual(cleared.changes(from: task)["assignee"], .null)
        XCTAssertNil(Assignee.stored("  "))
        XCTAssertEqual(Assignee.stored("EU"), "eu")
        XCTAssertEqual(Assignee.title("eu"), "Eu")
    }

    func testFiltersAndGroups() {
        func doc(_ name: String, _ head: String) -> StudioDoc {
            StudioDoc(path: "projects/k/\(name).md", source: "---\n\(head)\n---\n\nx")
        }
        let docs = [doc("a", "status: Rascunho\ntags: [mac, ci]"), doc("b", "tags: [ios]\nvisibility: private"),
                    doc("c", "status: Concluído\nassignee: eu\nfavorite: true")]
        var prefs = CollectionPrefs()
        XCTAssertEqual(docs.filter { prefs.matches(ItemFacts($0)) }.count, 3)
        prefs.toggle(.tag, "mac")
        prefs.toggle(.tag, "ios")
        XCTAssertEqual(docs.filter { prefs.matches(ItemFacts($0)) }.map(\.stem), ["a", "b"])
        prefs.toggle(.visibility, "Compartilhada")
        XCTAssertEqual(docs.filter { prefs.matches(ItemFacts($0)) }.map(\.stem), ["a"])
        XCTAssertEqual(prefs.count, 3)
        prefs.filters = [:]
        prefs.group = .status
        XCTAssertEqual(prefs.sections(docs, facts: ItemFacts.init).map(\.title), ["Rascunho", "Concluído", "Sem status"])
        prefs.group = .completion
        XCTAssertEqual(prefs.sections(docs, facts: ItemFacts.init).map(\.title), ["Abertas", "Concluídas"])
        XCTAssertTrue(docs[2].isFavorite)
        let data = try! JSONEncoder().encode(prefs)
        XCTAssertEqual(try! JSONDecoder().decode(CollectionPrefs.self, from: data), prefs)
    }
}
