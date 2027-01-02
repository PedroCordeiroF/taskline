import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TasklineCore

final class AreaTests: XCTestCase {
    private let server = FakeGitHub()
    private let canary = "CANARIO-AREA-HUMANA-123"
    private let secret = "---\nvisibility: private\n---\n\n"

    private func device(_ name: String) -> (Vault, RepoSync) {
        let vault = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent("area-" + UUID().uuidString))
        let api = GitHubAPI(repo: RepoRef("dona/notas")!, token: "token-ficticio", transport: server.transport)
        return (vault, RepoSync(root: vault.root, api: api, device: name))
    }

    private func put(_ vault: Vault, _ path: String, _ text: String) throws {
        let file = vault.root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    /// Tudo o que saiu do aparelho: caminhos, conteúdo e mensagens.
    private var sent: String {
        (server.files.flatMap { [$0.key, $0.value] } + server.messages + server.bodies).joined(separator: "\n")
    }

    func testCanaryNeverLeavesTheDevice() async throws {
        let (mac, macSync) = device("Mac")
        try put(mac, "human/x.md", "\(canary) ![](assets/solta.png)\n")
        try put(mac, "human/\(canary).md", "nome\n")
        try put(mac, "human/assets/foto.png", canary)
        try put(mac, "assets/solta.png", canary + " solta")
        try put(mac, "projects/nota.md", secret + canary)
        try put(mac, "projects/cofre/_project.md", secret + "Cofre\n")
        try put(mac, "projects/cofre/\(canary).md", canary)
        try put(mac, "tasks/privada.md", "---\nproject: cofre\n---\n\n\(canary)\n")
        try put(mac, "tasks/aberta.md", "livre\n")
        _ = try await macSync.sync()
        try put(mac, "human/x.md", canary + " editado\n")
        try put(mac, "tasks/aberta.md", "livre, editada\n")
        _ = try await macSync.sync(message: "envio")
        XCTAssertEqual(server.files, ["tasks/aberta.md": "livre, editada\n"])
        XCTAssertFalse(sent.contains(canary))
        XCTAssertFalse(sent.contains(Data(canary.utf8).base64EncodedString()))
        let pending = await macSync.changes()
        // a imagem que a nota privada soltou espera o OK
        XCTAssertEqual(pending.map(\.path), ["assets/solta.png"])
    }

    func testReviewNoteStaysOnTheDevice() async throws {
        let (mac, macSync) = device("Mac")
        try put(mac, FileStore.dataPath,
                "{\"reviews\":[{\"date\":\"2027-01-01\",\"done_count\":1,\"pending_count\":0,\"note\":\"\(canary)\"}],\"briefings\":[],\"proposals\":[]}")
        _ = try await macSync.sync()
        XCTAssertNotNil(server.files[FileStore.dataPath])
        XCTAssertFalse(sent.contains(canary))
        let kept = try String(contentsOf: mac.root.appendingPathComponent(FileStore.notesPath), encoding: .utf8)
        XCTAssertTrue(kept.contains(canary))
    }

    func testNoteBecomingPrivateIsNeitherDeletedNorResentWithoutOK() async throws {
        let (mac, macSync) = device("Mac"), (phone, phoneSync) = device("iPhone")
        try put(mac, "projects/a.md", "aberta\n")
        try put(mac, "projects/b.md", "outra\n")
        _ = try await macSync.sync()
        _ = try await phoneSync.sync()

        try put(mac, "projects/a.md", secret + canary)
        _ = try await macSync.sync()
        XCTAssertEqual(server.files["projects/a.md"], "aberta\n")
        XCTAssertFalse(sent.contains(canary))
        let left = await macSync.exposed()
        XCTAssertEqual(left, ["projects/a.md"])

        // o que o outro aparelho mudar não passa por cima da nota privada
        server.commit(["projects/a.md": "de fora\n"])
        _ = try await macSync.sync()
        XCTAssertEqual(mac.source("projects/a.md"), secret + canary)

        // voltar a ser aberta pede confirmação
        try put(mac, "projects/a.md", "aberta de novo\n")
        let held = try await macSync.sync()
        XCTAssertEqual(held.returning, ["projects/a.md"])
        XCTAssertEqual(server.files["projects/a.md"], "de fora\n")
        let suspects = await macSync.suspects()
        XCTAssertEqual(suspects, ["projects/a.md"])
        _ = try await macSync.sync(message: "envio", approved: ["projects/a.md"])
        XCTAssertEqual(server.files["projects/a.md"], "aberta de novo\n")
        XCTAssertEqual(phone.source("projects/b.md"), "outra\n")
    }

    func testExposedFilesAreOnlyRemovedWhenAsked() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["human/x.md": canary, "projects/p.md": "aberta\n"])
        _ = try await macSync.sync()
        _ = try await macSync.sync()
        XCTAssertNil(mac.source("human/x.md"))
        let warned = await macSync.exposed()
        XCTAssertEqual(warned, ["human/x.md"])
        XCTAssertEqual(server.files["human/x.md"], canary)
        XCTAssertEqual(server.messages, [])

        let removed = try await macSync.removeExposed()
        XCTAssertEqual(removed, 1)
        XCTAssertEqual(server.files, ["projects/p.md": "aberta\n"])
        XCTAssertEqual(mac.source("human/x.md"), canary)
        XCTAssertFalse(server.forced)
        XCTAssertFalse(server.messages.joined().contains("x.md"))
        let after = await macSync.exposed()
        XCTAssertEqual(after, [])
    }

    func testStateFromBeforeKeepsHumanFilesAndWarns() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["human/x.md": canary])
        try put(mac, "human/x.md", canary)
        try put(mac, ".aelira/sync.json", "{\"repo\":\"dona/notas\",\"branch\":\"main\",\"head\":\"velho\","
                + "\"base\":{\"human/x.md\":\"\(GitBlob.sha(Data(canary.utf8)))\"}}")
        _ = try await macSync.sync()
        XCTAssertEqual(mac.source("human/x.md"), canary)
        XCTAssertEqual(server.files["human/x.md"], canary)
        let warned = await macSync.exposed()
        XCTAssertEqual(warned, ["human/x.md"])
    }

    func testPrivateNotesNeverReachAgentsThroughTheVault() async throws {
        let (mac, _) = device("Mac")
        try put(mac, "projects/cofre/_project.md", secret + "Cofre\n")
        try put(mac, "projects/cofre/plano.md", canary)
        try put(mac, "projects/aberta.md", "livre\n")
        XCTAssertEqual(mac.read("projects/cofre/plano.md")?.isPrivate, true)
        XCTAssertEqual(mac.docs().first { $0.id == "projects/cofre/plano.md" }?.isPrivate, true)
        XCTAssertEqual(mac.read("projects/aberta.md")?.isPrivate, false)
        XCTAssertThrowsError(try mac.send(subject: "projects/cofre/plano.md", request: "revise", pack: ContextPack(subject: "x", project: nil, linked: [], docs: [])))
    }
}
