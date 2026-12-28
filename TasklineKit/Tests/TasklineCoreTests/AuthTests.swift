import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import TasklineCore

final class AuthTests: XCTestCase {
    private let url = "https://exemplo.supabase.co"
    private let key = "sb_publishable_ficticia"

    private func jwt(_ role: String) -> String {
        let body = Data("{\"role\":\"\(role)\"}".utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJub25lIn0." + body + ".x"
    }

    private final class Box: @unchecked Sendable { var request: URLRequest? }

    private func client(_ status: Int, _ body: String, box: Box = Box(),
                        storage: MemorySessionStorage = MemorySessionStorage()) -> SupabaseClient {
        SupabaseClient(config: SupabaseConfig(url: url, key: key)!, storage: storage) { request in
            box.request = request
            return (Data(body.utf8), status)
        }
    }

    private func signInError(_ client: SupabaseClient) async -> AuthError? {
        do {
            try await client.signIn(email: "pessoa@example.com", password: "x")
            return nil
        } catch { return error as? AuthError }
    }

    func testEmailIsTrimmedAndPasswordIsNot() async throws {
        let box = Box()
        let storage = MemorySessionStorage()
        try await client(200, #"{"access_token":"a","refresh_token":"r"}"#, box: box, storage: storage)
            .signIn(email: "  pessoa@example.com \n", password: " senha com espaço ")
        let sent = try JSONSerialization.jsonObject(with: box.request!.httpBody!) as! [String: String]
        XCTAssertEqual(sent["email"], "pessoa@example.com")
        XCTAssertEqual(sent["password"], " senha com espaço ")
        XCTAssertEqual(storage.load()?.accessToken, "a")
    }

    func testURLIsNormalized() {
        for text in [" \(url)/ ", "\(url)//", "\(url)/rest/v1/", "\(url)/auth/v1"] {
            XCTAssertEqual(SupabaseConfig(url: text, key: key)?.url.absoluteString, url, text)
        }
    }

    func testDashboardURLBecomesAPIURL() {
        let api = "https://abcdefghij0123456789.supabase.co"
        let panel = "https://supabase.com/dashboard/project/abcdefghij0123456789"
        for text in [panel, panel + "/", " \(panel)/settings/api?tab=keys#x ", "HTTPS://Supabase.com/dashboard/project/abcdefghij0123456789"] {
            XCTAssertEqual(SupabaseConfig(url: text, key: key)?.url.absoluteString, api, text)
        }
        XCTAssertEqual(ConfigPaste.parse("\(panel)\n\(key)")?.url.absoluteString, api)
        XCTAssertEqual(ConfigPaste.parse(#"{"url":"\#(panel)","key":"\#(key)"}"#)?.url.absoluteString, api)
        XCTAssertEqual(ConfigPaste.parse("taskline://setup?url=\(panel)&key=\(key)")?.url.absoluteString, api)
    }

    func testOnlyTheRealDashboardIsConverted() {
        let ref = "abcdefghij0123456789"
        for text in ["https://evil.com/dashboard/project/\(ref)",
                     "https://supabase.com.evil.com/dashboard/project/\(ref)",
                     "https://evilsupabase.com/dashboard/project/\(ref)",
                     "https://supabase.com@evil.com/dashboard/project/\(ref)",
                     "https://evil.com/?u=https://supabase.com/dashboard/project/\(ref)",
                     "https://supabase.com/dashboard/project/curto",
                     "https://supabase.com/dashboard/project/evil.com%23abcdef",
                     "https://supabase.com/dashboard/org/\(ref)"] {
            let host = SupabaseConfig(url: text, key: key)?.url.host
            XCTAssertNotEqual(host, "\(ref).supabase.co", text)
            XCTAssertFalse(host?.hasSuffix(".supabase.co") ?? false, text)
        }
    }

    func testDashboardThatCannotBeConvertedExplainsItself() async {
        for status in [404, 405] {
            let panel = SupabaseClient(config: SupabaseConfig(url: "https://supabase.com/dashboard/projects", key: key)!,
                                       storage: MemorySessionStorage()) { _ in (Data(), status) }
            let error = await signInError(panel)
            XCTAssertEqual(error, .dashboardURL)
        }
    }

    func testSupabaseErrorsAreMapped() async {
        let cases: [(Int, String, AuthError)] = [
            (400, #"{"code":400,"error_code":"invalid_credentials","msg":"Invalid login credentials"}"#, .invalidCredentials),
            (400, #"{"error":"invalid_grant","error_description":"Invalid login credentials"}"#, .invalidCredentials),
            (400, #"{"code":400,"error_code":"email_not_confirmed","msg":"Email not confirmed"}"#, .emailNotConfirmed),
            (401, #"{"message":"Invalid API key","hint":"Double check your API key."}"#, .invalidAPIKey),
            (401, #"{"message":"No API key found in request"}"#, .invalidAPIKey),
            (429, #"{"error_code":"over_request_rate_limit","msg":"Request rate limit reached"}"#, .rateLimited),
            (429, "", .rateLimited),
            (503, "<html>", .unreachable),
            (404, "", .unreachable),
            (200, "<html>página qualquer</html>", .unreachable),
            (422, #"{"error_code":"email_provider_disabled","msg":"Email logins are disabled"}"#,
             .server("Email logins are disabled")),
            (400, "", .server("erro 400")),
        ]
        for (status, body, expected) in cases {
            let error = await signInError(client(status, body))
            XCTAssertEqual(error, expected, "\(status) \(body)")
        }
    }

    func testNetworkFailureIsUnreachable() async {
        let offline = SupabaseClient(config: SupabaseConfig(url: url, key: key)!, storage: MemorySessionStorage()) { _ in
            throw URLError(.timedOut)
        }
        let error = await signInError(offline)
        XCTAssertEqual(error, .unreachable)
        XCTAssertEqual(error?.localizedDescription,
                       "Não consegui conectar ao servidor. Confira o endereço https e a internet.")
    }

    func testServerSummaryHidesSecrets() {
        let text = AuthError.sanitize("bad \(jwt("anon")) sb_secret_abc pessoa@example.com " + String(repeating: "z", count: 40))
        XCTAssertEqual(text, "bad [oculto] [oculto] [oculto] [oculto]")
    }

    func testPasteFormats() {
        let expected = SupabaseConfig(url: url, key: key)
        let samples = [
            #"{"url":"\#(url)","key":"\#(key)"}"#,
            "taskline://setup?url=https%3A%2F%2Fexemplo.supabase.co&key=\(key)",
            "taskline://setup?url=\(url)&key=\(key)",
            "\(url)\n\(key)\n",
            "SUPABASE_URL=\"\(url)/\"\nSUPABASE_KEY=\"\(key)\"",
        ]
        for text in samples { XCTAssertEqual(ConfigPaste.parse(text), expected, text) }
        XCTAssertEqual(ConfigPaste.parse("\(url) \(jwt("anon"))")?.publishableKey, jwt("anon"))
        XCTAssertNil(ConfigPaste.parse("só um texto"))
        XCTAssertNil(ConfigPaste.parse("http://exemplo.supabase.co \(key)"))
    }

    func testSecretKeysAreRejectedEverywhere() {
        for secret in ["sb_secret_ficticia", jwt("service_role")] {
            XCTAssertNil(SupabaseConfig(url: url, key: secret))
            XCTAssertNil(ConfigPaste.parse("\(url)\n\(secret)"))
            XCTAssertNil(ConfigPaste.parse(#"{"url":"\#(url)","key":"\#(secret)"}"#))
            XCTAssertNil(ConfigPaste.parse("taskline://setup?url=\(url)&key=\(secret)"))
            // mesmo com uma chave boa junto, nada é aceito
            XCTAssertNil(ConfigPaste.parse("\(url)\n\(key)\n\(secret)"))
            XCTAssertTrue(ConfigPaste.containsSecret(secret))
            XCTAssertNil(SupabaseConfig.bundled(["TL_SUPABASE_URL": url, "TL_SUPABASE_PUBLISHABLE_KEY": secret]))
        }
    }

    func testBundledConfig() {
        XCTAssertEqual(SupabaseConfig.bundled(["TL_SUPABASE_URL": url, "TL_SUPABASE_PUBLISHABLE_KEY": key]),
                       SupabaseConfig(url: url, key: key))
        XCTAssertNil(SupabaseConfig.bundled(nil))
        XCTAssertNil(SupabaseConfig.bundled(["TL_SUPABASE_URL": "", "TL_SUPABASE_PUBLISHABLE_KEY": ""]))
        XCTAssertNil(SupabaseConfig.bundled(["TL_SUPABASE_URL": url]))
    }

    func testLaunchRoute() {
        func route(_ saved: Bool, _ bundled: Bool, _ session: Bool, _ demo: Bool = false) -> LaunchRoute {
            .decide(hasSavedConfig: saved, hasBundledConfig: bundled, hasSession: session, prefersDemo: demo)
        }
        XCTAssertEqual(route(false, false, false), .welcome)
        XCTAssertEqual(route(false, true, false), .welcome)
        XCTAssertEqual(route(false, false, true), .welcome)
        XCTAssertEqual(route(false, true, true), .connected)
        XCTAssertEqual(route(true, false, true), .connected)
        XCTAssertEqual(route(true, true, false), .sessionExpired)
        XCTAssertEqual(route(true, true, true, true), .demo)
    }
}
