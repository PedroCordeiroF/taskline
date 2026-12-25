import XCTest
@testable import TasklineCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private actor FakeServer: MutationSender {
    var offline = false
    var received: [Mutation] = []
    var idToReturn: UUID?
    func set(offline: Bool) { self.offline = offline }
    func set(id: UUID) { idToReturn = id }
    func send(_ mutation: Mutation) async throws -> UUID? {
        if offline { throw SendError.unavailable }
        if case .delete = mutation { throw SendError.rejected("não") }
        received.append(mutation)
        return mutation.localTaskID == nil ? nil : idToReturn
    }
}

private actor Recorder {
    var requests: [URLRequest] = []
    func add(_ r: URLRequest) { requests.append(r) }
}

final class SyncTests: XCTestCase {
    func testQueueSurvivesRestartRemapsIDsAndDropsRejected() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        let server = FakeServer()
        let local = UUID(), real = UUID()
        await server.set(offline: true)
        await server.set(id: real)
        let first = SyncEngine(file: file)
        await first.enqueue(.taskFromBriefing(date: Day("2030-01-01"), ref: "r", projectID: nil, localTaskID: local))
        await first.enqueue(.patch(.tasks, id: local.uuidString.lowercased(), ["pinned": .bool(true)]))
        await first.enqueue(.delete(.checklist, id: "x"))
        let offline = await first.flush(using: server)
        XCTAssertEqual(offline.stoppedBy, .unavailable)

        let second = SyncEngine(file: file)
        let waiting = await second.pending.count
        XCTAssertEqual(waiting, 3)
        await server.set(offline: false)
        let result = await second.flush(using: server)
        XCTAssertEqual(result.sent, 2)
        XCTAssertEqual(result.rejected, ["não"])
        let received = await server.received
        guard case .patch(_, let id, _) = received[1] else { return XCTFail("esperava patch") }
        XCTAssertEqual(UUID(uuidString: id), real)
    }

    func testConfigRefusesSecretKeysAndPlainHTTP() {
        XCTAssertNil(SupabaseConfig(url: "http://example.com", key: "sb_publishable_x"))
        XCTAssertNil(SupabaseConfig(url: "https://example.com", key: "sb_" + "secret_x"))
        let claims = Data(#"{"role":"service_role"}"#.utf8).base64EncodedString()
        XCTAssertNil(SupabaseConfig(url: "https://example.com", key: "a." + claims + ".b"))
        XCTAssertNotNil(SupabaseConfig(url: "https://example.com", key: "sb_publishable_x"))
    }

    func testClientRefreshesSessionOnceAndSendsPublishableKey() async throws {
        let recorder = Recorder()
        let storage = MemorySessionStorage(Session(accessToken: "old", refreshToken: "r"))
        let client = SupabaseClient(config: SupabaseConfig(url: "https://example.com", key: "sb_publishable_x")!,
                                    storage: storage) { request in
            await recorder.add(request)
            if request.url!.path.hasSuffix("auth/v1/token") {
                return (Data(#"{"access_token":"new","refresh_token":"r2"}"#.utf8), 200)
            }
            let fresh = request.value(forHTTPHeaderField: "Authorization") == "Bearer new"
            return (Data(), fresh ? 204 : 401)
        }
        _ = try await client.send(.patch(.tasks, id: "abc", ["pinned": .bool(true)]))
        let requests = await recorder.requests
        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(requests[0].url?.query, "id=eq.abc")
        XCTAssertEqual(requests[0].value(forHTTPHeaderField: "apikey"), "sb_publishable_x")
        XCTAssertEqual(storage.load()?.accessToken, "new")
    }
}
