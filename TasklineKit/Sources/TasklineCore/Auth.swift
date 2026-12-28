import Foundation

/// Por que o login não entrou, em português simples.
public enum AuthError: Error, Equatable, Sendable, LocalizedError {
    case invalidCredentials
    case emailNotConfirmed
    case invalidAPIKey
    case rateLimited
    case unreachable
    case dashboardURL
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .invalidCredentials: return "E-mail ou senha incorretos."
        case .emailNotConfirmed: return "E-mail ainda não confirmado no painel do Supabase."
        case .invalidAPIKey:
            return "Chave publicável inválida. Use a chave sb_publishable_… (ou anon), nunca a secreta."
        case .rateLimited: return "Muitas tentativas seguidas. Aguarde alguns segundos."
        case .unreachable: return "Não consegui conectar ao servidor. Confira o endereço https e a internet."
        case .dashboardURL:
            return "Esse é o endereço do painel. Use o da API: https://<id>.supabase.co (o <id> está no fim do link do projeto)."
        case .server(let text): return "O servidor respondeu: " + text
        }
    }

    /// Lê os formatos de erro do Supabase Auth e do gateway da API.
    public static func from(status: Int, body: Data) -> AuthError {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        let code = (json["error_code"] as? String) ?? (json["code"] as? String) ?? (json["error"] as? String) ?? ""
        let message = ["msg", "error_description", "message", "error"]
            .compactMap { json[$0] as? String }.first { !$0.isEmpty } ?? ""
        let text = message.lowercased()

        if status == 429 || code == "over_request_rate_limit" { return .rateLimited }
        if code == "email_not_confirmed" || text.contains("email not confirmed") { return .emailNotConfirmed }
        if code == "invalid_credentials" || text.contains("invalid login credentials") { return .invalidCredentials }
        if (status == 401 || status == 403), text.contains("api key") { return .invalidAPIKey }
        // 404 costuma ser endereço errado
        if status == 0 || status == 404 || status == 408 || status >= 500 { return .unreachable }
        let summary = sanitize(message.isEmpty ? code : message)
        return .server(summary.isEmpty ? "erro \(status)" : summary)
    }

    /// Resumo curto, sem chaves, tokens nem e-mails.
    static func sanitize(_ text: String) -> String {
        let clean = text.split(whereSeparator: \.isWhitespace).map { word -> String in
            let w = String(word)
            let secretLike = w.contains("sb_") || w.contains("eyJ") || w.contains("@") || w.count >= 32
            return secretLike ? "[oculto]" : w
        }.joined(separator: " ")
        return String(clean.prefix(140))
    }
}

/// Entende o que foi colado: JSON, link `taskline://setup?…` ou texto com o endereço e a chave.
public enum ConfigPaste {
    public static func parse(_ text: String) -> SupabaseConfig? {
        if containsSecret(text) { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if let json = (try? JSONSerialization.jsonObject(with: Data(trimmed.utf8))) as? [String: Any] {
            guard let url = json["url"] as? String, let key = json["key"] as? String else { return nil }
            return SupabaseConfig(url: url, key: key)
        }
        if trimmed.lowercased().hasPrefix("taskline://") {
            guard let parts = URLComponents(string: trimmed), parts.host == "setup" else { return nil }
            let value = { (name: String) in parts.queryItems?.first { $0.name == name }?.value }
            guard let url = value("url"), let key = value("key") else { return nil }
            return SupabaseConfig(url: url, key: key)
        }
        let words = words(trimmed)
        func first(_ prefixes: [String]) -> String? {
            for word in words {
                for prefix in prefixes {
                    if let range = word.range(of: prefix) { return String(word[range.lowerBound...]) }
                }
            }
            return nil
        }
        guard let url = first(["https://"]), let key = first(["sb_publishable_", "eyJ"]) else { return nil }
        return SupabaseConfig(url: url, key: key)
    }

    /// Há alguma chave secreta (`sb_secret_` ou `service_role`) no texto?
    public static func containsSecret(_ text: String) -> Bool {
        if text.lowercased().contains("sb_secret_") { return true }
        // em links e JSON a chave vem colada em outros sinais
        let separators = CharacterSet(charactersIn: " \t\r\n\"'`,;=&?:{}()<>")
        return text.components(separatedBy: separators).contains { SupabaseConfig.isSecret($0) }
    }

    private static func words(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: " \t\r\n\"'`,;<>")).filter { !$0.isEmpty }
    }
}

extension SupabaseConfig {
    /// Configuração opcional colocada no `Info.plist` na hora de compilar (só valores públicos).
    public static func bundled(_ info: [String: Any]? = Bundle.main.infoDictionary) -> SupabaseConfig? {
        guard let url = info?["TL_SUPABASE_URL"] as? String,
              let key = (info?["TL_SUPABASE_PUBLISHABLE_KEY"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              key.hasPrefix("sb_publishable_") || key.hasPrefix("eyJ") else { return nil }
        return SupabaseConfig(url: url, key: key)
    }
}

/// O que mostrar ao abrir o app.
public enum LaunchRoute: Equatable, Sendable {
    /// Dados de exemplo, sem pedir login.
    case demo
    /// Há servidor e sessão: entrar direto.
    case connected
    /// Havia uma conta neste aparelho e a sessão acabou: manter os dados e pedir a senha.
    case sessionExpired
    /// Primeiro acesso: tela de login.
    case welcome

    public static func decide(hasSavedConfig: Bool, hasBundledConfig: Bool,
                              hasSession: Bool, prefersDemo: Bool) -> LaunchRoute {
        if prefersDemo { return .demo }
        if hasSession && (hasSavedConfig || hasBundledConfig) { return .connected }
        return hasSavedConfig ? .sessionExpired : .welcome
    }
}
