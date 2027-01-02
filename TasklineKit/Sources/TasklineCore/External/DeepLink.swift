import Foundation

/// Os únicos endereços `kuroe://` que o sistema pode abrir: `today`, `tasks`, `habits`, `daily` e `task/<id>`.
/// Não há link para abrir nota: qualquer outro app poderia usá-lo.
public enum DeepLink: Equatable, Sendable {
    case today, tasks, habits, daily
    case task(UUID)

    public init?(_ url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.scheme?.lowercased() == "kuroe",
              parts.query == nil, parts.fragment == nil, parts.user == nil, parts.port == nil else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        switch (parts.host?.lowercased(), path.count) {
        case ("today", 0): self = .today
        case ("tasks", 0): self = .tasks
        case ("habits", 0): self = .habits
        case ("daily", 0): self = .daily
        case ("task", 1):
            guard let id = UUID(uuidString: path[0]) else { return nil }
            self = .task(id)
        default: return nil
        }
    }
}
