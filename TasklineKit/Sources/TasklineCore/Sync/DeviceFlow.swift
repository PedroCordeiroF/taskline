import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// "Entrar com o GitHub" por código. Só precisa do `client_id` público do app; não há segredo.
public struct DeviceFlow: Sendable {
    public struct Code: Decodable, Equatable, Sendable {
        public var deviceCode: String
        public var userCode: String
        public var verificationURI: URL
        public var expiresIn: Int
        public var interval: Int
        enum CodingKeys: String, CodingKey {
            case deviceCode = "device_code", userCode = "user_code", verificationURI = "verification_uri"
            case expiresIn = "expires_in", interval
        }
    }

    private struct Answer: Decodable {
        var accessToken: String?
        var error: String?
        var interval: Int?
        enum CodingKeys: String, CodingKey { case accessToken = "access_token", error, interval }
    }

    public enum Failure: Error, Equatable, LocalizedError {
        case expired, denied, unavailable
        public var errorDescription: String? {
            switch self {
            case .expired: return "O código venceu. Peça outro."
            case .denied: return "O acesso foi recusado no GitHub."
            case .unavailable: return "O GitHub não aceitou a entrada por código. Use um token."
            }
        }
    }

    private let clientID: String
    private let transport: HTTPTransport
    private let pause: @Sendable (Int) async throws -> Void

    public init(clientID: String, transport: @escaping HTTPTransport = HTTP.live,
                pause: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0) * 1_000_000_000) }) {
        self.clientID = clientID
        self.transport = transport
        self.pause = pause
    }

    public func start() async throws -> Code {
        let data = try await post("https://github.com/login/device/code", ["client_id": clientID, "scope": "repo"])
        guard let code = try? JSONDecoder().decode(Code.self, from: data) else { throw Failure.unavailable }
        return code
    }

    /// Espera a pessoa digitar o código e devolve o token.
    public func token(_ code: Code) async throws -> String {
        var interval = max(code.interval, 1), waited = 0
        while waited < code.expiresIn {
            try await pause(interval)
            waited += interval
            let data = try await post("https://github.com/login/oauth/access_token",
                                      ["client_id": clientID, "device_code": code.deviceCode,
                                       "grant_type": "urn:ietf:params:oauth:grant-type:device_code"])
            let answer = try? JSONDecoder().decode(Answer.self, from: data)
            if let token = answer?.accessToken { return token }
            switch answer?.error {
            case "authorization_pending": continue
            case "slow_down": interval = answer?.interval ?? interval + 5
            case "expired_token": throw Failure.expired
            case "access_denied": throw Failure.denied
            default: throw Failure.unavailable
            }
        }
        throw Failure.expired
    }

    private func post(_ address: String, _ body: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: address)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        do { return try await transport(request).body } catch { throw GitHubError.offline }
    }
}
