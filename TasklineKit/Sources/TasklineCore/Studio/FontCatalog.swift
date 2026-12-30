import Foundation

/// Fontes das notas: as que vêm no app (licença OFL) e as importadas pela pessoa.
public enum FontCatalog {
    public struct Choice: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var detail: String
        /// Nome PostScript; vazio é a fonte do sistema.
        public var postScript: String

        public init(id: String, title: String, detail: String, postScript: String) {
            self.id = id
            self.title = title
            self.detail = detail
            self.postScript = postScript
        }
    }

    public static let builtIn: [Choice] = [
        Choice(id: "system", title: "Do sistema", detail: "San Francisco, a fonte da Apple", postScript: ""),
        Choice(id: "newyork", title: "New York", detail: "A serifada da Apple", postScript: ""),
        Choice(id: "atkinson", title: "Atkinson Hyperlegible", detail: "Letras bem diferentes entre si",
               postScript: "AtkinsonHyperlegible-Regular"),
        Choice(id: "opendyslexic", title: "OpenDyslexic", detail: "Base mais pesada, ajuda na dislexia",
               postScript: "OpenDyslexic-Regular"),
        Choice(id: "jetbrains", title: "JetBrains Mono", detail: "Largura fixa, com ícones Nerd Font",
               postScript: "JetBrainsMonoNF-Regular"),
    ]

    /// A OpenDyslexic é muito mais larga (o espaço do arquivo oficial mede quase um "M"): entra menor.
    public static func scale(_ id: String) -> Double { id == "opendyslexic" ? 0.8 : 1 }

    /// E não vai no título grande, que quebraria em várias linhas no iPhone.
    public static func inTitle(_ id: String) -> Bool { id != "system" && id != "opendyslexic" }

    public static let maxBytes = 15_000_000

    /// Aceita só `.ttf` e `.otf` de verdade, pelos primeiros bytes.
    public static func isFont(_ data: Data, ext: String) -> Bool {
        guard ["ttf", "otf"].contains(ext.lowercased()), data.count > 12, data.count <= maxBytes else { return false }
        let head = [UInt8](data.prefix(4))
        return head == [0, 1, 0, 0] || head == Array("OTTO".utf8) || head == Array("true".utf8)
    }
}
