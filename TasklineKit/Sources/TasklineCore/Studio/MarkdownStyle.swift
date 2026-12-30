import Foundation

/// Onde o editor ao vivo pinta cada coisa. Posições em UTF-16, como o NSTextView e o UITextView usam.
public enum MarkdownStyle {
    public enum Kind: Equatable, Sendable {
        case heading(Int), bold, italic, strike, code, quote, link(String), highlight(Highlight)
        /// Caixa `[ ]` ou `[x]`; tocar nela marca e desmarca.
        case checkbox(Bool)
        /// Sinais do Markdown (`#`, `**`, `[[`): somem fora da linha do cursor.
        case marker
        /// Sinal que fica sempre visível, só mais fraco (`-`, `>`).
        case soft
        /// Cabeçalho de bloco de código e linhas dentro dele.
        case codeBlock
        /// Linha `---`: vira um fio divisório.
        case divider
    }

    public struct Span: Equatable, Sendable {
        public var range: NSRange
        public var kind: Kind
    }

    private static let inline: [(NSRegularExpression, Int)] = [
        (#"\*\*(?=\S)(.+?)(?<=\S)\*\*"#, 0),
        (#"(?<![\*\w])\*(?=[^\s\*])(.+?)(?<=[^\s\*])\*(?![\*\w])"#, 1),
        (#"`([^`\n]+)`"#, 2),
        (#"\[\[([^\[\]\n]+)\]\]"#, 3),
        (#"==(?:\{([a-z])\})?(?=\S)(.+?)(?<=\S)=="#, 4),
        (#"~~(?=\S)(.+?)(?<=\S)~~"#, 5),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    public static func spans(_ text: String) -> [Span] {
        var out: [Span] = []
        let ns = text as NSString
        var fenced = false
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, _ in
            guard let line else { return }
            let length = (line as NSString).length
            func add(_ location: Int, _ count: Int, _ kind: Kind) {
                out.append(Span(range: NSRange(location: range.location + location, length: count), kind: kind))
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                fenced.toggle()
                add(0, length, .codeBlock)
                return
            }
            if fenced { add(0, length, .codeBlock); return }
            if trimmed == "---" { add(0, length, .divider); return }
            let indent = length - (String(line.drop { $0 == " " || $0 == "\t" }) as NSString).length
            let hashes = trimmed.prefix { $0 == "#" }.count
            if (1...6).contains(hashes), trimmed.dropFirst(hashes).hasPrefix(" ") {
                add(0, length, .heading(hashes))
                add(indent, hashes + 1, .marker)
            } else if trimmed.hasPrefix("> ") {
                add(0, length, .quote)
                add(indent, 2, .soft)
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let rest = trimmed.dropFirst(2)
                add(indent, 2, .soft)
                if rest.hasPrefix("[ ]") || rest.hasPrefix("[x]") || rest.hasPrefix("[X]") {
                    add(indent + 2, 3, .checkbox(!rest.hasPrefix("[ ]")))
                }
            }
            let whole = NSRange(location: 0, length: length)
            for (regex, type) in inline {
                for match in regex.matches(in: line, range: whole) {
                    let full = match.range
                    let content = match.range(at: type == 4 ? 2 : 1)
                    let opening = content.location - full.location
                    let closing = full.location + full.length - content.location - content.length
                    switch type {
                    case 0: add(content.location, content.length, .bold)
                    case 1: add(content.location, content.length, .italic)
                    case 2: add(content.location, content.length, .code)
                    case 3: add(content.location, content.length, .link((line as NSString).substring(with: content)))
                    case 5: add(content.location, content.length, .strike)
                    default:
                        let letter = match.range(at: 1)
                        let kind = letter.location == NSNotFound ? nil : Highlight(rawValue: (line as NSString).substring(with: letter))
                        add(content.location, content.length, .highlight(kind ?? .focus))
                    }
                    add(full.location, opening, .marker)
                    add(content.location + content.length, closing, .marker)
                }
            }
        }
        return out
    }

    /// Troca `[ ]` por `[x]` (e vice-versa) na posição da caixa.
    public static func toggle(_ text: String, checkbox range: NSRange) -> String {
        let ns = text as NSString
        guard range.location + range.length <= ns.length else { return text }
        let now = ns.substring(with: range)
        return ns.replacingCharacters(in: range, with: now == "[ ]" ? "[x]" : "[ ]")
    }

    /// Enter no fim de um item de lista continua a lista; num item vazio, encerra.
    public static func continuation(of line: String) -> (insert: String, clear: Bool)? {
        let indent = String(line.prefix { $0 == " " || $0 == "\t" })
        let rest = line.dropFirst(indent.count)
        for marker in ["- [ ] ", "- [x] ", "- [X] ", "- ", "* "] where rest.hasPrefix(marker) {
            if rest.dropFirst(marker.count).trimmingCharacters(in: .whitespaces).isEmpty { return ("", true) }
            return ("\n" + indent + (marker.hasPrefix("- [") ? "- [ ] " : marker), false)
        }
        return nil
    }
}
