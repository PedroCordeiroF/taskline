import XCTest
@testable import TasklineCore

final class V051Tests: XCTestCase {
    private var root: URL!

    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    // MARK: Imagens

    func testImageGoesToAssetsAndRendersFromTheNote() throws {
        let vault = Vault(root: root)
        try vault.write("projects/kuroe/nota.md", "# Nota\n")
        let now = Date(timeIntervalSince1970: 0)
        let first = try vault.addImage(Data([1]), ext: "png", for: "projects/kuroe/nota.md", now: now)
        let second = try vault.addImage(Data([2]), ext: "png", for: "projects/kuroe/nota.md", now: now)
        XCTAssertTrue(first.hasPrefix("assets/imagem-"))
        XCTAssertNotEqual(first, second)
        XCTAssertNotNil(vault.image(first, from: "projects/kuroe/nota.md"))
        XCTAssertFalse(vault.directories().contains { $0.hasSuffix("assets") })
    }

    func testPrivateNoteKeepsImageInsideHuman() throws {
        let vault = Vault(root: root)
        try vault.write("human/diario/hoje.md", "# Hoje\n")
        let link = try vault.addImage(Data([1]), ext: "jpg", for: "human/diario/hoje.md")
        XCTAssertTrue(link.hasPrefix("../assets/imagem-"), link)
        XCTAssertNotNil(vault.image(link, from: "human/diario/hoje.md"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("assets").path))
    }

    func testImagePathNeverClimbsOutOfTheVault() throws {
        let vault = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent("img-" + UUID().uuidString))
        let link = try vault.addImage(Data([1]), ext: "png", for: "projects/nota.md")
        XCTAssertNotNil(vault.image("../" + link, from: "projects/nota.md"))
        XCTAssertNil(vault.image("../../" + link, from: "projects/nota.md"))
        XCTAssertNil(vault.image("../../../etc/hosts", from: "projects/nota.md"))
    }

    func testImageLineInsertionAndRemoval() {
        XCTAssertEqual(NoteAssets.insertion("assets/a.png", into: "oi", at: 2), "\n![](assets/a.png)\n")
        XCTAssertEqual(NoteAssets.insertion("assets/a.png", into: "oi\n", at: 3), "![](assets/a.png)\n")
        XCTAssertEqual(NoteAssets.removing("![](assets/a.png)", from: "a\n![](assets/a.png)\nb"), "a\nb")
    }

    // MARK: Abas

    func testTabsOpenNextToCurrentAndCloseToNeighbour() {
        var tabs = NoteTabs(["a", "c"])
        tabs.open("b", after: "a")
        tabs.open("a", after: "b")
        XCTAssertEqual(tabs.ids, ["a", "b", "c"])
        XCTAssertEqual(tabs.next(after: "c", by: 1), "a")
        XCTAssertEqual(tabs.close("b"), "c")
        tabs.rename("c", "d")
        tabs.prune(["d"])
        XCTAssertEqual(tabs.ids, ["d"])
        XCTAssertNil(tabs.close("d"))
    }

    func testTabsAreLimited() {
        var tabs = NoteTabs()
        for i in 0..<20 { tabs.open("\(i)", after: tabs.ids.last) }
        XCTAssertEqual(tabs.ids.count, NoteTabs.limit)
        XCTAssertEqual(tabs.ids.last, "19")
    }

    func testOpenDyslexicIsSmallerAndStaysOutOfTheTitle() {
        XCTAssertEqual(FontCatalog.scale("opendyslexic"), 0.8)
        XCTAssertFalse(FontCatalog.inTitle("opendyslexic"))
        XCTAssertFalse(FontCatalog.inTitle("system"))
        XCTAssertTrue(FontCatalog.inTitle("atkinson"))
        XCTAssertEqual(FontCatalog.scale("atkinson"), 1)
    }

    func testDeepLink() {
        XCTAssertEqual(DeepLink.note(URL(string: "kuroe://open?note=projects%2Fa.md")!), "projects/a.md")
        XCTAssertNil(DeepLink.note(URL(string: "kuroe://delete?note=a")!))
        XCTAssertNil(DeepLink.note(URL(string: "https://open?note=a")!))
    }

    // MARK: Changes

    func testCommitMessageAndSecretScan() {
        XCTAssertEqual(CommitMessage.suggest([FileChange(path: "projects/a.md", kind: .added)]), "Adiciona a.md")
        XCTAssertEqual(CommitMessage.suggest([FileChange(path: "a.md", kind: .modified),
                                              FileChange(path: "b.md", kind: .removed)]), "2 arquivos: 1 atualizado, 1 removido")
        XCTAssertEqual(CommitMessage.suggest([FileChange(path: "a.md", kind: .modified), FileChange(path: "b.md", kind: .added),
                                              FileChange(path: "c.md", kind: .added), FileChange(path: "d.md", kind: .removed),
                                              FileChange(path: "e.md", kind: .removed)]),
                       "5 arquivos: 1 atualizado, 2 novos, 2 removidos")
        XCTAssertTrue(SecretScan.looksSecret("token ghp_" + String(repeating: "a", count: 36)))
        XCTAssertFalse(SecretScan.looksSecret("uma nota sobre tasks-do-dia e sk-curto"))
        XCTAssertFalse(SecretScan.looksSecret("[[task-planejar-as-metas-do-primeiro-trimestre]]"))
        let fake = "sk-" + String(repeating: "A1b2", count: 9)
        XCTAssertTrue(SecretScan.looksSecret(fake))
        XCTAssertTrue(SecretScan.looksSecret("chave " + fake))
        XCTAssertTrue(SecretScan.looksSecret("OPENAI_API_KEY=" + fake))
        XCTAssertTrue(SecretScan.looksSecret("(" + fake + ")"))
        XCTAssertEqual(Day("2026-12-29").readable, "29 dez 2026")
        XCTAssertNil(Day("2026-02-30").readable)
        XCTAssertNil(Day("amanhã").readable)
    }

    func testDiffKeepsOnlyHunks() {
        let old = (1...20).map(String.init).joined(separator: "\n")
        let out = DiffHunks.compact(Diff.lines(old, old.replacingOccurrences(of: "\n10\n", with: "\ndez\n")), context: 1)
        XCTAssertEqual(out.map { $0?.text }, [nil, "9", "10", "dez", "11"])
    }

    // MARK: Vim

    private func run(_ keys: [String], on text: String, at cursor: Int = 0,
                     engine: inout VimEngine) -> (String, Int) {
        var text = text, cursor = cursor
        for key in keys {
            guard let result = engine.handle(key, text: text, cursor: cursor) else {
                text = (text as NSString).replacingCharacters(in: NSRange(location: cursor, length: 0), with: key)
                cursor += (key as NSString).length
                continue
            }
            if let range = result.range { text = (text as NSString).replacingCharacters(in: range, with: result.replacement) }
            cursor = result.cursor
        }
        return (text, cursor)
    }

    func testVimMotionsAndModes() {
        var vim = VimEngine()
        XCTAssertEqual(run(["l", "l"], on: "abc\nde", engine: &vim).1, 2)
        XCTAssertEqual(run(["$", "j"], on: "abc\nde", engine: &vim).1, 6)
        XCTAssertEqual(run(["k", "0"], on: "abc\nde", at: 5, engine: &vim).1, 0)
        XCTAssertEqual(run(["a", "X", VimEngine.escape], on: "abc", engine: &vim).0, "aXbc")
        XCTAssertEqual(vim.mode, .normal)
    }

    func testVimEditing() {
        var vim = VimEngine()
        XCTAssertEqual(run(["x"], on: "abc", engine: &vim).0, "bc")
        XCTAssertEqual(run(["d", "d"], on: "um\ndois\ntrês", at: 4, engine: &vim).0, "um\ntrês")
        XCTAssertEqual(run(["d", "d"], on: "um\ndois", at: 4, engine: &vim).0, "um")
        XCTAssertEqual(run(["y", "y", "p"], on: "um\ndois", engine: &vim).0, "um\num\ndois")
        XCTAssertEqual(run(["o", "b"], on: "- [ ] a", engine: &vim).0, "- [ ] a\n- [ ] b")
        vim.toggleMode()
        XCTAssertEqual(run(["z", "j"], on: "a", engine: &vim).0, "a", "modo normal não escreve")
        XCTAssertEqual(run(["x"], on: "👨‍👩‍👧a", engine: &vim).0, "a")
    }

    func testVimSaveAndUndo() {
        var vim = VimEngine()
        _ = vim.handle(":", text: "", cursor: 0)
        _ = vim.handle("w", text: "", cursor: 0)
        XCTAssertEqual(vim.indicator, ":w")
        XCTAssertEqual(vim.handle("\n", text: "", cursor: 0)?.command, .save)
        XCTAssertEqual(vim.handle("u", text: "", cursor: 0)?.command, .undo)
        vim.mode = .insert
        XCTAssertNil(vim.handle(":", text: "", cursor: 0))
    }

    // MARK: Fontes

    func testOnlyRealFontsAreAccepted() {
        let ttf = Data([0, 1, 0, 0] + [UInt8](repeating: 0, count: 20))
        XCTAssertTrue(FontCatalog.isFont(ttf, ext: "TTF"))
        XCTAssertFalse(FontCatalog.isFont(ttf, ext: "zip"))
        XCTAssertFalse(FontCatalog.isFont(Data("<html>nao e fonte</html>".utf8), ext: "ttf"))
    }
}
