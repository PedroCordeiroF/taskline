import XCTest

/// O tema é lido no desenho: sem `Themed()`, a tela fica com as cores antigas na troca.
/// E `.id(studio.stamp)` recria a árvore e perde a rolagem (TL-85).
final class ThemeRedrawTests: XCTestCase {
    private var sources: [URL] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return ["TasklineKit/Sources", "TasklineMac/Sources", "TasklineIOS/Sources"].flatMap { folder in
            (FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil)?
                .allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        }
    }

    func testEveryViewRedrawsOnThemeChange() throws {
        let declaration = try NSRegularExpression(
            pattern: #"\bstruct \w+(<.*>)?\s*:.*(?<![\w.])(View|ViewModifier|NSViewRepresentable|UIViewRepresentable)\b.*\{"#)
        var found = 0
        for file in sources {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (index, line) in lines.enumerated()
            where declaration.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                found += 1
                let next = index + 1 < lines.count ? lines[index + 1] : ""
                XCTAssertTrue((line + next).contains("var themed = Themed()"),
                              "\(file.lastPathComponent):\(index + 1) sem `var themed = Themed()`")
            }
        }
        XCTAssertGreaterThan(found, 150)
    }

    func testThemeNeverRebuildsTheTree() throws {
        for file in sources {
            let text = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(text.contains(".id(studio.stamp"), file.lastPathComponent)
        }
    }
}
