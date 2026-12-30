import XCTest
@testable import TasklineCore

/// TL-30: imagens seguem a nota sem nada sair de `human/` sem OK.
final class NoteImagesTests: XCTestCase {
    private var vault: Vault!

    override func setUp() {
        vault = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: vault.root) }

    private func image(_ path: String, _ text: String = "png") throws {
        let url = vault.root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: vault.root.appendingPathComponent(path).path)
    }

    private func body(_ path: String) -> String { vault.read(path)!.body }

    private func shows(_ note: String) -> Bool {
        let references = NoteAssets.references(in: body(note))
        return !references.isEmpty && references.allSatisfy { vault.image($0.path, from: note) != nil }
    }

    func testReferences() {
        let text = """
        ![a](assets/a.png) e ![[b.jpg|300]] e [ver](<assets/com espaço.png>)
        ![c](assets/c%20d.png "título") ![x (1)](assets/x (1).png)
        ![web](https://exemplo.com/w.png) [doc](nota.md)
        ```
        ![codigo](assets/z.png)
        ```
        """
        XCTAssertEqual(NoteAssets.references(in: text).map(\.path),
                       ["assets/a.png", "b.jpg", "assets/com espaço.png", "assets/c%20d.png", "assets/x (1).png"])
        XCTAssertEqual(NoteAssets.references(in: text, skippingCode: false).count, 6)
    }

    func testSharedToSharedKeepsSingleFile() throws {
        try image("assets/a.png")
        try vault.write("projects/um/n.md", "![](assets/a.png)\n![[a.png]]\n")
        let new = try vault.move("projects/um/n.md", to: "projects/dois/sub")
        XCTAssertEqual(body(new), "![](assets/a.png)\n![[a.png]]\n")
        XCTAssertTrue(shows(new))
        XCTAssertFalse(exists("human/assets/a.png"))
    }

    func testRelativeLinkSurvivesDepthChange() throws {
        try image("assets/a.png")
        try vault.write("projects/um/n.md", "![](../../assets/a.png)\n")
        let new = try vault.move("projects/um/n.md", to: "projects/um/sub")
        XCTAssertEqual(body(new), "![](assets/a.png)\n")
    }

    func testPrivateToSharedIsBlockedWithoutConfirmation() throws {
        try image("human/assets/a.png")
        try vault.write("human/ideias.md", "![](assets/a.png)\n")
        XCTAssertEqual(vault.privateImages(of: "human/ideias.md", movingTo: "projects/kuroe").map(\.name), ["a.png"])
        let new = try vault.move("human/ideias.md", to: "projects/kuroe")
        XCTAssertTrue(exists("human/assets/a.png"))
        XCTAssertFalse(exists("assets/a.png"))
        XCTAssertNil(vault.image("assets/a.png", from: new))
    }

    func testPrivateToSharedWithConfirmationMoves() throws {
        try image("human/assets/a.png")
        try vault.write("human/diario/d.md", "![](../assets/a.png)\n![[a.png]]\n")
        let new = try vault.move("human/diario/d.md", to: "projects/kuroe", includingPrivateImages: true)
        XCTAssertEqual(body(new), "![](assets/a.png)\n![[assets/a.png]]\n")
        XCTAssertTrue(shows(new))
        XCTAssertFalse(exists("human/assets/a.png"))
    }

    func testImageUsedByTwoPrivateNotesIsCopied() throws {
        try image("human/assets/a.png")
        try vault.write("human/um.md", "![](assets/a.png)\n")
        try vault.write("human/dois.md", "![](assets/a.png)\n")
        let new = try vault.move("human/um.md", to: "projects/kuroe", includingPrivateImages: true)
        XCTAssertTrue(shows(new))
        XCTAssertTrue(shows("human/dois.md"))
        XCTAssertTrue(exists("human/assets/a.png"))
    }

    func testSharedToPrivateMovesExclusiveAndCopiesShared() throws {
        try image("assets/so-dela.png")
        try image("assets/das-duas.png")
        try vault.write("projects/um/n.md", "![](assets/so-dela.png)\n![](assets/das-duas.png)\n")
        try vault.write("projects/um/outra.md", "![](assets/das-duas.png)\n")
        let new = try vault.move("projects/um/n.md", to: "human")
        XCTAssertEqual(body(new), "![](assets/so-dela.png)\n![](assets/das-duas.png)\n")
        XCTAssertEqual(vault.imagePath("assets/so-dela.png", from: new), "human/assets/so-dela.png")
        XCTAssertEqual(vault.imagePath("assets/das-duas.png", from: new), "human/assets/das-duas.png")
        XCTAssertFalse(exists("assets/so-dela.png"))
        XCTAssertTrue(exists("assets/das-duas.png"))
        XCTAssertTrue(shows("projects/um/outra.md"))
    }

    func testRecoveryOfAlreadyMovedNote() throws {
        // caso do Pedro: a nota saiu de `human/` e os prints ficaram lá
        try image("human/assets/print.png")
        try vault.write("projects/kuroe/ideias.md", "![](assets/print.png)\n")
        let found = vault.privateImages(of: "projects/kuroe/ideias.md")
        XCTAssertEqual(found, [PrivateImage(file: "human/assets/print.png", linked: false)])
        XCTAssertFalse(exists("assets/print.png"), "só olhar não copia")
        try vault.bringImages("projects/kuroe/ideias.md")
        XCTAssertTrue(shows("projects/kuroe/ideias.md"))
        XCTAssertTrue(exists("human/assets/print.png"), "recuperação copia, não tira o original")
        XCTAssertEqual(vault.privateImages(of: "projects/kuroe/ideias.md"), [])
    }

    func testNoteWithoutImagesOffersNothing() throws {
        // o aviso "ficou para trás" é só da nota que aponta para o print
        try image("human/assets/print.png")
        try vault.write("projects/um/sem.md", "Notas de versão 1.0\n")
        XCTAssertEqual(vault.privateImages(of: "projects/um/sem.md"), [])
    }

    func testNameCollisionNeverOverwrites() throws {
        try image("human/assets/a.png", "privada")
        try image("assets/a.png", "outra")
        try vault.write("human/n.md", "![](assets/a.png)\n")
        let new = try vault.move("human/n.md", to: "projects/um", includingPrivateImages: true)
        XCTAssertEqual(body(new), "![](assets/a-2.png)\n")
        XCTAssertEqual(vault.image("assets/a-2.png", from: new), Data("privada".utf8))
        XCTAssertEqual(vault.image("assets/a.png", from: new), Data("outra".utf8))
    }

    func testVisibilityPrivateToSharedOnlyAfterClick() throws {
        try image("human/assets/a.png")
        try vault.write("projects/um/n.md", "---\nvisibility: private\n---\n\n![](../../human/assets/a.png)\n")
        XCTAssertEqual(vault.privateImages(of: "projects/um/n.md"), [], "nota privada não oferece nada")
        XCTAssertThrowsError(try vault.bringImages("projects/um/n.md"))
        try vault.write("projects/um/n.md", "![](../../human/assets/a.png)\n")
        XCTAssertEqual(vault.privateImages(of: "projects/um/n.md"), [PrivateImage(file: "human/assets/a.png", linked: true)])
        try vault.bringImages("projects/um/n.md")
        XCTAssertEqual(body("projects/um/n.md"), "![](assets/a.png)\n")
        XCTAssertTrue(exists("human/assets/a.png"), "o aviso diz copiar: o original fica")
        XCTAssertTrue(shows("projects/um/n.md"))
        XCTAssertEqual(vault.privateImages(of: "projects/um/n.md"), [])
    }

    func testVisibilitySharedToPrivate() throws {
        try image("assets/a.png")
        try vault.write("projects/um/n.md", "---\nvisibility: private\n---\n\n![](assets/a.png)\n")
        try vault.relinkImages("projects/um/n.md", was: "projects/um/n.md", wasPrivate: false, exposing: false)
        XCTAssertEqual(body("projects/um/n.md"), "![](../../human/assets/a.png)\n")
        XCTAssertFalse(exists("assets/a.png"))
        XCTAssertTrue(shows("projects/um/n.md"))
    }
}
