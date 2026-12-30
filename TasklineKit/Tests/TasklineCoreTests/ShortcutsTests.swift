import XCTest
@testable import TasklineCore

final class ShortcutsTests: XCTestCase {
    func testDefaultsAreUniqueAndAccepted() {
        let map = ShortcutMap()
        XCTAssertEqual(map.combo(.toggleSidebar).display, "⌘S")
        XCTAssertEqual(map.combo(.toggleScheme).display, "⌘⇧L")
        for action in ShortcutAction.allCases {
            XCTAssertNil(map.problem(action.standard, for: action), action.title)
        }
    }

    func testRemapPersistsAndRestores() {
        var map = ShortcutMap()
        XCTAssertNil(map.set(KeyCombo("B"), for: .toggleSidebar))
        XCTAssertEqual(ShortcutMap(stored: map.stored).combo(.toggleSidebar).display, "⌘B")
        XCTAssertNil(map.reset(.toggleSidebar))
        XCTAssertEqual(map.stored, "")
        XCTAssertTrue(map.isStandard)
    }

    func testConflictReservedAndMissingModifier() {
        var map = ShortcutMap()
        XCTAssertEqual(map.set(KeyCombo("k"), for: .toggleSidebar), .taken(.palette))
        XCTAssertEqual(map.set(KeyCombo("c"), for: .toggleSidebar), .reserved)
        XCTAssertEqual(map.set(KeyCombo("j", command: false, option: true), for: .toggleSidebar), .needsModifier)
        XCTAssertEqual(map.set(KeyCombo(" "), for: .toggleSidebar), .reserved)
        XCTAssertEqual(map.combo(.toggleSidebar), ShortcutAction.toggleSidebar.standard)
    }

    func testRestoringOneDoesNotStealATakenKey() {
        var map = ShortcutMap()
        XCTAssertNil(map.set(KeyCombo("j"), for: .palette))
        XCTAssertNil(map.set(KeyCombo("k"), for: .toggleSidebar))
        XCTAssertEqual(map.reset(.palette), .taken(.toggleSidebar))
        map.resetAll()
        XCTAssertEqual(map.combo(.palette).display, "⌘K")
    }

    func testBrokenStorageFallsBackToDefaults() {
        XCTAssertTrue(ShortcutMap(stored: "lixo").isStandard)
    }

    func testPaletteShowsTheChosenShortcut() {
        var map = ShortcutMap()
        map.set(KeyCombo("j", control: true), for: .newTask)
        let item = Palette.results(">nova tarefa", docs: [], tasks: [], projects: [], shortcuts: map).first
        XCTAssertEqual(item?.detail, "⌃⌘J")
    }
}
