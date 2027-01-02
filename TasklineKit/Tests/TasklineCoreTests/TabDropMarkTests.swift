import XCTest
@testable import TasklineCore

/// TL-78: o marcador mostrado durante o arraste é exatamente onde a aba cai.
final class TabDropMarkTests: XCTestCase {
    private func open(_ ids: [String]) -> NoteTabs {
        var tabs = NoteTabs()
        for id in ids { tabs.open(id, after: tabs.ids.last) }
        return tabs
    }

    func testEdgesReorderAndMiddleGroups() {
        var tabs = open(["a", "b", "c"])
        XCTAssertEqual(tabs.dropMark(of: "c", over: "a", x: 5, width: 100), .init("a", .before))
        XCTAssertEqual(tabs.dropMark(of: "c", over: "a", x: 95, width: 100), .init("a", .after))
        XCTAssertEqual(tabs.dropMark(of: "c", over: "a", x: 50, width: 100), .init("a", .join))
        tabs.drop("c", at: .init("a", .after))
        XCTAssertEqual(tabs.ids, ["a", "c", "b"])
    }

    func testNothingToMarkOnItselfOrUnknown() {
        let tabs = open(["a", "b"])
        XCTAssertNil(tabs.dropMark(of: "a", over: "a", x: 5, width: 100))
        XCTAssertNil(tabs.dropMark(of: "projects/x.md", over: "a", x: 5, width: 100))
    }

    func testGroupMarkSitsOutsideTheOtherGroup() {
        var tabs = open(["a", "b", "c", "d"])
        let first = tabs.newGroup(for: "a")
        tabs.add("b", to: first)
        let second = tabs.newGroup(for: "c")
        tabs.add("d", to: second)
        XCTAssertNil(tabs.dropMark(of: NoteTabs.dragPayload(group: first), over: "b", x: 5, width: 100))
        let mark = tabs.dropMark(of: NoteTabs.dragPayload(group: first), over: "c", x: 5, width: 100)
        XCTAssertEqual(mark, .init("d", .after))
        tabs.drop(NoteTabs.dragPayload(group: first), at: mark!)
        XCTAssertEqual(tabs.ids, ["c", "d", "a", "b"])
    }
}
