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
        // chaves não têm espaços: uma quebra de linha vinda do "colar" sai aqui
        let cleanKey = key.components(separatedBy: .whitespacesAndNewlines).joined()
        guard let parsed = URL(string: SupabaseConfig.normalize(url)),
              parsed.scheme == "https", parsed.host != nil,
              !cleanKey.isEmpty, !SupabaseConfig.isSecret(cleanKey) else { return nil }
        self.url = parsed
        self.publishableKey = cleanKey
    }

    /// Tira espaços, barras finais e o `/rest/v1` ou `/auth/v1` copiado junto.
    static func normalize(_ url: String) -> String {
        var text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        for suffix in ["/rest/v1", "/auth/v1"] where text.hasSuffix(suffix) { text.removeLast(suffix.count) }
        return apiURL(fromDashboard: text) ?? text
    }

    /// Quem cola o endereço do painel (`supabase.com/dashboard/project/<ref>`) quer o da API.
    static func apiURL(fromDashboard text: String) -> String? {
        guard let parts = URLComponents(string: text), parts.scheme?.lowercased() == "https",
              parts.host?.lowercased() == "supabase.com", parts.user == nil, parts.port == nil else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        guard path.count >= 3, path[0] == "dashboard", path[1] == "project" else { return nil }
        let ref = path[2]
        guard ref.count >= 10, ref.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber) }) else { return nil }
        return "https://" + ref + ".supabase.co"
    }

    /// Endereço do painel que não deu para converter.
    var isDashboard: Bool { url.host?.lowercased() == "supabase.com" && url.path.hasPrefix("/dashboard") }

    static func isSecret(_ key: String) -> Bool {
        if key.lowercased().hasPrefix("sb_secret_") { return true }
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

    /// Lança `AuthError` com o motivo real. O e-mail perde espaços nas pontas; a senha vai como foi digitada.
    public func signIn(email: String, password: String) async throws {
        let body: JSONObject = ["email": .string(email.trimmingCharacters(in: .whitespacesAndNewlines)),
                                "password": .string(password)]
        let data: Data, status: Int
        do { (data, status) = try await token(grant: "password", body: body) } catch { throw AuthError.unreachable }
        guard (200..<300).contains(status) else {
            if config.isDashboard && (status == 404 || status == 405) { throw AuthError.dashboardURL }
            throw AuthError.from(status: status, body: data)
        }
        // resposta 200 que não é uma sessão: o endereço não é o de um projeto Supabase
        guard let session = try? TLJSON.decoder.decode(Session.self, from: data) else { throw AuthError.unreachable }
        storage.save(session)
    }

    private func refresh(_ session: Session) async throws {
        let (data, status) = try await token(grant: "refresh_token",
                                             body: ["refresh_token": .string(session.refreshToken)])
        guard (200..<300).contains(status) else {
            if status >= 500 || status == 429 { throw SendError.unavailable }
            throw SendError.unauthorized
        }
        storage.save(try TLJSON.decoder.decode(Session.self, from: data))
    }

    private func token(grant: String, body: JSONObject) async throws -> (Data, Int) {
        let request = makeRequest("POST", "auth/v1/token", query: [("grant_type", grant)],
                                  body: try TLJSON.encoder.encode(body), bearer: nil)
        return try await perform(request)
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
            try await refresh(session)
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
        snapshot.habitData = try await habits(today: today)
        return snapshot
    }

    /// Banco sem a migração 002 (ou resposta inesperada) não derruba o resto do app.
    private func habits(today: Day) async throws -> HabitData? {
        do {
            let habits: [Habit] = try await rows("habits", [("order", "position")])
            let logs: [HabitLog] = try await rows("habit_logs", [("date", "gte." + today.adding(days: -70).value),
                                                               ("order", "date.desc"), ("limit", "5000")])
            return HabitData(habits: habits, logs: logs)
        } catch SendError.rejected {
            return nil
        } catch is DecodingError {
            return nil
        }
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
        case .habitLog(let habit, let date, let op, let delta, let set, let skipped, let source):
            try await rpc("apply_habit_log", ["p_habit": .uuid(habit), "p_date": .day(date), "p_op": .uuid(op),
                                              "p_delta": .int(delta), "p_set": .int(set),
                                              "p_skipped": skipped.map { .bool($0) } ?? .null,
                                              "p_source": .string(source.rawValue)])
        case .bookHabit(let habit, let date, let start, let minutes):
            try await rpc("book_habit", ["p_habit": .uuid(habit), "p_date": .day(date), "p_start": .date(start),
                                         "p_min": .int(minutes)])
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
