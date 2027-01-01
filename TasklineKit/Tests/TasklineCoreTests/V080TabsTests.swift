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
