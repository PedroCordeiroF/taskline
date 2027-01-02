import XCTest
@testable import TasklineCore

final class Acabamento091Tests: XCTestCase {
    func testErasedReviewNoteDoesNotComeBack() throws {
        let vault = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent("rev-" + UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: vault.root) }
        let store = FileStore(vault)
        let day = Day("2027-01-02")

        var snapshot = store.load()
        var old = snapshot
        snapshot.apply(.closeDay(date: day, note: "texto da revisão"))
        try store.commit(from: old, to: snapshot)
        XCTAssertEqual(store.load().reviews.first?.note, "texto da revisão")

        old = store.load()
        snapshot = old
        snapshot.apply(.closeDay(date: day, note: ""))
        try store.commit(from: old, to: snapshot)
        XCTAssertEqual(store.load().reviews.first?.note, "")
    }

    func testTitleOfWindowsFileHasNoCarriageReturn() {
        XCTAssertEqual(StudioDoc(path: "projects/a.md", source: "# Plano\r\n\r\ntexto\r\n").title, "Plano")
        XCTAssertEqual(StudioDoc(path: "projects/b.md", source: "texto\r\n# Depois\r\n").title, "Depois")
    }

    /// `AppModel` mora nos apps, fora do pacote: confere no fonte.
    func testOpeningAnotherFolderForgetsTheFileMark() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for path in ["TasklineMac/Sources/TasklineMac/AppModel.swift", "TasklineIOS/Sources/AppModel.swift"] {
            let source = try String(contentsOf: repo.appendingPathComponent(path), encoding: .utf8)
            let body = try XCTUnwrap(source.components(separatedBy: "func openLibrary()").last)
            XCTAssertTrue(body.prefix(200).contains("filesMark = nil"), path)
        }
    }
}
