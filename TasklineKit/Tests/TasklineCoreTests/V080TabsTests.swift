import XCTest
@testable import TasklineCore

/// TL-49 · clique simples navega na mesma aba; TL-50 · "voltar" da página de tarefa.
final class V080TabsTests: XCTestCase {
    func testPlainClickKeepsTheTabCount() {
        var tabs = NoteTabs()
        tabs.navigate(to: "a", from: nil)
        tabs.navigate(to: "b", from: "a")
        XCTAssertEqual(tabs.ids, ["b"])
        tabs.open("c", after: "b")
        XCTAssertEqual(tabs.ids, ["b", "c"])
        // destino já aberto: só vai até ele
        tabs.navigate(to: "b", from: "c")
        XCTAssertEqual(tabs.ids, ["b", "c"])
    }

    func testNavigationStaysInTheGroup() {
        var tabs = NoteTabs(["a", "b"])
        let group = tabs.newGroup(for: "a", name: "Entrega")
        tabs.update(group) { $0.collapsed = true }
        tabs.navigate(to: "z", from: "a")
        XCTAssertEqual(tabs.ids, ["z", "b"])
        XCTAssertEqual(tabs.group(of: "z")?.name, "Entrega")
        XCTAssertEqual(tabs.group(of: "z")?.collapsed, false)
        XCTAssertNil(tabs.group(of: "a"))
    }

    func testBackReturnsAndSkipsWhatNoLongerExists() {
        var tabs = NoteTabs(["a"])
        tabs.navigate(to: "b", from: "a")
        tabs.navigate(to: "c", from: "b")
        XCTAssertEqual(tabs.back(from: "c") { $0 != "b" }, "a")
        XCTAssertEqual(tabs.ids, ["a"])
        XCTAssertNil(tabs.back(from: "a"))
    }

    func testBackToAnOpenTabDoesNotDuplicate() {
        var tabs = NoteTabs(["a"])
        tabs.navigate(to: "task:1", from: "a")
        tabs.open("a", after: "task:1")
        XCTAssertEqual(tabs.back(from: "task:1"), "a")
        XCTAssertEqual(tabs.ids, ["a"])
    }

    func testRenameFollowsTheHistoryAndHistoryIsNotSaved() throws {
        var tabs = NoteTabs(["a"])
        tabs.navigate(to: "b", from: "a")
        tabs.rename("a", "novo")
        var reloaded = try JSONDecoder().decode(NoteTabs.self, from: JSONEncoder().encode(tabs))
        XCTAssertNil(reloaded.back(from: "b"))
        XCTAssertEqual(tabs.back(from: "b"), "novo")
    }
}

/// Arrastar o grupo de abas inteiro.
final class V080GroupDragTests: XCTestCase {
    /// `a` solta, grupo 1 (`b`, `c`), grupo 2 (`d`, `e`), `f` solta.
    private func strip() -> (NoteTabs, String, String) {
        var tabs = NoteTabs(["a", "b", "c", "d", "e", "f"])
        let one = tabs.newGroup(for: "b")
        tabs.add("c", to: one)
        let two = tabs.newGroup(for: "d")
        tabs.add("e", to: two)
        XCTAssertEqual(tabs.ids, ["a", "b", "c", "d", "e", "f"])
        return (tabs, one, two)
    }

    func testDragOntoLooseTabsKeepsTheGroupTogether() {
        var (tabs, one, _) = strip()
        tabs.drop(group: one, on: "a", rightHalf: false)
        XCTAssertEqual(tabs.ids, ["b", "c", "a", "d", "e", "f"])
        tabs.drop(group: one, on: "f", rightHalf: true)
        XCTAssertEqual(tabs.ids, ["a", "d", "e", "f", "b", "c"])
        XCTAssertEqual(tabs.group(of: "b")?.id, one)
        XCTAssertEqual(tabs.group(of: "c")?.id, one)
        XCTAssertNil(tabs.group(of: "f"))
    }

    func testGroupsNeverNest() {
        var (tabs, one, two) = strip()
        // solto no meio do outro grupo: passa para o outro lado dele, sem entrar
        tabs.drop(group: one, on: "d", rightHalf: false)
        XCTAssertEqual(tabs.ids, ["a", "d", "e", "b", "c", "f"])
        tabs.drop(group: one, on: "e", rightHalf: true)
        XCTAssertEqual(tabs.ids, ["a", "b", "c", "d", "e", "f"])
        XCTAssertEqual(tabs.group(of: "d")?.id, two)
        XCTAssertEqual(tabs.group(of: "b")?.id, one)
    }

    func testDroppingOnItselfChangesNothing() {
        var (tabs, one, _) = strip()
        let before = tabs
        tabs.drop(group: one, on: "c", rightHalf: true)
        tabs.drop(group: "nao-existe", on: "a", rightHalf: true)
        XCTAssertEqual(tabs, before)
    }

    func testMenuMovesTheGroupOneSegment() {
        var (tabs, one, two) = strip()
        tabs.shiftGroup(one, by: -1)
        XCTAssertEqual(tabs.ids, ["b", "c", "a", "d", "e", "f"])
        XCTAssertFalse(tabs.canShiftGroup(one, by: -1))
        tabs.shiftGroup(one, by: 1)
        tabs.shiftGroup(one, by: 1)
        XCTAssertEqual(tabs.ids, ["a", "d", "e", "b", "c", "f"])
        XCTAssertTrue(tabs.canShiftGroup(two, by: 1))
    }

    func testDragPayloadIsNotMistakenForATab() {
        XCTAssertEqual(NoteTabs.draggedGroup(NoteTabs.dragPayload(group: "x")), "x")
        XCTAssertNil(NoteTabs.draggedGroup("projects/kuroe/grupo.md"))
        XCTAssertNil(NoteTabs.draggedGroup("task:1"))
    }
}
