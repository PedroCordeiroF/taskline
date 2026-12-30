import Foundation

/// Um arquivo que mudou aqui e ainda não subiu.
public struct FileChange: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case added, modified, removed }
    public var path: String
    public var kind: Kind
    /// Pessoal: está em `human/` ou é uma nota com `visibility: private`, agora ou na versão já enviada.
    public var isPrivate: Bool
    public var id: String { path }

    public init(path: String, kind: Kind, isPrivate: Bool = false) {
        self.path = path
        self.kind = kind
        self.isPrivate = isPrivate || path.hasPrefix("human/")
    }

    public var isImage: Bool {
        ["png", "jpg", "jpeg", "gif", "webp", "heic"].contains((path as NSString).pathExtension.lowercased())
    }

    /// O mesmo critério do resto do app, olhando o conteúdo de uma versão do arquivo.
    public static func isPrivate(_ path: String, _ data: Data) -> Bool {
        if path.hasPrefix("human/") { return true }
        guard path.hasSuffix(".md") else { return false }
        return StudioDoc(path: path, source: String(decoding: data, as: UTF8.self)).isPrivate
    }
}

/// Mensagem sugerida sem IA. É aqui que um agente poderá propor a dele.
public enum CommitMessage {
    public static func suggest(_ changes: [FileChange]) -> String {
        guard !changes.isEmpty else { return "" }
        func name(_ change: FileChange) -> String { (change.path as NSString).lastPathComponent }
        if changes.count == 1, let one = changes.first {
            let verb = one.kind == .added ? "Adiciona" : one.kind == .removed ? "Remove" : "Atualiza"
            return "\(verb) \(name(one))"
        }
        let kinds = [(FileChange.Kind.modified, "atualizado", "atualizados"), (.added, "novo", "novos"),
                     (.removed, "removido", "removidos")]
        let parts = kinds.compactMap { kind, one, many -> String? in
            let count = changes.filter { $0.kind == kind }.count
            return count == 0 ? nil : "\(count) \(count == 1 ? one : many)"
        }
        return "\(changes.count) arquivos: " + parts.joined(separator: ", ")
    }
}

/// Parece que há uma chave no texto: o arquivo não sobe sem a pessoa confirmar.
public enum SecretScan {
    private static let patterns = [
        #"gh[pousr]_[A-Za-z0-9]{30,}"#, #"github_pat_[A-Za-z0-9_]{40,}"#, #"(?<![A-Za-z0-9])sk-[A-Za-z0-9_-]{32,}"#,
        #"AKIA[0-9A-Z]{16}"#, #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#,
    ]

    public static func looksSecret(_ text: String) -> Bool {
        patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }
}

/// Só os trechos que mudaram, com um pouco de contexto em volta.
public enum DiffHunks {
    /// `nil` marca um salto entre trechos.
    public static func compact(_ lines: [DiffLine], context: Int = 2) -> [DiffLine?] {
        var keep = Set<Int>()
        for (i, line) in lines.enumerated() where line.kind != .same {
            for j in max(0, i - context)...min(lines.count - 1, i + context) { keep.insert(j) }
        }
        var out: [DiffLine?] = []
        var last = -1
        for i in keep.sorted() {
            if i > last + 1 { out.append(nil) }
            out.append(lines[i])
            last = i
        }
        return out
    }
}
