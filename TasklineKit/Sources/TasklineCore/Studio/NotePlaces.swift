import Foundation

/// Onde a pessoa estava numa nota: rolagem e, no Mac, o cursor.
public struct NotePlace: Codable, Equatable, Sendable {
    public var offset: Double
    /// Qual bloco de texto da nota estava com o cursor, e em que posição.
    public var editor: Int?
    public var caret: Int?

    public init(offset: Double, editor: Int? = nil, caret: Int? = nil) {
        self.offset = offset
        self.editor = editor
        self.caret = caret
    }
}

/// Os lugares das últimas notas visitadas, por caminho.
public struct NotePlaces: Codable, Equatable, Sendable {
    public static let limit = 100
    private var places: [String: NotePlace] = [:]
    /// Do mais antigo ao mais recente.
    private var order: [String] = []

    public init() {}

    public subscript(_ note: String) -> NotePlace? {
        get { places[note] }
        set {
            order.removeAll { $0 == note }
            places[note] = newValue
            if newValue != nil { order.append(note) }
            while order.count > Self.limit { places[order.removeFirst()] = nil }
        }
    }
}
