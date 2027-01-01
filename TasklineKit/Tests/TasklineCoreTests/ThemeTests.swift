import XCTest
@testable import TasklineCore

final class ThemeTests: XCTestCase {
    func testNineteenThemesWithUniqueIDs() {
        XCTAssertEqual(ThemeCatalog.all.count, 19)
        XCTAssertEqual(Set(ThemeCatalog.all.map(\.id)).count, 19)
        XCTAssertEqual(ThemeCatalog.theme("nope").id, ThemeCatalog.fallbackID)
    }

    func testTextAndStatusKeepAAInEveryTheme() {
        for theme in ThemeCatalog.all {
            for (mode, p) in [("dark", theme.dark), ("light", theme.light)] {
                let label = "\(theme.id) \(mode)"
                for base in [p.bg, p.side, p.s1] {
                    XCTAssertGreaterThanOrEqual(RGBA.contrast(RGBA(p.tx), RGBA(base)), 4.5, label + " tx")
                    XCTAssertGreaterThanOrEqual(RGBA.contrast(RGBA(p.tx2), RGBA(base)), 4.5, label + " tx2")
                }
                XCTAssertGreaterThanOrEqual(RGBA.contrast(RGBA(p.onAcc), RGBA(p.acc)), 4.5, label + " onAcc")
                for (name, color) in [("ok", p.ok), ("warn", p.warn), ("bad", p.bad), ("info", p.info), ("ai", p.ai), ("accText", p.accText)] {
                    XCTAssertGreaterThanOrEqual(RGBA.contrast(p.status(color), RGBA(p.s1)), 4.5, label + " " + name)
                }
                // marca-texto: o texto continua legível por cima
                for hl in [p.hlA, p.hlW, p.hlP, p.hlN] {
                    XCTAssertGreaterThanOrEqual(RGBA.contrast(RGBA(p.tx), RGBA(hl).over(RGBA(p.s1))), 4.5, label + " hl")
                }
            }
        }
    }
}
