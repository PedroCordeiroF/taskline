import Foundation

public struct DiffLine: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case same, added, removed }
    public var id: Int
    public var kind: Kind
    public var text: String
}

public enum Diff {
    /// Diferença por linhas (maior subsequência comum).
    public static func lines(_ old: String, _ new: String) -> [DiffLine] {
        let a = old.components(separatedBy: "\n"), b = new.components(separatedBy: "\n")
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var out: [DiffLine] = []
        var i = 0, j = 0
        func add(_ kind: DiffLine.Kind, _ text: String) { out.append(DiffLine(id: out.count, kind: kind, text: text)) }
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] {
                add(.same, a[i]); i += 1; j += 1
            } else if i < a.count, j == b.count || table[i + 1][j] >= table[i][j + 1] {
                add(.removed, a[i]); i += 1
            } else {
                add(.added, b[j]); j += 1
            }
        }
        return out
    }
}

/// Mudança sugerida por uma IA. Fica num arquivo à parte até a pessoa decidir.
public struct Proposal: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    /// Caminho do documento que seria alterado (ou criado).
    public var target: String
    public var author: String
    public var reason: String
    /// Como o documento estava quando a IA começou.
    public var base: String
    public var proposed: String
    public var created: Date

    public init(id: UUID = UUID(), target: String, author: String, reason: String, base: String, proposed: String, created: Date = Date()) {
        self.id = id
        self.target = target
        self.author = author
        self.reason = reason
        self.base = base
        self.proposed = proposed
        self.created = created
    }

    /// Verdadeiro se a pessoa mexeu no documento depois que a IA leu.
    public func conflicts(with current: String?) -> Bool { (current ?? "") != base }
}
