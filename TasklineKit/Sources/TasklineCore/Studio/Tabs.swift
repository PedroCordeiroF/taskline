import Foundation

/// Abas das notas abertas: só a ordem; qual está na frente é o `openDoc`.
public struct NoteTabs: Equatable, Sendable {
    public static let limit = 12
    public private(set) var ids: [String]

    public init(_ ids: [String] = []) { self.ids = ids }

    /// Reaproveita a aba se a nota já está aberta; senão abre ao lado da atual.
    public mutating func open(_ id: String, after current: String? = nil) {
        guard !ids.contains(id) else { return }
        if let current, let i = ids.firstIndex(of: current) { ids.insert(id, at: i + 1) } else { ids.append(id) }
        while ids.count > Self.limit, let old = ids.firstIndex(where: { $0 != id && $0 != current }) { ids.remove(at: old) }
    }

    /// Fecha e devolve quem deve ficar na frente, caso a fechada fosse a atual.
    @discardableResult
    public mutating func close(_ id: String) -> String? {
        guard let i = ids.firstIndex(of: id) else { return nil }
        ids.remove(at: i)
        return ids.isEmpty ? nil : ids[min(i, ids.count - 1)]
    }

    public mutating func keep(only id: String) { ids = ids.filter { $0 == id } }

    public mutating func rename(_ old: String, _ new: String) { ids = ids.map { $0 == old ? new : $0 } }

    public mutating func prune(_ existing: Set<String>) { ids = ids.filter(existing.contains) }

    public func next(after id: String, by step: Int) -> String? {
        guard let i = ids.firstIndex(of: id), ids.count > 1 else { return nil }
        return ids[(i + step + ids.count) % ids.count]
    }
}

/// `kuroe://open?note=<caminho ou título>`. Ainda não registrado no sistema: é o gancho para os App Intents.
public enum DeepLink {
    public static func note(_ url: URL) -> String? {
        guard url.scheme == "kuroe", url.host == "open",
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                  .queryItems?.first(where: { $0.name == "note" })?.value,
              !value.isEmpty else { return nil }
        return value
    }
}
