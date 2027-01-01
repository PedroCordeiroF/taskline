import XCTest
@testable import TasklineCore

final class V080ThemeTests: XCTestCase {
    func testOrderByColor() {
        XCTAssertEqual(ThemeCatalog.all.map(\.name), [
            "Electric Blue", "Aura", "Dracula", "Catppuccin", "Punch & Plum", "Rosé Pine", "Berry Slate", "Gruvbox",
            "Vesper++", "Kintsugi", "Volt", "Moonstone", "Nord", "Sea Glass", "Brick & Steel", "Solarized",
            "Kanagawa", "Night Owl", "Sumi"])
    }

    func testRetiredThemesMigrate() {
        XCTAssertEqual(ThemeCatalog.theme("monokai").id, "gruvbox")
        XCTAssertEqual(ThemeCatalog.theme("amberink").id, "kintsugi")
        XCTAssertEqual(ThemeCatalog.theme("deepnavy").id, "nightowl")
        XCTAssertEqual(ThemeCatalog.theme("voltgraphite").id, "lime")
        XCTAssertEqual(ThemeCatalog.canonical(nil), ThemeCatalog.fallbackID)
        XCTAssertTrue(ThemeCatalog.theme("sumi").underlinesLinks)
        XCTAssertFalse(ThemeCatalog.theme("blue").underlinesLinks)
    }

    func testSearchIgnoresCaseAndAccent() {
        XCTAssertEqual(ThemeCatalog.search("au").first?.id, "aura")
        XCTAssertEqual(ThemeCatalog.search("ROSE").first?.id, "rosepine")
        XCTAssertEqual(ThemeCatalog.search("owl").first?.id, "nightowl")
        XCTAssertTrue(ThemeCatalog.search("xyz").isEmpty)
    }

    func testPaletteFindsThemesAndCommands() {
        func results(_ query: String) -> [PaletteItem] { Palette.results(query, docs: [], tasks: [], projects: []) }
        XCTAssertTrue(results("gruv").contains { $0.action == .theme("gruvbox") })
        XCTAssertTrue(results("/gruv").contains { $0.action == .theme("gruvbox") })
        XCTAssertTrue(results("tema do").contains { $0.action == .command("themes") })
        XCTAssertTrue(results("vidro").contains { $0.action == .command("surface") })
        let start = results("").map(\.title)
        XCTAssertTrue(start.contains("Tema do Kuroe"))
        XCTAssertTrue(start.contains("Alternar Vidro e Sólido"))
    }
}
