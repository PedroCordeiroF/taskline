import XCTest
@testable import TasklineCore

/// v0.8.2: os atalhos de carregamento têm de dar o mesmo que a leitura completa.
final class V082CostTests: XCTestCase {
    private func doc(_ id: String, _ body: String) -> StudioDoc { StudioDoc(id: id, meta: Frontmatter(), body: body) }

    func testFolderIndexMatchesScanningEveryNote() {
        let docs = [doc("mine/a.md", "a"), doc("projects/alfa/b.md", "b"), doc("projects/alfa/sub/c.md", "c")]
        let tree = FolderIndex(docs: docs, folders: ["projects/vazio"])
        for path in Set(docs.map(\.directory)) {
            XCTAssertEqual(tree.docs(at: path), docs.filter { $0.directory == path })
        }
        XCTAssertEqual(Set(tree.folders(at: "projects")), ["projects/alfa", "projects/vazio"])
        XCTAssertEqual(tree.folders(at: "projects/alfa"), ["projects/alfa/sub"])
        XCTAssertEqual(tree.count(.projects), 2)
        XCTAssertTrue(tree.directories.contains("projects/vazio"))
        XCTAssertEqual(tree.directories, tree.directories.sorted())
    }

    func testLinkShortcutsFollowTheText() {
        XCTAssertEqual(Markdown.links("sem ligação"), [])
        XCTAssertEqual(Markdown.links("um\n[[A]]\n```\n[[B]]\n```\ndois [[C|apelido]]"), ["A", "C|apelido"])
        XCTAssertEqual(Markdown.links("um\n[[A]]"), ["A"])
        XCTAssertEqual(Markdown.links("um\n[[A]] e [[D]]"), ["A", "D"])
        XCTAssertEqual(Markdown.segments("texto puro").count, 1)
        XCTAssertEqual(Markdown.segments("").count, 0)
    }

    func testSearchMatchesWordsAcrossTitleAndBody() {
        let docs = [doc("mine/a.md", "# Reunião\n\ncombinado o **orçamento**"), doc("mine/b.md", "# Outra\n\nnada")]
        let found = Palette.results("reuniao orcamento", docs: docs, tasks: [], projects: [])
        XCTAssertTrue(String(describing: found).contains("mine/a.md"))
        XCTAssertFalse(String(describing: found).contains("mine/b.md"))
    }
}
