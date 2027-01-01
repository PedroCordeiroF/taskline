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
    private var dates: [String: Date] = [:]
    /// A consulta de histórico responde com erro.
    var historyFails = false
    private(set) var historyCalls = 0
    private var head: String?
    private var counter = 0
    /// Derruba a rede depois de tantos downloads, para simular o app suspenso no meio.
    var downloadsLeft: Int?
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
    func commit(_ changes: [String: String?], at date: Date = Date()) {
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
        dates[commitID] = date
        head = commitID
    }

    var transport: HTTPTransport {
        { [self] request in
            if offline { throw URLError(.notConnectedToInternet) }
            if let left = downloadsLeft, request.url!.path.contains("/git/blobs/"), request.httpMethod == "GET" {
                if left == 0 { throw URLError(.notConnectedToInternet) }
                downloadsLeft = left - 1
            }
            if request.httpMethod == "PATCH", let hook = beforeMove { beforeMove = nil; hook() }
            return handle(request)
        }
    }

    func forgetRequests() { lock.lock(); defer { lock.unlock() }; requests = []; historyCalls = 0 }

    private func history(_ body: [String: Any]) -> HTTPReply {
        lock.lock(); defer { lock.unlock() }
        requests.append("POST /graphql")
        historyCalls += 1
        if historyFails { return json(200, ["errors": [["type": "INTERNAL"]]]) }
        let variables = body["variables"] as! [String: Any]
        var object: [String: Any] = [:]
        var i = 0
        while let file = variables["p\(i)"] as? String {
            var nodes: [[String: Any]] = [], id = variables["head"] as? String
            while let current = id, let commit = commits[current], nodes.count < 30 {
                let now = trees[commit.tree]![file]
                if now != commit.parent.flatMap({ trees[commits[$0]!.tree]![file] }) {
                    nodes.append(["committedDate": ISO8601DateFormatter().string(from: dates[current] ?? Date()),
                                  "file": now.map { ["oid": $0] as Any } ?? NSNull()])
                }
                id = commit.parent
            }
            object["f\(i)"] = ["nodes": nodes]
            i += 1
        }
        return json(200, ["data": ["repository": ["object": object]]])
    }

    private func handle(_ request: URLRequest) -> HTTPReply {
        let url = request.url!.absoluteString
        if url == "https://api.github.com/graphql" {
            return history(try! JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any])
        }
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

    /// Cópias guardadas no aparelho, como caminho → texto.
    private func setAside(_ vault: Vault) -> [String: String] {
        let folder = vault.root.appendingPathComponent(RepoSync.conflictsPath)
        var out: [String: String] = [:]
        guard let walk = FileManager.default.enumerator(atPath: folder.path) else { return out }
        for case let name as String in walk where name != "index.json" {
            if let text = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) { out[name] = text }
        }
        return out
    }

    private func name(_ stem: String, _ text: String) -> String {
        "\(stem) (\(GitBlob.sha(Data(text.utf8)).prefix(8))).md"
    }

    /// Apaga o `sync.json`, como numa reinstalação que manteve a pasta.
    private func forget(_ vault: Vault) throws {
        try FileManager.default.removeItem(at: vault.root.appendingPathComponent(RepoSync.statePath))
    }

    func testLostBaseWithRemoteEditIsNotAConflict() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/a.md": "v1\n", "projects/apagada.md": "x\n"])
        _ = try await macSync.sync()
        server.commit(["projects/a.md": "v2 do agente\n", "projects/apagada.md": nil])
        server.commit(["projects/a.md": "v3 do agente\n"])
        try forget(mac)
        let outcome = try await macSync.sync()
        // sem base vale o repositório; a versão daqui fica guardada, sem duplicar nada
        XCTAssertEqual(outcome.conflicts, ["projects/a.md"])
        XCTAssertEqual(mac.source("projects/a.md"), "v3 do agente\n")
        // o que foi apagado lá não volta
        XCTAssertNil(mac.source("projects/apagada.md"))
        XCTAssertEqual(server.files, ["projects/a.md": "v3 do agente\n"])
    }

    func testRoundCutInTheMiddleDoesNotInventConflicts() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/a.md": "a1\n", "projects/b.md": "b1\n"])
        _ = try await macSync.sync()
        server.commit(["projects/a.md": "a2\n", "projects/b.md": "b2\n"])
        server.downloadsLeft = 1
        do {
            _ = try await macSync.sync()
            XCTFail("a rede caiu no meio")
        } catch { XCTAssertEqual(error as? GitHubError, .offline) }
        server.downloadsLeft = nil
        server.commit(["projects/a.md": "a3\n"])
        let outcome = try await macSync.sync()
        XCTAssertEqual(outcome.conflicts, [])
        XCTAssertEqual(mac.source("projects/a.md"), "a3\n")
        XCTAssertEqual(mac.source("projects/b.md"), "b2\n")
    }

    func testFirstConnectionWithGeneratedRecordsIsSilent() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["tasks/t.md": "do cofre\n", "projects/x/_project.md": "do cofre\n"])
        try mac.write("tasks/t.md", "gerado pelo app\n")
        try mac.write("projects/x/_project.md", "gerado pelo app\n")
        let outcome = try await macSync.sync()
        XCTAssertEqual(outcome.conflicts, [])
        XCTAssertEqual(mac.source("tasks/t.md"), "do cofre\n")
        XCTAssertEqual(server.files.count, 2)
        XCTAssertEqual(setAside(mac).count, 2)
    }

    func testSameContentIsSetAsideOnlyOnce() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/a.md": "base\n"])
        _ = try await macSync.sync()
        for theirs in ["um\n", "dois\n"] {
            try mac.write("projects/a.md", "meu\n")
            server.commit(["projects/a.md": theirs])
            _ = try await macSync.sync()
        }
        XCTAssertEqual(setAside(mac), [name("projects/a", "meu\n"): "meu\n"])
        XCTAssertEqual(server.files, ["projects/a.md": "dois\n"])
    }

    func testOldCopiesAreNeverSentAgain() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/a.md": "base\n", "conflitos/tasks/t (conflito Mac).md": "resto\n"])
        _ = try await macSync.sync()
        XCTAssertNil(mac.source("conflitos/tasks/t (conflito Mac).md"))
        // resíduos no disco: a pasta antiga e uma cópia ao lado que nunca subiu
        try mac.write("conflitos/tasks/u (conflito Mac).md", "resto local\n")
        try mac.write("projects/a (conflito Mac 2).md", "velha\n")
        let outcome = try await macSync.sync()
        XCTAssertEqual(outcome.pushed, 0)
        XCTAssertEqual(server.files.keys.sorted(), ["conflitos/tasks/t (conflito Mac).md", "projects/a.md"])
        XCTAssertNil(mac.source("projects/a (conflito Mac 2).md"))
        XCTAssertEqual(setAside(mac), [name("projects/a", "velha\n"): "velha\n"])
        let waiting = await macSync.pending()
        XCTAssertEqual(waiting, 0)
    }

    func testStateFromThePreviousVersionNeverDeletesTheOldFolder() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/a.md": "base\n", "conflitos/tasks/t.md": "resto\n"])
        _ = try await macSync.sync()
        let url = mac.root.appendingPathComponent(RepoSync.statePath)
        var state = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var base = try XCTUnwrap(state["base"] as? [String: String])
        base["conflitos/tasks/t.md"] = GitBlob.sha(Data("resto\n".utf8))
        state["base"] = base
        try JSONSerialization.data(withJSONObject: state).write(to: url)
        try mac.write("projects/a.md", "editada\n")
        _ = try await macSync.sync()
        XCTAssertEqual(server.files, ["projects/a.md": "editada\n", "conflitos/tasks/t.md": "resto\n"])
    }

    func testPrivateConflictNeverLeavesTheDevice() async throws {
        let (mac, macSync) = device("Mac")
        let secret = { (text: String) in "---\nvisibility: private\n---\n\n\(text)\n" }
        server.commit(["human/d.md": "base\n", "projects/p.md": secret("base")])
        _ = try await macSync.sync()
        try mac.write("human/d.md", "diário do mac\n")
        try mac.write("projects/p.md", secret("do mac"))
        server.commit(["human/d.md": "do outro\n", "projects/p.md": secret("do outro")])
        _ = try await macSync.sync()
        try mac.write("projects/nova.md", "outra coisa\n")
        _ = try await macSync.sync()
        XCTAssertEqual(server.files.keys.sorted(), ["human/d.md", "projects/nova.md", "projects/p.md"])
        XCTAssertFalse(server.files.values.contains { $0.contains("do mac") })
        XCTAssertEqual(setAside(mac).values.sorted(), [secret("do mac"), "diário do mac\n"].sorted())
    }

    func testRealConflictInDoubtUsesTheRepositoryAndKeepsMine() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["human/a.md": "base\n", "tasks/t.md": "base\n"])
        _ = try await macSync.sync()
        try mac.write("human/a.md", "do mac\n")
        try mac.write("tasks/t.md", "do mac\n")
        server.commit(["human/a.md": "do outro\n", "tasks/t.md": "do outro\n"])
        let outcome = try await macSync.sync()
        XCTAssertEqual(outcome.conflicts, ["human/a.md", "tasks/t.md"])
        XCTAssertEqual(mac.source("human/a.md"), "do outro\n")
        XCTAssertEqual(server.files.keys.sorted(), ["human/a.md", "tasks/t.md"])
        XCTAssertEqual(setAside(mac), [name("human/a", "do mac\n"): "do mac\n",
                                       name("tasks/t", "do mac\n"): "do mac\n"])
    }

    private func touch(_ vault: Vault, _ path: String, ago: TimeInterval) throws {
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-ago)],
                                              ofItemAtPath: vault.root.appendingPathComponent(path).path)
    }

    func testStaleBaseIsSilent() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/a.md": "v1\n"])
        _ = try await macSync.sync()
        server.commit(["projects/a.md": "v2\n"])
        server.commit(["projects/a.md": "v3 do agente\n"])
        try mac.write("projects/a.md", "v2\n")
        server.forgetRequests()
        let outcome = try await macSync.sync()
        XCTAssertEqual(outcome.conflicts, [])
        XCTAssertEqual(mac.source("projects/a.md"), "v3 do agente\n")
        XCTAssertEqual(setAside(mac), [:])
        XCTAssertEqual(server.historyCalls, 1)
    }

    func testMineWinsOnlyWhenClearlyNewer() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/novo.md": "base\n", "projects/perto.md": "base\n"], at: Date().addingTimeInterval(-900))
        _ = try await macSync.sync()
        server.commit(["projects/novo.md": "deles\n"], at: Date().addingTimeInterval(-600))
        server.commit(["projects/perto.md": "deles\n"], at: Date().addingTimeInterval(-600))
        try mac.write("projects/novo.md", "meu\n")
        try mac.write("projects/perto.md", "meu\n")
        try touch(mac, "projects/novo.md", ago: 500)
        try touch(mac, "projects/perto.md", ago: 570)
        let outcome = try await macSync.sync()
        XCTAssertEqual(outcome.conflicts, ["projects/novo.md", "projects/perto.md"])
        XCTAssertEqual(server.files, ["projects/novo.md": "meu\n", "projects/perto.md": "deles\n"])
        XCTAssertEqual(mac.source("projects/novo.md"), "meu\n")
        XCTAssertEqual(mac.source("projects/perto.md"), "deles\n")
        XCTAssertEqual(setAside(mac), [name("projects/novo", "deles\n"): "deles\n",
                                       name("projects/perto", "meu\n"): "meu\n"])
    }

    func testEditBeatsDeletionOnBothSides() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/a.md": "base\n", "projects/b.md": "base\n"])
        _ = try await macSync.sync()
        try mac.write("projects/a.md", "editada aqui\n")
        try mac.remove("projects/b.md")
        server.commit(["projects/a.md": nil, "projects/b.md": "editada lá\n"])
        _ = try await macSync.sync()
        XCTAssertEqual(server.files, ["projects/a.md": "editada aqui\n", "projects/b.md": "editada lá\n"])
        XCTAssertEqual(mac.source("projects/b.md"), "editada lá\n")
    }

    func testFirstConnectionCutInTheMiddleStillPrefersTheRepository() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["tasks/a.md": "cofre a\n", "tasks/b.md": "cofre b\n"], at: Date().addingTimeInterval(-3600))
        try mac.write("tasks/a.md", "gerado a\n")
        try mac.write("tasks/b.md", "gerado b\n")
        server.downloadsLeft = 1
        do {
            _ = try await macSync.sync()
            XCTFail("a rede caiu no meio")
        } catch { XCTAssertEqual(error as? GitHubError, .offline) }
        server.downloadsLeft = nil
        _ = try await macSync.sync()
        XCTAssertEqual(server.files, ["tasks/a.md": "cofre a\n", "tasks/b.md": "cofre b\n"])
        XCTAssertEqual(mac.source("tasks/b.md"), "cofre b\n")
    }

    func testHistoryUnavailableFallsBackToTheRepository() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/a.md": "base\n"], at: Date().addingTimeInterval(-900))
        _ = try await macSync.sync()
        server.commit(["projects/a.md": "deles\n"], at: Date().addingTimeInterval(-600))
        try mac.write("projects/a.md", "meu\n")
        server.historyFails = true
        _ = try await macSync.sync()
        XCTAssertEqual(mac.source("projects/a.md"), "deles\n")
        XCTAssertEqual(setAside(mac), [name("projects/a", "meu\n"): "meu\n"])
    }

    func testRestoreKeepsTheVersionThatLeaves() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/a.md": "base\n"])
        _ = try await macSync.sync()
        try mac.write("projects/a.md", "meu\n")
        server.commit(["projects/a.md": "deles\n"])
        _ = try await macSync.sync()
        var list = await macSync.replaced()
        XCTAssertEqual(list.map(\.path), ["projects/a.md"])
        let done = try await macSync.restore(list[0].id)
        XCTAssertTrue(done)
        XCTAssertEqual(mac.source("projects/a.md"), "meu\n")
        list = await macSync.replaced()
        XCTAssertEqual(setAside(mac), [name("projects/a", "deles\n"): "deles\n"])
        _ = try await macSync.sync()
        XCTAssertEqual(server.files, ["projects/a.md": "meu\n"])
        // e dá para desfazer
        let undone = try await macSync.restore(list[0].id)
        XCTAssertTrue(undone)
        XCTAssertEqual(mac.source("projects/a.md"), "deles\n")
    }

    func testCopiesExpireAfterThirtyDays() async throws {
        let (mac, macSync) = device("Mac")
        server.commit(["projects/a.md": "base\n"])
        _ = try await macSync.sync()
        try mac.write("projects/a.md", "meu\n")
        server.commit(["projects/a.md": "deles\n"])
        _ = try await macSync.sync()
        await macSync.purge(now: Date().addingTimeInterval(29 * 86_400))
        XCTAssertEqual(setAside(mac).count, 1)
        await macSync.purge(now: Date().addingTimeInterval(31 * 86_400))
        XCTAssertEqual(setAside(mac), [:])
        let list = await macSync.replaced()
        XCTAssertEqual(list, [])
    }

    /// Orçamento de chamadas: sem conflito, nada além do que a sincronização já fazia.
    func testHTTPCallBudget() async throws {
        let (mac, macSync) = device("Mac")
        let paths = (0..<100).map { String(format: "projects/n%03d.md", $0) }
        func all(_ text: String) -> [String: String?] { Dictionary(uniqueKeysWithValues: paths.map { ($0, text + $0) }) }
        server.commit(all("v1 "), at: Date().addingTimeInterval(-900))
        server.forgetRequests()
        _ = try await macSync.sync()
        XCTAssertEqual(server.historyCalls, 0, "primeiro encontro sem nada só daqui")
        XCTAssertEqual(server.requests.count, 4 + 100)

        server.commit([paths[0]: "deles"])
        try mac.write(paths[1], "meu")
        server.forgetRequests()
        _ = try await macSync.sync()
        XCTAssertEqual(server.historyCalls, 0, "sync normal")
        // info, ref, commit, árvore, 1 baixado, 1 blob, árvore, commit, ref
        XCTAssertEqual(server.requests.count, 9)

        try mac.write(paths[2], "meu 2")
        server.commit([paths[2]: "deles 2"])
        server.forgetRequests()
        _ = try await macSync.sync()
        XCTAssertEqual(server.historyCalls, 1, "1 conflito")

        for path in paths.prefix(45) { try mac.write(path, "meu 3 " + path) }
        server.commit(Dictionary(uniqueKeysWithValues: paths.prefix(45).map { ($0, "deles 3 " + $0) }))
        server.forgetRequests()
        _ = try await macSync.sync()
        XCTAssertEqual(server.historyCalls, 3, "45 conflitos, 20 por consulta")

        try forget(mac)
        server.forgetRequests()
        _ = try await macSync.sync()
        XCTAssertEqual(server.historyCalls, 0, "sem base, nada só daqui")
        try forget(mac)
        try mac.write("projects/so-aqui.md", "nova")
        server.forgetRequests()
        _ = try await macSync.sync()
        XCTAssertEqual(server.historyCalls, 1, "sem base, com arquivo só daqui")

        var start = Date()
        server.commit(all("v4 "))
        server.forgetRequests()
        start = Date()
        _ = try await macSync.sync()
        print("TL53 100 arquivos recebidos com gravação incremental: \(Date().timeIntervalSince(start)) s")
        let data = try Data(contentsOf: mac.root.appendingPathComponent(RepoSync.statePath))
        start = Date()
        for _ in 0..<100 { PrivateFile.write(data, to: mac.root.appendingPathComponent(RepoSync.statePath)) }
        print("TL53 100 gravações de sync.json (\(data.count) bytes): \(Date().timeIntervalSince(start)) s")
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
