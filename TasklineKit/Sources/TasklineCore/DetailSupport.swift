import Foundation

/// Onde os Detalhes abrem no Mac.
public enum DetailPresentation: String, CaseIterable, Identifiable, Sendable {
    case popup, sidebar

    public var id: String { rawValue }
    public var title: String { self == .popup ? "Popup" : "Menu lateral" }
    public var other: DetailPresentation { self == .popup ? .sidebar : .popup }

    /// Sem escolha salva (ou valor desconhecido): popup.
    public init(stored: String?) { self = stored.flatMap(DetailPresentation.init(rawValue:)) ?? .popup }
}

extension TaskItem {
    /// O que o editor de Detalhes deve gravar. Valores inválidos voltam ao que era.
    public func editorChanges(from base: TaskItem) -> (clean: TaskItem, fields: JSONObject) {
        var clean = self
        if clean.title.trimmingCharacters(in: .whitespaces).isEmpty { clean.title = base.title }
        if clean.meetingURL?.isEmpty == true { clean.meetingURL = nil }
        if let link = clean.meetingURL, !link.lowercased().hasPrefix("https://") { clean.meetingURL = base.meetingURL }
        if clean.location?.isEmpty == true { clean.location = nil }
        if let location = clean.location { clean.location = String(location.prefix(300)) }
        return (clean, clean.changes(from: base))
    }
}
