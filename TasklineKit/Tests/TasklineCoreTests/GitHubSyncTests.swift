import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TasklineCore

/// Um GitHub de mentira, em memória, só com o que o envio usa.
private final class FakeGitHub: @unchecked Sendable {
    private let lock = NSLock()
    private var blobs: [String: Data] = [:]
    private var trees: [String: [String: String]] = [:]
    private var commits: [String: (tree: String, parent: String?)] = [:]
    private var head: String?
    private var counter = 0
    var offline = false
    var push = true
    /// Roda antes do próximo PATCH, para simular outro aparelho.
    var beforeMove: (() -> Void)?
    private(set) var requests: [String] = []
    private(set) var forced = false
    private(set) var messages: [String] = []

    private func next() -> String { counter += 1; return "o\(counter)" }

    var files: [String: String] {
        lock.lock(); defer { lock.unlock() }
        guard let head, let tree = commits[head]?.tree else { return [:] }
        return trees[tree]!.mapValues { String(decoding: blobs[$0]!, as: UTF8.self) }
    }

    /// Outro aparelho grava direto no repositório.
    func commit(_ changes: [String: String?]) {
        lock.lock(); defer { lock.unlock() }
        var tree = head.map { trees[commits[$0]!.tree]! } ?? [:]
        for (path, text) in changes {
            guard let text else { tree[path] = nil; continue }
            let sha = GitBlob.sha(Data(text.utf8))
            blobs[sha] = Data(text.utf8)
            tree[path] = sha
        }
        let treeID = next(), commitID = next()
        trees[treeID] = tree
        commits[commitID] = (treeID, head)
        head = commitID
    }

    var transport: HTTPTransport {
        { [self] request in
            if offline { throw URLError(.notConnectedToInternet) }
            if request.httpMethod == "PATCH", let hook = beforeMove { beforeMove = nil; hook() }
            return handle(request)
        }
    }

    private func handle(_ request: URLRequest) -> HTTPReply {
        let url = request.url!.absoluteString
        let path = String(url.split(separator: "?")[0].dropFirst("https://api.github.com/repos/dona/notas".count))
        let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let method = request.httpMethod!
        if method == "PUT" {
            commit([String(path.dropFirst("/contents/".count)):
                String(decoding: Data(base64Encoded: body["content"] as! String)!, as: UTF8.self)])
            return json(201, [:])
        }
        lock.lock(); defer { lock.unlock() }
        requests.append(method + " " + path)
        let last = String(path.split(separator: "/").last ?? "")
        switch (method, path) {
        case ("GET", ""):
            return json(200, ["default_branch": "main", "private": true, "permissions": ["push": push]])
        case ("GET", "/git/ref/heads/main"):
            return head.map { json(200, ["object": ["sha": $0]]) } ?? json(409, [:])
        case ("POST", "/git/blobs"):
            let data = Data(base64Encoded: body["content"] as! String)!
            blobs[GitBlob.sha(data)] = data
            return json(201, ["sha": GitBlob.sha(data)])
        case ("POST", "/git/trees"):
            var tree = trees[body["base_tree"] as! String]!
            for entry in body["tree"] as! [[String: Any]] { tree[entry["path"] as! String] = entry["sha"] as? String }
            let id = next()
            trees[id] = tree
            return json(201, ["sha": id])
        case ("POST", "/git/commits"):
            let id = next()
            messages.append(body["message"] as! String)
            commits[id] = (body["tree"] as! String, (body["parents"] as! [String]).first)
            return json(201, ["sha": id])
        case ("PATCH", "/git/refs/heads/main"):
            forced = forced || (body["force"] as? Bool ?? false)
            let sha = body["sha"] as! String
            if commits[sha]?.parent != head { return json(422, [:]) }
            head = sha
            return json(200, ["object": ["sha": sha]])
        default:
            if path.hasPrefix("/git/commits/") { return json(200, ["tree": ["sha": commits[last]!.tree]]) }
            if path.hasPrefix("/git/trees/") {
                return json(200, ["truncated": false,
                                  "tree": trees[last]!.map { ["path": $0.key, "type": "blob", "sha": $0.value] }])
            }
            if path.hasPrefix("/git/blobs/") { return json(200, ["content": blobs[last]!.base64EncodedString()]) }
            return json(404, [:])
        }
    }

    private func json(_ status: Int, _ object: [String: Any]) -> HTTPReply {
        HTTPReply(status: status, body: try! JSONSerialization.data(withJSONObject: object))
    }
}

final class GitHubSyncTests: XCTestCase {
    private let server = FakeGitHub()

    private func device(_ name: String) -> (Vault, RepoSync) {
        let vault = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent("sync-" + UUID().uuidString))
        let api = GitHubAPI(repo: RepoRef("dona/notas")!, token: "token-ficticio", transport: server.transport)
        return (vault, RepoSync(root: vault.root, api: api, device: name))
    }

    func testGitBlobShaMatchesGit() {
        XCTAssertEqual(GitBlob.sha(Data("hello\n".utf8)), "ce013625030ba8dba906f756967f9e9ca394464a")
        XCTAssertEqual(GitBlob.sha(Data()), "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391")
    }

    func testRepoAddressForms() {
        XCTAssertEqual(RepoRef("https://github.com/dona/notas.git")?.description, "dona/notas")
        XCTAssertNil(RepoRef("dona"))
        XCTAssertNil(RepoRef("dona/../x"))
    }

    func testEmptyRepositoryThenSecondDevice() async throws {
        let (mac, macSync) = device("Mac"), (phone, phoneSync) = device("iPhone")
        try mac.write("human/a.md", "um\n")
        try mac.write("tasks/t.md", "tarefa\n")
        try mac.write(".aelira/device.json", "{}")
        _ = try await macSync.sync()
        XCTAssertEqual(server.files, ["human/a.md": "um\n", "tasks/t.md": "tarefa\n"])
        let got = try await phoneSync.sync()
        XCTAssertEqual(got.pulled, 2)
        XCTAssertEqual(phone.source("human/a.md"), "um\n")
        let left = await macSync.pending()
        XCTAssertEqual(left, 0)
    }

    func testEditsAndDeletionsTravelInOneCommit() async throws {
        let (mac, macSync) = device("Mac"), (phone, phoneSync) = device("iPhone")
        server.commit(["human/a.md": "um\n", "human/b.md": "dois\n", "README.md": "fica\n"])
        _ = try await macSync.sync()
        _ = try await phoneSync.sync()
        try mac.write("human/a.md", "um, editado\n")
        try mac.remove("human/b.md")
        let sent = try await macSync.sync()
        XCTAssertEqual(sent.pushed, 2)
        XCTAssertEqual(server.files, ["human/a.md": "um, editado\n", "README.md": "fica\n"])
        _ = try await phoneSync.sync()
        XCTAssertEqual(phone.source("human/a.md"), "um, editado\n")
        XCTAssertNil(phone.source("human/b.md"))
        XCTAssertFalse(server.forced)
    }

    func testConflictKeepsBothVersions() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["human/a.md": "base\n", "tasks/t.md": "base\n"])
        _ = try await macSync.sync()
        try mac.write("human/a.md", "do mac\n")
        try mac.write("tasks/t.md", "do mac\n")
        server.commit(["human/a.md": "do outro\n", "tasks/t.md": "do outro\n"])
        let outcome = try await macSync.sync()
        XCTAssertEqual(outcome.conflicts, ["human/a.md", "tasks/t.md"])
        XCTAssertEqual(mac.source("human/a.md"), "do outro\n")
        XCTAssertEqual(server.files["human/a (conflito Mac).md"], "do mac\n")
        XCTAssertEqual(server.files["conflitos/tasks/t (conflito Mac).md"], "do mac\n")
    }

    func testBranchMovedDuringPushIsRetriedWithoutForce() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["human/a.md": "base\n"])
        _ = try await macSync.sync()
        try mac.write("human/meu.md", "meu\n")
        server.beforeMove = { [server] in server.commit(["human/deles.md": "deles\n"]) }
        _ = try await macSync.sync()
        XCTAssertEqual(server.files.keys.sorted(), ["human/a.md", "human/deles.md", "human/meu.md"])
        XCTAssertEqual(mac.source("human/deles.md"), "deles\n")
        XCTAssertFalse(server.forced)
    }

    func testOfflineKeepsTheQueueForLater() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["human/a.md": "base\n"])
        _ = try await macSync.sync()
        try mac.write("human/a.md", "sem rede\n")
        server.offline = true
        do {
            _ = try await macSync.sync()
            XCTFail("deveria falhar sem rede")
        } catch { XCTAssertEqual(error as? GitHubError, .offline) }
        let waiting = await macSync.pending()
        XCTAssertEqual(waiting, 1)
        server.offline = false
        _ = try await macSync.sync()
        XCTAssertEqual(server.files["human/a.md"], "sem rede\n")
    }

    func testReviewBeforeSendingListsChangesAndUsesTheMessage() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["human/a.md": "um\n", "human/b.md": "dois\n"])
        _ = try await macSync.sync()
        try mac.write("human/a.md", "um, editado\n")
        try mac.write("human/c.md", "novo\n")
        try mac.remove("human/b.md")
        // no modo de revisão, a rodada automática só recebe
        let received = try await macSync.sync(push: false)
        XCTAssertEqual(received.pushed, 0)
        XCTAssertEqual(server.files["human/a.md"], "um\n")
        let changes = await macSync.changes()
        XCTAssertEqual(changes.map(\.path), ["human/a.md", "human/b.md", "human/c.md"])
        XCTAssertEqual(changes.map(\.kind), [.modified, .removed, .added])
        let before = try await macSync.published("human/a.md")
        XCTAssertEqual(before, Data("um\n".utf8))
        _ = try await macSync.sync(message: "Minha mensagem")
        XCTAssertEqual(server.messages.last, "Minha mensagem")
        XCTAssertEqual(server.files, ["human/a.md": "um, editado\n", "human/c.md": "novo\n"])
        let left = await macSync.changes()
        XCTAssertEqual(left, [])
    }

    func testWipedFolderNeverEmptiesTheRepository() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["human/a.md": "base\n"])
        _ = try await macSync.sync()
        try FileManager.default.removeItem(at: mac.root.appendingPathComponent("human"))
        _ = try await macSync.sync()
        XCTAssertEqual(server.files, ["human/a.md": "base\n"])
        XCTAssertEqual(mac.source("human/a.md"), "base\n")
    }

    func testReadOnlyTokenIsRefused() async throws {
        server.push = false
        let (_, macSync) = device("Mac")
        do {
            _ = try await macSync.sync()
            XCTFail("sem permissão de escrita")
        } catch { XCTAssertEqual(error as? GitHubError, .forbidden) }
    }

    /// Texto com cara de token, inventado.
    private let fake = "token ghp_" + String(repeating: "a", count: 36) + "\n"

    func testAutomaticSendHoldsWhatLooksSecret() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["human/a.md": "base\n"])
        _ = try await macSync.sync()
        try mac.write("projects/chave.md", fake)
        try mac.write("projects/ok.md", "nada demais\n")
        let outcome = try await macSync.sync()
        XCTAssertEqual(outcome.held, ["projects/chave.md"])
        XCTAssertEqual(outcome.pushed, 1)
        XCTAssertNil(server.files["projects/chave.md"])
        XCTAssertEqual(server.files["projects/ok.md"], "nada demais\n")
        let suspects = await macSync.suspects()
        XCTAssertEqual(suspects, ["projects/chave.md"])
        // só o retido: nenhum commit vazio
        let commits = server.messages.count
        let again = try await macSync.sync()
        XCTAssertEqual(again.held, ["projects/chave.md"])
        XCTAssertEqual(server.messages.count, commits)
        // Commit & Push sem confirmar continua segurando; confirmado, sobe
        let unconfirmed = try await macSync.sync(message: "envio")
        XCTAssertEqual(unconfirmed.held, ["projects/chave.md"])
        let confirmed = try await macSync.sync(message: "envio", approved: ["projects/chave.md"])
        XCTAssertEqual(confirmed.held, [])
        XCTAssertEqual(server.files["projects/chave.md"], fake)
    }

    func testEmptyRepositoryNeverStartsWithAHeldFile() async throws {
        let (mac, macSync) = device("Mac")
        try mac.write("human/a.md", fake)
        try mac.write("tasks/t.md", "tarefa\n")
        let outcome = try await macSync.sync()
        XCTAssertEqual(outcome.held, ["human/a.md"])
        XCTAssertEqual(server.files, ["tasks/t.md": "tarefa\n"])
    }

    func testPrivateNotesStayMarkedInChanges() async throws {
        let (mac, macSync) = device("Mac")
        let secret = "---\nvisibility: private\n---\n\npessoal\n"
        server.commit(["projects/some.md": secret, "projects/vira-publica.md": secret, "projects/aberta.md": "aberta\n"])
        _ = try await macSync.sync()
        try mac.remove("projects/some.md")
        try mac.write("projects/vira-publica.md", "sem o campo\n")
        try mac.write("projects/aberta.md", "editada\n")
        try mac.write("projects/nova.md", secret)
        try mac.write("human/diario.md", "meu\n")
        let changes = await macSync.changes()
        XCTAssertEqual(changes.filter(\.isPrivate).map(\.path),
                       ["human/diario.md", "projects/nova.md", "projects/some.md", "projects/vira-publica.md"])
        XCTAssertEqual(changes.filter { !$0.isPrivate }.map(\.path), ["projects/aberta.md"])
    }

    func testTokenNeverReachesTheFolder() async throws {
        let (mac, macSync) = device("Mac")
        try mac.write("human/a.md", "um\n")
        _ = try await macSync.sync()
        let walk = FileManager.default.enumerator(atPath: mac.root.path)!
        for case let name as String in walk {
            let text = (try? String(contentsOf: mac.root.appendingPathComponent(name), encoding: .utf8)) ?? ""
            XCTAssertFalse(text.contains("token-ficticio"), name)
        }
    }
}

final class DeviceFlowTests: XCTestCase {
    func testPollsUntilTheCodeIsAccepted() async throws {
        let answers = Answers([
            #"{"device_code":"d","user_code":"ABCD-1234","verification_uri":"https://github.com/login/device","expires_in":900,"interval":5}"#,
            #"{"error":"authorization_pending"}"#,
            #"{"error":"slow_down","interval":10}"#,
            #"{"access_token":"token-ficticio","token_type":"bearer","scope":"repo"}"#,
        ])
        let flow = DeviceFlow(clientID: "publico", transport: { _ in answers.next() }, pause: { _ in })
        let code = try await flow.start()
        XCTAssertEqual(code.userCode, "ABCD-1234")
        let token = try await flow.token(code)
        XCTAssertEqual(token, "token-ficticio")
    }
}

private final class Answers: @unchecked Sendable {
    private var list: [String]
    init(_ list: [String]) { self.list = list }
    func next() -> HTTPReply { HTTPReply(status: 200, body: Data(list.removeFirst().utf8)) }
}
