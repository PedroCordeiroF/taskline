import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif

/// Endereço e chave publicável, digitados no app. Nunca ficam no repositório.
public struct SupabaseConfig: Codable, Equatable, Sendable {
    public var url: URL
    public var publishableKey: String

    /// Recusa endereço sem https e qualquer chave secreta.
    public init?(url: String, key: String) {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines)),
              parsed.scheme == "https", parsed.host != nil,
              !trimmedKey.isEmpty, !SupabaseConfig.isSecret(trimmedKey) else { return nil }
        self.url = parsed
        self.publishableKey = trimmedKey
    }

    static func isSecret(_ key: String) -> Bool {
        if key.hasPrefix("sb_secret_") { return true }
        let parts = key.split(separator: ".")
        guard parts.count == 3 else { return false }
        var body = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while body.count % 4 != 0 { body += "=" }
        guard let data = Data(base64Encoded: body), let text = String(data: data, encoding: .utf8) else { return false }
        return text.contains("service_role")
    }

    public static func load(from file: URL) -> SupabaseConfig? {
        guard let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(SupabaseConfig.self, from: data) else { return nil }
        return SupabaseConfig(url: saved.url.absoluteString, key: saved.publishableKey)
    }

    public func save(to file: URL) {
        if let data = try? JSONEncoder().encode(self) { PrivateFile.write(data, to: file) }
    }
}

public struct Session: Codable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    enum CodingKeys: String, CodingKey { case accessToken = "access_token", refreshToken = "refresh_token" }
    public init(accessToken: String, refreshToken: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }
}

public protocol SessionStorage: Sendable {
    func load() -> Session?
    func save(_ session: Session?)
}

public final class MemorySessionStorage: SessionStorage, @unchecked Sendable {
    private var session: Session?
    public init(_ session: Session? = nil) { self.session = session }
    public func load() -> Session? { session }
    public func save(_ session: Session?) { self.session = session }
}

#if canImport(Security)
public struct KeychainSessionStorage: SessionStorage {
    private let service = "app.taskline.session"
    public init() {}

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    }

    public func load() -> Session? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    public func save(_ session: Session?) {
        SecItemDelete(query as CFDictionary)
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        var q = query
        q[kSecValueData as String] = data
        SecItemAdd(q as CFDictionary, nil)
    }
}
#endif

public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

/// Cliente mínimo do Supabase: login por e-mail e senha e PostgREST. Sem dependências.
public actor SupabaseClient: MutationSender {
    public let config: SupabaseConfig
    private let storage: SessionStorage
    private let transport: Transport

    public init(config: SupabaseConfig, storage: SessionStorage, transport: Transport? = nil) {
        self.config = config
        self.storage = storage
        self.transport = transport ?? SupabaseClient.network
    }

    private static let network: Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    public var isSignedIn: Bool { storage.load() != nil }
    public func signOut() { storage.save(nil) }

    public func signIn(email: String, password: String) async throws {
        try await token(grant: "password", body: ["email": .string(email), "password": .string(password)])
    }

    private func token(grant: String, body: JSONObject) async throws {
        let request = makeRequest("POST", "auth/v1/token", query: [("grant_type", grant)],
                                  body: try TLJSON.encoder.encode(body), bearer: nil)
        let (data, status) = try await perform(request)
        guard (200..<300).contains(status) else {
            if status >= 500 || status == 429 { throw SendError.unavailable }
            throw SendError.unauthorized
        }
        storage.save(try TLJSON.decoder.decode(Session.self, from: data))
    }

    private func makeRequest(_ method: String, _ path: String, query: [(String, String)] = [], body: Data? = nil,
                             prefer: String? = nil, bearer: String?) -> URLRequest {
        var parts = URLComponents(url: config.url.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { parts.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
        var request = URLRequest(url: parts.url!)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 20
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let bearer { request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization") }
        if let prefer { request.setValue(prefer, forHTTPHeaderField: "Prefer") }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> (Data, Int) {
        do { return try await transport(request) } catch { throw SendError.unavailable }
    }

    /// Chamada autenticada; renova a sessão uma vez se o token venceu.
    @discardableResult
    private func call(_ method: String, _ path: String, query: [(String, String)] = [], body: JSONValue? = nil,
                      prefer: String? = nil, retry: Bool = true) async throws -> Data {
        guard let session = storage.load() else { throw SendError.unauthorized }
        let data = try body.map { try TLJSON.encoder.encode($0) }
        let request = makeRequest(method, path, query: query, body: data, prefer: prefer, bearer: session.accessToken)
        let (response, status) = try await perform(request)
        if (200..<300).contains(status) { return response }
        if status == 401 {
            guard retry else { throw SendError.unauthorized }
            try await token(grant: "refresh_token", body: ["refresh_token": .string(session.refreshToken)])
            return try await call(method, path, query: query, body: body, prefer: prefer, retry: false)
        }
        if status == 408 || status == 429 || status >= 500 || status == 0 { throw SendError.unavailable }
        let message = (try? TLJSON.decoder.decode(JSONObject.self, from: response))?["message"]?.stringValue
        throw SendError.rejected(message ?? "erro \(status)")
    }

    private func rows<T: Decodable>(_ table: String, _ query: [(String, String)] = []) async throws -> [T] {
        let data = try await call("GET", "rest/v1/" + table, query: [("select", "*")] + query)
        return try TLJSON.decoder.decode([T].self, from: data)
    }

    public func load(today: Day = Day(date: Date())) async throws -> Snapshot {
        var snapshot = Snapshot()
        let from = TLJSON.string(from: today.adding(days: -7).date())
        snapshot.projects = try await rows("projects", [("order", "name")])
        snapshot.tasks = try await rows("tasks", [("deleted_at", "is.null"), ("order", "created_at.desc"), ("limit", "1000")])
        snapshot.checklist = try await rows("checklist_items", [("limit", "5000")])
        snapshot.attachments = try await rows("task_attachments", [("limit", "2000")])
        snapshot.proposals = try await rows("agent_proposals", [("order", "created_at.desc"), ("limit", "100")])
        snapshot.reviews = try await rows("day_reviews", [("order", "date.desc"), ("limit", "60")])
        snapshot.briefings = try await rows("daily_briefings", [("order", "date.desc"), ("limit", "7")])
        snapshot.events = try await rows("calendar_events_mirror", [("ends_at", "gte." + from), ("limit", "2000")])
        snapshot.eventPrefs = try await rows("event_prefs")
        snapshot.calendarPrefs = try await rows("calendar_prefs")
        return snapshot
    }

    public func send(_ mutation: Mutation) async throws -> UUID? {
        switch mutation {
        case .insert(let table, let row):
            try await call("POST", "rest/v1/" + table.rawValue, body: .object(row),
                           prefer: "resolution=ignore-duplicates,return=minimal")
        case .upsert(let table, let row):
            try await call("POST", "rest/v1/" + table.rawValue, body: .object(row),
                           prefer: "resolution=merge-duplicates,return=minimal")
        case .patch(let table, let id, let fields):
            try await call("PATCH", "rest/v1/" + table.rawValue, query: [(table.keyColumn, "eq." + id)],
                           body: .object(fields), prefer: "return=minimal")
        case .delete(let table, let id):
            try await call("DELETE", "rest/v1/" + table.rawValue, query: [(table.keyColumn, "eq." + id)])
        case .markBriefingRead(let date, let at):
            try await call("PATCH", "rest/v1/daily_briefings", query: [("date", "eq." + date.value)],
                           body: .object(["read_at": .date(at)]), prefer: "return=minimal")
        case .closeDay(let date, let note):
            try await rpc("close_day", ["p_date": .day(date), "p_note": .string(note)])
        case .decideProposal(let id, let accept, let edit, _):
            return try await rpc("decide_proposal", ["p_id": .uuid(id), "p_action": .string(accept ? "accept" : "discard"),
                                                     "p_payload": edit.map { .object($0) } ?? .null])
        case .undoProposal(let id):
            try await rpc("undo_proposal", ["p_id": .uuid(id)])
        case .taskFromBriefing(let date, let ref, let projectID, _):
            return try await rpc("task_from_briefing", ["p_date": .day(date), "p_ref": .string(ref), "p_project": .uuid(projectID)])
        }
        return nil
    }

    @discardableResult
    private func rpc(_ name: String, _ params: JSONObject) async throws -> UUID? {
        let data = try await call("POST", "rest/v1/rpc/" + name, body: .object(params))
        return (try? TLJSON.decoder.decode(String.self, from: data)).flatMap { UUID(uuidString: $0) }
    }

    /// Envia a janela de agenda: só o que `MirrorEvent` tem (horário e título ou "Ocupado").
    public func replaceCalendarWindow(from: Date, to: Date, events: [MirrorEvent]) async throws {
        let list = try events.map { JSONValue.object(try TLJSON.object($0)) }
        try await rpc("replace_calendar_window", ["p_from": .date(from), "p_to": .date(to), "p_events": .array(list)])
    }
}
