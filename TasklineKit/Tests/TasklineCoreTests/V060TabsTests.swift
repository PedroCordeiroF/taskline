import XCTest
@testable import TasklineCore

final class V060TabsTests: XCTestCase {
    func testTargetsKeepNotesTasksAndProjectsApart() {
        let task = UUID()
        XCTAssertEqual(TabTarget("projects/kuroe/notes/a.md"), .note("projects/kuroe/notes/a.md"))
        XCTAssertEqual(TabTarget(TabTarget.task(task).id), .task(task))
        XCTAssertEqual(TabTarget("pasta:projects/kuroe"), .folder("projects/kuroe"))
    }

    func testGroupStaysTogetherAndEmptyGroupsGo() {
        var tabs = NoteTabs(["a", "b", "c", "d"])
        tabs.join("d", with: "a")
        XCTAssertEqual(tabs.ids, ["a", "d", "b", "c"])
        XCTAssertEqual(tabs.group(of: "a"), tabs.group(of: "d"))
        XCTAssertEqual(tabs.segments.map(\.ids), [["a", "d"], ["b"], ["c"]])
        // nova aba aberta de dentro do grupo nasce depois dele, solta
        tabs.open("e", after: "a")
        XCTAssertEqual(tabs.ids, ["a", "d", "e", "b", "c"])
        XCTAssertNil(tabs.group(of: "e"))
        tabs.close("a")
        tabs.close("d")
        XCTAssertTrue(tabs.groups.isEmpty)
    }

    func testDragReordersAndAdoptsTargetGroup() {
        var tabs = NoteTabs(["a", "b", "c"])
        tabs.move("c", next: "a", after: false)
        XCTAssertEqual(tabs.ids, ["c", "a", "b"])
        tabs.join("a", with: "b")
        tabs.move("c", next: "b", after: true)
        XCTAssertNotNil(tabs.group(of: "c"))
        tabs.ungroup("b")
        XCTAssertEqual(tabs.ids, ["c", "a", "b"])
        XCTAssertNil(tabs.group(of: "b"))
    }

    func testDefaultGroupNameDoesNotRepeatAfterDissolve() {
        var tabs = NoteTabs(["a", "b", "c"])
        let first = tabs.newGroup(for: "a")
        tabs.newGroup(for: "b")
        tabs.dissolve(first)
        tabs.newGroup(for: "c")
        XCTAssertEqual(tabs.groups.map(\.name), ["Grupo 2", "Grupo 3"])
    }

    func testCollapsedGroupReopensAndSurvivesSaving() throws {
        var tabs = NoteTabs(["a", "b"])
        let group = tabs.newGroup(for: "a", name: "Entrega")
        tabs.update(group) { $0.collapsed = true }
        let back = try JSONDecoder().decode(NoteTabs.self, from: JSONEncoder().encode(tabs))
        XCTAssertEqual(back, tabs)
        tabs.open("a")
        XCTAssertEqual(tabs.group(of: "a")?.collapsed, false)
        tabs.rename("a", "z")
        XCTAssertEqual(tabs.group(of: "z")?.name, "Entrega")
    }
}
