import XCTest
@testable import TasklineCore

final class V070EditorTests: XCTestCase {
    func testTaskButtonSitsAfterTheTextOrShrinks() {
        let full = LineTasks.buttonPlace(textEnd: 100, width: 600, button: 120)
        XCTAssertEqual(full.x, 112)
        XCTAssertFalse(full.compact)
        let tight = LineTasks.buttonPlace(textEnd: 560, width: 600, button: 120)
        XCTAssertTrue(tight.compact)
        XCTAssertLessThanOrEqual(tight.x + LineTasks.compactButton, 600)
    }

    func testMoveIsOffAtTheEnds() {
        let tabs = NoteTabs(["a", "b"])
        XCTAssertFalse(tabs.canShift("a", by: -1))
        XCTAssertTrue(tabs.canShift("a", by: 1))
        XCTAssertFalse(tabs.canShift("b", by: 1))
    }

    func testArrowFindsTheNearestBlockInTheSameColumn() {
        let from = CGRect(x: 0, y: 0, width: 300, height: 40)
        let others = [CGRect(x: 0, y: 500, width: 300, height: 40),
                      CGRect(x: 0, y: 200, width: 300, height: 40),
                      CGRect(x: 400, y: 60, width: 100, height: 40)]
        XCTAssertEqual(EditorNeighbor.pick(from: from, among: others, down: true), 1)
        XCTAssertNil(EditorNeighbor.pick(from: from, among: others, down: false))
        XCTAssertEqual(EditorNeighbor.pick(from: others[0], among: [from, others[1]], down: false), 1)
    }

    func testLinkFollowedFromAGroupStaysInIt() {
        var tabs = NoteTabs(["a", "b", "c"])
        tabs.newGroup(for: "a")
        tabs.open("d", after: "a", inGroup: true)
        XCTAssertEqual(tabs.group(of: "d")?.id, tabs.group(of: "a")?.id)
        XCTAssertEqual(tabs.ids, ["a", "d", "b", "c"])
        tabs.open("e", after: "a")
        XCTAssertNil(tabs.group(of: "e"))
        XCTAssertEqual(tabs.ids, ["a", "d", "e", "b", "c"])
    }

    func testShiftMovesInsideLeavesTheGroupAndJumpsOverOne() {
        var tabs = NoteTabs(["a", "b", "c"])
        let group = tabs.newGroup(for: "a")
        tabs.add("b", to: group)
        tabs.shift("a", by: 1)
        XCTAssertEqual(tabs.ids, ["b", "a", "c"])
        tabs.shift("a", by: 1)
        XCTAssertEqual(tabs.ids, ["b", "a", "c"])
        XCTAssertNil(tabs.group(of: "a"))
        tabs.shift("a", by: -1)
        XCTAssertEqual(tabs.ids, ["a", "b", "c"])
        tabs.shift("a", by: -1)
        XCTAssertEqual(tabs.ids, ["a", "b", "c"])
    }

    func testAskedGroupNameAndHighNumbersDoNotCollide() {
        var tabs = NoteTabs(["a", "b"])
        tabs.newGroup(for: "a", name: "Release")
        tabs.newGroup(for: "b", name: "Release")
        XCTAssertEqual(tabs.groups.map(\.name), ["Release", "Release 2"])
        XCTAssertEqual(HabitMatch.words("vitamina quinze"), HabitMatch.words("Vitamina 15"))
    }

    func testPlacesKeepOnlyTheLatestNotes() {
        var places = NotePlaces()
        for i in 0...NotePlaces.limit { places["\(i)"] = NotePlace(offset: Double(i)) }
        XCTAssertNil(places["0"])
        XCTAssertEqual(places["\(NotePlaces.limit)"]?.offset, Double(NotePlaces.limit))
    }
}
