import Foundation

/// Quando uma propriedade aparece na nota.
public enum PropertyVisibility: String, CaseIterable, Codable, Sendable {
    case always, whenEmpty, hidden

    public var title: String {
        switch self {
        case .always: return "Sempre mostrar"
        case .whenEmpty: return "Ocultar se vazia"
        case .hidden: return "Sempre ocultar"
        }
    }
}

/// Regras por tipo de nota, guardadas neste aparelho. Ocultar é só visual: nada sai do arquivo e
/// nada muda no que agentes podem ler.
public struct PropertyRules: Codable, Equatable, Sendable {
    public private(set) var rules: [String: [String: PropertyVisibility]] = [:]
    public init() {}

    /// Já têm controle próprio na nota.
    public static let factoryHidden: Set<String> = ["width", "favorite"]
    /// Diz quem pode ver a nota: nunca some da tela.
    public static let locked: Set<String> = ["visibility"]

    public func visibility(_ key: String, type: String) -> PropertyVisibility {
        if Self.locked.contains(key) { return .always }
        return rules[type]?[key] ?? (Self.factoryHidden.contains(key) ? .hidden : .always)
    }

    public mutating func set(_ visibility: PropertyVisibility, _ key: String, type: String) {
        guard !Self.locked.contains(key) else { return }
        rules[type, default: [:]][key] = visibility
    }

    public func isHidden(_ key: String, type: String, isEmpty: Bool) -> Bool {
        switch visibility(key, type: type) {
        case .always: return false
        case .whenEmpty: return isEmpty
        case .hidden: return true
        }
    }
}
