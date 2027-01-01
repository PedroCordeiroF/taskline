import Foundation

/// O menu `/` do editor: o que aparece, o que filtra e o que entra no texto.
public enum SlashMenu {
    public struct Command: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var symbol: String
        /// Texto que entra no lugar de `/…`.
        public var insert: String
        /// Onde o cursor fica, em UTF-16, dentro de `insert`.
        public var caret: Int
        /// Precisa começar numa linha só dele.
        public var block: Bool
        public var aliases: [String]

        init(_ id: String, _ title: String, _ symbol: String, _ insert: String, caret: Int? = nil,
             block: Bool = true, _ aliases: [String] = []) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.insert = insert
            self.caret = caret ?? insert.utf16.count
            self.block = block
            self.aliases = aliases
        }
    }

    public static let all: [Command] = [
        Command("h1", "Título 1", "textformat.size.larger", "# ", ["titulo", "heading"]),
        Command("h2", "Título 2", "textformat.size", "## ", ["titulo", "subtitulo", "heading"]),
        Command("h3", "Título 3", "textformat.size.smaller", "### ", ["titulo", "heading"]),
        Command("lista", "Lista", "list.bullet", "- ", ["bullet", "ul"]),
        Command("numerada", "Lista numerada", "list.number", "1. ", ["ol", "numero"]),
        Command("check", "Checklist", "checklist", "- [ ] ", ["todo", "item", "caixa"]),
        Command("citacao", "Citação", "text.quote", "> ", ["quote"]),
        Command("codigo", "Bloco de código", "chevron.left.forwardslash.chevron.right", "```\n\n```", caret: 4, ["code"]),
        Command("diagrama", "Diagrama", "arrow.triangle.branch", "```mermaid\nA[Início] --> B[Fim]\n```", ["mermaid", "fluxo"]),
        Command("tabela", "Tabela", "tablecells", "| Coluna | Coluna |\n| --- | --- |\n|  |  |", ["table"]),
        Command("tarefas", "Tabela de tarefas", "list.bullet.rectangle", "/tabela\n", ["tasks"]),
        Command("board", "Board de tarefas", "rectangle.split.3x1", "/board\n", ["kanban", "quadro"]),
        Command("divisor", "Divisor", "minus", "---\n", ["linha", "hr"]),
        Command("link", "Link para nota", "link", "[[]]", caret: 2, block: false, ["nota", "wiki"]),
        Command("destaque", "Marca-texto", "highlighter", "====", caret: 2, block: false, ["marca", "highlight"]),
    ]

    private static func plain(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
    }

    /// Quem começa pelo que foi digitado vem primeiro; depois quem só contém.
    public static func filter(_ query: String) -> [Command] {
        let wanted = plain(query)
        if wanted.isEmpty { return all }
        let starts = all.filter { command in
            ([command.id, command.title] + command.aliases).contains { plain($0).hasPrefix(wanted) }
        }
        let contains = all.filter { command in !starts.contains(command) && plain(command.title).contains(wanted) }
        return starts + contains
    }

    /// `/algo` logo antes do cursor, no começo da linha ou depois de um espaço. Posições em UTF-16.
    public static func query(in text: String, cursor: Int) -> (start: Int, query: String)? {
        let ns = text as NSString
        guard cursor > 0, cursor <= ns.length else { return nil }
        var i = cursor - 1
        while i >= 0, cursor - i <= 21 {
            let c = ns.substring(with: NSRange(location: i, length: 1))
            if c == "/" {
                if i > 0 {
                    let before = ns.substring(with: NSRange(location: i - 1, length: 1))
                    guard before == " " || before == "\n" || before == "\t" else { return nil }
                }
                // dentro de um bloco de código a barra é só uma barra
                guard Markdown.fences(ns, before: i) % 2 == 0 else { return nil }
                return (i, ns.substring(with: NSRange(location: i + 1, length: cursor - i - 1)))
            }
            if c == " " || c == "\n" || c == "\t" { return nil }
            i -= 1
        }
        return nil
    }

    /// O que substitui `/…` que começa em `start`, e onde o cursor fica dentro disso.
    public static func replacement(_ command: Command, in text: String, start: Int) -> (text: String, caret: Int) {
        let ns = text as NSString
        guard command.block, start > 0 else { return (command.insert, command.caret) }
        let line = ns.substring(to: start).components(separatedBy: "\n").last ?? ""
        if line.trimmingCharacters(in: .whitespaces).isEmpty { return (command.insert, command.caret) }
        return ("\n" + command.insert, command.caret + 1)
    }
}

/// A nota em pedaços: texto que se escreve e mídia (imagem, desenho, diagrama) que se vê no lugar.
/// A nota com imagem ou tabela tem um editor para cada trecho de texto: as setas passam de um para o outro.
public enum EditorNeighbor {
    /// Índice do editor logo abaixo (ou acima) de `from`, na mesma coluna. Coordenadas com o y crescendo para baixo.
    public static func pick(from: CGRect, among frames: [CGRect], down: Bool) -> Int? {
        let column = frames.indices.filter { frames[$0].minX < from.maxX && frames[$0].maxX > from.minX }
        if down { return column.filter { frames[$0].minY > from.minY + 1 }.min { frames[$0].minY < frames[$1].minY } }
        return column.filter { frames[$0].minY < from.minY - 1 }.max { frames[$0].minY < frames[$1].minY }
    }
}

public enum NoteParts {
    public struct Part: Equatable, Sendable {
        public var text: String
        public var isMedia: Bool
        /// Número, no texto inteiro, da primeira linha do pedaço.
        public var line: Int
        /// Espaço para escrever antes ou depois de uma mídia; só vai para o arquivo se tiver texto.
        public var isVirtual = false
    }

    public static func split(_ body: String) -> [Part] {
        splitMemo.value(body) { parse(body) }
    }

    private static let splitMemo = TextMemo<[Part]>()

    private static func parse(_ body: String) -> [Part] {
        let lines = body.components(separatedBy: "\n")
        var parts: [Part] = []
        var plain: [String] = []
        var plainStart = 0
        var insideCode = false
        var i = 0
        func flush() {
            if !plain.isEmpty { parts.append(Part(text: plain.joined(separator: "\n"), isMedia: false, line: plainStart)) }
            plain = []
        }
        func media(_ end: Int) {
            flush()
            if parts.last?.isMedia ?? true { parts.append(Part(text: "", isMedia: false, line: i, isVirtual: true)) }
            parts.append(Part(text: lines[i..<end].joined(separator: "\n"), isMedia: true, line: i))
            i = end
        }
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if !insideCode, t == "```mermaid",
               let close = lines[(i + 1)...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "```" }) {
                media(close + 1)
                continue
            }
            // tabela completa (título, divisória e uma linha): vira grade no lugar
            if !insideCode, t.hasPrefix("|") {
                var end = i
                while end < lines.count, lines[end].trimmingCharacters(in: .whitespaces).hasPrefix("|") { end += 1 }
                if end - i >= 3, isDivider(lines[i + 1]),
                   lines[end - 1].trimmingCharacters(in: .whitespaces).hasSuffix("|") {
                    media(end)
                    continue
                }
            }
            if !insideCode, isMediaLine(t) {
                media(i + 1)
                continue
            }
            if t.hasPrefix("```") { insideCode.toggle() }
            if plain.isEmpty { plainStart = i }
            plain.append(lines[i])
            i += 1
        }
        flush()
        if parts.last?.isMedia ?? true { parts.append(Part(text: "", isMedia: false, line: lines.count, isVirtual: true)) }
        return parts
    }

    /// O pedaço sem a linha vazia que encosta numa imagem, e o que foi tirado de cada ponta.
    public static func trimmed(_ parts: [Part], _ index: Int) -> (before: String, text: String, after: String) {
        var text = parts[index].text
        var before = "", after = ""
        func image(_ i: Int) -> Bool {
            parts.indices.contains(i) && parts[i].isMedia && isMediaLine(parts[i].text.trimmingCharacters(in: .whitespaces))
        }
        if image(index - 1), text.hasPrefix("\n") {
            before = "\n"
            text.removeFirst()
        }
        if image(index + 1), text.hasSuffix("\n") {
            after = "\n"
            text.removeLast()
        }
        return (before, text, after)
    }

    public static func join(_ parts: [Part]) -> String {
        parts.filter { !$0.isVirtual || !$0.text.isEmpty }.map(\.text).joined(separator: "\n")
    }

    static func isDivider(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.contains("-") && t.allSatisfy { "|-: ".contains($0) }
    }

    static func isMediaLine(_ t: String) -> Bool {
        if t.hasPrefix("![["), t.hasSuffix("]]") { return true }
        return Markdown.image(t) != nil
    }
}
