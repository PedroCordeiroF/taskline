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

    /// `region`: só estas linhas (inteiras). Sem ela, o texto todo.
    public static func spans(_ text: String, in region: NSRange? = nil) -> [Span] {
        var out: [Span] = []
        let ns = text as NSString
        var fenced = false
        let wanted = region ?? NSRange(location: 0, length: ns.length)
        // um bloco de código aberto acima continua valendo aqui
        // recorta antes de percorrer: no Linux o `enumerateSubstrings` ignora o intervalo
        let above = wanted.location > 0 ? ns.substring(to: wanted.location) : ""
        if above.contains("```") {
            for line in above.components(separatedBy: "\n") where line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                fenced.toggle()
            }
        }
        let chunk = (wanted.length == ns.length ? text : ns.substring(with: wanted)) as NSString
        chunk.enumerateSubstrings(in: NSRange(location: 0, length: chunk.length), options: .byLines) { line, found, _, _ in
            let range = NSRange(location: wanted.location + found.location, length: found.length)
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

    /// As linhas que precisam ser repintadas depois de digitar ou mover o cursor; nil = o texto todo.
    /// Repintar a nota inteira a cada tecla era o que travava a digitação.
    public static func dirty(old: String, new: String, oldCursor: NSRange?, cursor: NSRange?) -> [NSRange]? {
        let before = old as NSString, after = new as NSString
        var out: [NSRange] = []
        func add(_ range: NSRange) {
            let lines = after.lineRange(for: range)
            if lines.length > 0, !out.contains(lines) { out.append(lines) }
        }
        var start = 0, oldEnd = before.length, newEnd = after.length
        let same = before.isEqual(to: new)
        if !same {
            var a = [unichar](repeating: 0, count: before.length), b = [unichar](repeating: 0, count: after.length)
            before.getCharacters(&a, range: NSRange(location: 0, length: a.count))
            after.getCharacters(&b, range: NSRange(location: 0, length: b.count))
            while start < a.count, start < b.count, a[start] == b[start] { start += 1 }
            while oldEnd > start, newEnd > start, a[oldEnd - 1] == b[newEnd - 1] { oldEnd -= 1; newEnd -= 1 }
            let was = before.substring(with: before.lineRange(for: NSRange(location: start, length: oldEnd - start)))
            let changed = after.lineRange(for: NSRange(location: start, length: newEnd - start))
            // abrir ou fechar um bloco de código muda tudo o que vem depois
            if was.contains("```") || after.substring(with: changed).contains("```") { return nil }
            add(changed)
            // o respiro de um título depende da linha de cima
            if NSMaxRange(changed) < after.length { add(NSRange(location: NSMaxRange(changed), length: 0)) }
        }
        if same, oldCursor.map({ before.lineRange(for: $0) }) == cursor.map({ after.lineRange(for: $0) }) {
            return []
        }
        if let cursor, NSMaxRange(cursor) <= after.length { add(cursor) }
        if let oldCursor, NSMaxRange(oldCursor) <= before.length {
            // onde a antiga linha do cursor foi parar
            func moved(_ at: Int) -> Int { at <= start ? at : at >= oldEnd ? at + newEnd - oldEnd : min(at, newEnd) }
            let from = moved(oldCursor.location), to = moved(NSMaxRange(oldCursor))
            add(NSRange(location: from, length: max(0, to - from)))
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
