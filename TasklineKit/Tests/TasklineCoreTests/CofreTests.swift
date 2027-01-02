import XCTest
@testable import TasklineCore

final class CofreTests: XCTestCase {
    private let mineServer = FakeGitHub("dona/meu")
    private var roots: [URL] = []
    private let key = CofreKey.generate()

    override func tearDown() {
        for root in roots {
            Cofre.forget(root)
            try? FileManager.default.removeItem(at: root)
        }
    }

    private func vault(unlocked: Bool = true) -> Vault {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cofre-" + UUID().uuidString)
        roots.append(root)
        if unlocked { Cofre.unlock(root, key: key) }
        return Vault(root: root)
    }

    private func sync(_ vault: Vault, _ name: String) -> CofreSync {
        let api = GitHubAPI(repo: RepoRef("dona/meu")!, token: "token-ficticio", transport: mineServer.transport)
        return CofreSync(root: vault.root, api: api, device: name)
    }

    /// Nada do que está em `words` aparece em nome ou conteúdo de arquivo da pasta.
    private func assertNoPlaintext(_ vault: Vault, _ words: [String], file: StaticString = #filePath, line: UInt = #line) {
        guard let walk = FileManager.default.enumerator(atPath: vault.root.path) else { return XCTFail("sem pasta") }
        for case let name as String in walk {
            let data = (try? Data(contentsOf: vault.root.appendingPathComponent(name))) ?? Data()
            for word in words {
                XCTAssertFalse(name.localizedCaseInsensitiveContains(word), "nome \(name)", file: file, line: line)
                XCTAssertNil(data.range(of: Data(word.utf8)), "conteúdo de \(name)", file: file, line: line)
            }
        }
    }

    // MARK: chave

    func testRecoveryCodeForms() {
        XCTAssertEqual(key.code.count, 24)
        XCTAssertEqual(key.formatted.split(separator: "\n").map(\.count), [14, 14])
        XCTAssertEqual(CofreKey(code: key.formatted.lowercased())?.code, key.code)
        XCTAssertEqual(CofreKey.normalize(key.formatted.replacingOccurrences(of: "0", with: "o")
            .replacingOccurrences(of: "1", with: "l")), key.code)
        var wrong = Array(key.code)
        wrong[3] = wrong[3] == "7" ? "8" : "7"
        XCTAssertNil(CofreKey(code: String(wrong)))
        XCTAssertNil(CofreKey(code: "ABCD"))
        XCTAssertNotEqual(CofreKey.generate().code, key.code)
    }

    func testBlocksCannotBeSwappedOrReadWithAnotherKey() throws {
        let blob = try key.pack(Data("segredo".utf8), path: "human/a.md")
        XCTAssertEqual(key.path(in: blob, named: key.name(for: "human/a.md")), "human/a.md")
        XCTAssertNil(key.path(in: blob, named: key.name(for: "human/b.md")))
        XCTAssertNil(key.content(in: blob, path: "human/b.md"))
        XCTAssertNil(CofreKey.generate().content(in: blob, path: "human/a.md"))
        var damaged = blob
        damaged[damaged.count - 1] ^= 1
        XCTAssertNil(key.content(in: damaged, path: "human/a.md"))
        XCTAssertNotEqual(try key.pack(Data("segredo".utf8), path: "human/a.md"), blob)
    }

    // MARK: disco

    func testPrivateFilesNeverTouchDiskInPlaintext() throws {
        let vault = vault()
        try vault.write("human/Viagens/Lisboa.md", "canario-um\n")
        try vault.write("human/Viagens/Lisboa.md", "canario-dois\n", keepEvery: 0)
        try vault.write("notes/diario.md", "---\nvisibility: private\n---\ncanario-tres\n")
        try vault.write("tasks/aberta.md", "publico\n")
        XCTAssertEqual(vault.source("human/Viagens/Lisboa.md"), "canario-dois\n")
        XCTAssertEqual(vault.source("notes/diario.md")?.contains("canario-tres"), true)
        XCTAssertFalse(vault.history("human/Viagens/Lisboa.md").isEmpty)
        XCTAssertTrue(vault.docs().contains { $0.id == "human/Viagens/Lisboa.md" })
        XCTAssertTrue(vault.directories().contains("human/Viagens"))
        assertNoPlaintext(vault, ["canario", "Lisboa", "Viagens", "diario"])
    }

    func testRenameMoveAndDeleteKeepWorkingSealed() throws {
        let vault = vault()
        try vault.write("human/Alfa.md", "canario\n")
        let folder = try vault.newFolder(in: "human", name: "Pasta")
        let moved = try vault.move("human/Alfa.md", to: folder)
        XCTAssertEqual(vault.source(moved), "canario\n")
        XCTAssertNil(vault.source("human/Alfa.md"))
        let renamed = try vault.renameFolder(folder, to: "Outra")
        XCTAssertEqual(vault.source(renamed + "/Alfa.md"), "canario\n")
        assertNoPlaintext(vault, ["canario", "Alfa", "Pasta", "Outra"])
        try vault.remove(renamed + "/Alfa.md")
        XCTAssertNil(vault.source(renamed + "/Alfa.md"))
    }

    func testPrivateProjectIsSealedWholly() throws {
        let vault = vault()
        try vault.write("projects/obra/_project.md", "---\nvisibility: private\n---\ncanario-ficha\n")
        try vault.write("projects/obra/docs/planta.md", "canario-doc\n")
        XCTAssertEqual(vault.source("projects/obra/docs/planta.md"), "canario-doc\n")
        XCTAssertTrue(vault.projects().contains { $0.folder == "projects/obra" })
        assertNoPlaintext(vault, ["canario", "planta"])
    }

    /// Q-090-01: a tarefa ligada só pelo `project_id` também fica trancada na hora de gravar.
    func testTaskOfPrivateProjectIsSealedByProjectID() throws {
        let vault = vault()
        try vault.write("projects/obra/_project.md", "---\nvisibility: private\n---\nficha\n")
        let id = try XCTUnwrap(vault.projects().first { $0.folder == "projects/obra" }).project.id
        try vault.write("tasks/t1.md", "---\nproject_id: \"\(id.uuidString)\"\n---\ncanario-id\n")
        try vault.write("tasks/t2.md", "---\nproject: \"outro\"\nproject_id: \"\(id.uuidString)\"\n---\ncanario-slug\n")
        XCTAssertEqual(vault.source("tasks/t1.md")?.contains("canario-id"), true)
        assertNoPlaintext(vault, ["canario"])
    }

    /// Q-090-02: o índice das cópias de conflito entra na migração.
    func testMigrationSealsConflictIndex() throws {
        let vault = vault(unlocked: false)
        try vault.put(Data("[{\"canario\":1}]".utf8), RepoSync.conflictsIndex)
        Cofre.unlock(vault.root, key: key)
        XCTAssertEqual(try vault.reseal(), 1)
        XCTAssertNotNil(vault.data(RepoSync.conflictsIndex))
        assertNoPlaintext(vault, ["canario"])
    }

    func testOldVersionsFollowANoteThatBecamePrivate() throws {
        let vault = vault()
        try vault.write("notes/c.md", "canario-um\n")
        try vault.write("notes/c.md", "---\nvisibility: private\n---\ncanario-dois\n", keepEvery: 0)
        try vault.reseal()
        assertNoPlaintext(vault, ["canario"])
        try vault.reseal()
        assertNoPlaintext(vault, ["canario"])
    }

    func testMigrationSealsWhatWasAlreadyThere() throws {
        let vault = vault(unlocked: false)
        try vault.write("human/Saude.md", "canario-um\n")
        try vault.write("human/Saude.md", "canario-dois\n", keepEvery: 0)
        try vault.write("tasks/aberta.md", "publico\n")
        Cofre.unlock(vault.root, key: key)
        XCTAssertGreaterThan(try vault.reseal(), 0)
        XCTAssertEqual(try vault.reseal(), 0)
        XCTAssertEqual(vault.source("human/Saude.md"), "canario-dois\n")
        XCTAssertEqual(vault.source("tasks/aberta.md"), "publico\n")
        XCTAssertFalse(vault.history("human/Saude.md").isEmpty)
        assertNoPlaintext(vault, ["canario", "Saude"])
    }

    func testWithoutKeyNothingIsWrittenOrShown() throws {
        let vault = vault()
        try vault.write("human/a.md", "canario\n")
        Cofre.forget(vault.root)
        XCTAssertTrue(vault.isLocked)
        XCTAssertNil(vault.source("human/a.md"))
        XCTAssertThrowsError(try vault.write("human/b.md", "canario\n"))
        XCTAssertThrowsError(try vault.reseal())
        assertNoPlaintext(vault, ["canario"])
        XCTAssertFalse(Cofre.fits(CofreKey.generate(), root: vault.root))
        XCTAssertTrue(Cofre.fits(key, root: vault.root))
    }

    // MARK: segundo repositório

    func testTwoDevicesThroughEncryptedRepository() async throws {
        let mac = vault(), phone = vault()
        let macSync = sync(mac, "Mac"), phoneSync = sync(phone, "iPhone")
        try mac.write("human/Viagens/Lisboa.md", "canario-um\n")
        try mac.write("tasks/aberta.md", "publico\n")
        let sent = try await macSync.sync()
        XCTAssertEqual(sent.pushed, 1)
        XCTAssertEqual(mineServer.contents.count, 2)
        for (name, data) in mineServer.contents {
            XCTAssertTrue(name == "manifesto" || name.hasPrefix("cofre/"), name)
            for word in ["canario", "Lisboa", "Viagens", "publico", "human"] {
                XCTAssertNil(data.range(of: Data(word.utf8)))
            }
        }
        for message in mineServer.messages { XCTAssertFalse(message.contains("Lisboa")) }
        let got = try await phoneSync.sync()
        XCTAssertEqual(got.pulled, 1)
        XCTAssertEqual(phone.source("human/Viagens/Lisboa.md"), "canario-um\n")
        var left = await phoneSync.pending()
        XCTAssertEqual(left, 0)
        assertNoPlaintext(phone, ["canario", "Lisboa"])

        try phone.write("human/Viagens/Lisboa.md", "canario-dois\n")
        _ = try await phoneSync.sync()
        _ = try await macSync.sync()
        XCTAssertEqual(mac.source("human/Viagens/Lisboa.md"), "canario-dois\n")

        // os dois mudam: vale a do repositório, a daqui fica guardada
        try mac.write("human/Viagens/Lisboa.md", "canario-mac\n")
        try phone.write("human/Viagens/Lisboa.md", "canario-fone\n")
        _ = try await macSync.sync()
        let clash = try await phoneSync.sync()
        XCTAssertEqual(clash.conflicts, ["human/Viagens/Lisboa.md"])
        XCTAssertEqual(phone.source("human/Viagens/Lisboa.md"), "canario-mac\n")
        XCTAssertEqual(SetAside(vault: phone).list().map(\.path), ["human/Viagens/Lisboa.md"])
        assertNoPlaintext(phone, ["canario", "Lisboa"])

        try mac.remove("human/Viagens/Lisboa.md")
        _ = try await macSync.sync()
        _ = try await phoneSync.sync()
        XCTAssertNil(phone.source("human/Viagens/Lisboa.md"))
        XCTAssertEqual(Array(mineServer.contents.keys), ["manifesto"])
        left = await macSync.pending()
        XCTAssertEqual(left, 0)
        XCTAssertFalse(mineServer.forced)
    }

    func testOtherKeyAndPublicRepositoryAreRefused() async throws {
        let mac = vault()
        try mac.write("human/a.md", "canario\n")
        let macSync = sync(mac, "Mac")
        _ = try await macSync.sync()
        let api = GitHubAPI(repo: RepoRef("dona/meu")!, token: "token-ficticio", transport: mineServer.transport)
        let right = try await CofreSync.accepts(key, api: api)
        let other = try await CofreSync.accepts(CofreKey.generate(), api: api)
        let holds = try await CofreSync.holdsVault(api: api)
        XCTAssertTrue(right)
        XCTAssertFalse(other)
        XCTAssertTrue(holds)

        let stranger = vault(unlocked: false)
        Cofre.unlock(stranger.root, key: .generate())
        try stranger.write("human/b.md", "outra\n")
        let before = mineServer.contents
        do {
            _ = try await sync(stranger, "Outro").sync()
            XCTFail("aceitou outro código")
        } catch { XCTAssertEqual(error as? CofreSync.Failure, .otherKey) }
        XCTAssertEqual(mineServer.contents, before)

        mineServer.isPrivate = false
        try mac.write("human/c.md", "canario\n")
        do {
            _ = try await macSync.sync()
            XCTFail("enviou para repositório público")
        } catch { XCTAssertEqual(error as? CofreSync.Failure, .publicRepository) }
        XCTAssertEqual(mineServer.contents, before)
    }

    func testAgentsRepositoryNeverGetsSealedFiles() async throws {
        let agents = FakeGitHub()
        let mac = vault()
        try mac.write("human/a.md", "canario-um\n")
        try mac.write("notes/b.md", "---\nvisibility: private\n---\ncanario-dois\n")
        try mac.write("tasks/aberta.md", "publico\n")
        let api = GitHubAPI(repo: RepoRef("dona/notas")!, token: "token-ficticio", transport: agents.transport)
        _ = try await RepoSync(root: mac.root, api: api, device: "Mac").sync()
        XCTAssertEqual(agents.files, ["tasks/aberta.md": "publico\n"])
        XCTAssertFalse(agents.bodies.contains { $0.contains("canario") })
    }

    // MARK: ligar o segundo repositório

    func testSetupRefusesSameRepoAndWarnsSharedToken() async throws {
        let mac = vault(unlocked: false)
        func check(_ repo: String, agentsToken: String? = "token-dos-agentes", allow: Bool = false,
                   saved: String? = nil, sees: Bool) async -> MineCheck {
            let server = mineServer.transport
            return await CofreSetup.check(repo: repo, token: "token-meu", agents: "dona/notas", agentsToken: agentsToken,
                                          allowShared: allow, savedCode: saved, root: mac.root) { request in
                if !sees, request.value(forHTTPHeaderField: "Authorization")?.contains("token-dos-agentes") == true {
                    return HTTPReply(status: 404)
                }
                return try await server(request)
            }
        }
        for same in ["dona/notas", "https://github.com/Dona/Notas.git", " dona/notas/ "] {
            let result = await check(same, sees: false)
            XCTAssertEqual(result, .failed("Este é o repositório dos agentes. Use outro só para as suas notas."))
        }
        let shared = await check("dona/meu", sees: true)
        XCTAssertEqual(shared, .shared)
        let unverified = await check("dona/meu", agentsToken: nil, sees: false)
        XCTAssertEqual(unverified, .unverified)
        guard case .newKey(let code) = await check("dona/meu", sees: false) else { return XCTFail("esperava chave nova") }
        XCTAssertNotNil(CofreKey(code: code))

        // depois de criado o cofre, outro aparelho pede o código ou usa o que chegou pelo Chaveiro
        Cofre.unlock(mac.root, key: key)
        try mac.write("human/a.md", "canario\n")
        _ = try await sync(mac, "Mac").sync()
        let phone = vault(unlocked: false)
        let api = RepoRef("dona/meu")!
        let asked = await CofreSetup.check(repo: "dona/meu", token: "token-meu", agents: nil, agentsToken: nil,
                                           allowShared: false, savedCode: nil, root: phone.root,
                                           transport: mineServer.transport)
        XCTAssertEqual(asked, .needsKey)
        let ready = await CofreSetup.check(repo: "dona/meu", token: "token-meu", agents: nil, agentsToken: nil,
                                           allowShared: false, savedCode: key.code, root: phone.root,
                                           transport: mineServer.transport)
        XCTAssertEqual(ready, .ready(key.code))
        let typo = await CofreSetup.verify(code: "ABC", repo: api, token: "t", root: phone.root, transport: mineServer.transport)
        XCTAssertEqual(typo, "Confira o código: algum caractere está errado.")
        let other = await CofreSetup.verify(code: CofreKey.generate().code, repo: api, token: "t", root: phone.root,
                                            transport: mineServer.transport)
        XCTAssertEqual(other?.hasPrefix("Este código não abre dona/meu"), true)
        let right = await CofreSetup.verify(code: key.formatted, repo: api, token: "t", root: phone.root,
                                            transport: mineServer.transport)
        XCTAssertNil(right)
    }
}
