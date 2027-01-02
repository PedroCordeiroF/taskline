import Foundation

/// O pouco de Markdown que o Estúdio entende, linha a linha.
public enum Markdown {
    public struct Block: Identifiable, Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case heading(Int)
            case paragraph
            case bullet
            case quote
            /// Item local da nota.
            case check(Bool)
            /// Item promovido a tarefa de verdade (`[[task:slug]]`).
            case task(slug: String, done: Bool)
            case code(language: String)
            case drawing(path: String)
            /// `![legenda](caminho)` ou `![[foto.png]]`.
            case image(path: String, alt: String)
            case table([[String]])
            /// `/tabela` ou `/board`: tarefas ligadas, só onde a pessoa pedir.
            case tasks(board: Bool)
            case divider
        }
        /// Número da primeira linha no corpo (serve para marcar e promover).
        public var id: Int
        public var kind: Kind
        public var text: String
        /// Só para tabelas: o alinhamento de cada coluna, também na leitura.
        public var aligns: [MarkdownTable.Align] = []
    }

    public struct Segment: Equatable, Sendable {
        public var text: String
        public var highlight: Highlight?
        public var link: String?
        public init(_ text: String, highlight: Highlight? = nil, link: String? = nil) {
            self.text = text
            self.highlight = highlight
            self.link = link
        }
    }

    private static func check(_ line: String) -> (done: Bool, rest: String)? {
        let t = line.trimmingCharacters(in: .whitespaces)
        for (mark, done) in [("- [ ]", false), ("- [x]", true), ("- [X]", true)] where t.hasPrefix(mark) {
            return (done, t.dropFirst(mark.count).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private static func taskMark(_ text: String) -> (slug: String, rest: String)? {
        guard text.hasPrefix("[[task:"), let end = text.range(of: "]]") else { return nil }
        let slug = String(text[text.index(text.startIndex, offsetBy: 7)..<end.lowerBound])
        return (slug, text[end.upperBound...].trimmingCharacters(in: .whitespaces))
    }

    static let imageTypes = ["png", "jpg", "jpeg", "gif", "webp", "heic"]

    /// A linha inteira é uma imagem.
    static func image(_ line: String) -> (path: String, alt: String)? {
        if line.hasPrefix("![["), line.hasSuffix("]]") {
            let inner = line.dropFirst(3).dropLast(2).split(separator: "|", omittingEmptySubsequences: false)
            let path = String(inner.first ?? "")
            guard imageTypes.contains((path as NSString).pathExtension.lowercased()) else { return nil }
            return (path, "")
        }
        guard line.hasPrefix("!["), line.hasSuffix(")"), let middle = line.range(of: "](") else { return nil }
        let alt = String(line[line.index(line.startIndex, offsetBy: 2)..<middle.lowerBound])
        var path = String(line[middle.upperBound..<line.index(before: line.endIndex)])
        if let space = path.range(of: " \"") { path = String(path[..<space.lowerBound]) }
        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "<> "))
        guard !path.isEmpty, !path.contains(")") else { return nil }
        return (path, alt)
    }

    /// A tela pede o mesmo texto várias vezes a cada tecla; ele só é lido uma vez.
    public static func blocks(_ body: String) -> [Block] {
        blocksMemo.value(body) { parseBlocks($0) }
    }

    private static let blocksMemo = TextMemo<[Block]>()
    private static let linksMemo = KeyedMemo<[String]>(limit: 24_000_000)
    private static let taskLinksMemo = KeyedMemo<[(line: Int, slug: String, done: Bool, title: String)]>(limit: 24_000_000)

    /// Quantas cercas ``` abrem linha antes de `end`, sem quebrar o texto inteiro em linhas.
    static func fences(_ text: NSString, before end: Int) -> Int {
        var count = 0, from = 0
        while from < end {
            let hit = text.range(of: "```", options: .literal, range: NSRange(location: from, length: end - from))
            guard hit.location != NSNotFound else { break }
            let line = text.lineRange(for: NSRange(location: hit.location, length: 0))
            let lead = text.substring(with: NSRange(location: line.location, length: hit.location - line.location))
            if lead.allSatisfy(\.isWhitespace) { count += 1 }
            from = NSMaxRange(line)
        }
        return count
    }

    private static func parseBlocks(_ body: String) -> [Block] {
        let lines = body.components(separatedBy: "\n")
        var out: [Block] = []
        var i = 0
        while i < lines.count {
            let line = lines[i], t = line.trimmingCharacters(in: .whitespaces)
            let start = i
            i += 1
            if t.isEmpty { continue }
            if t.hasPrefix("```") {
                var code: [String] = []
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[i])
                    i += 1
                }
                i += 1
                out.append(Block(id: start, kind: .code(language: String(t.dropFirst(3))), text: code.joined(separator: "\n")))
            } else if t.hasPrefix("|") {
                var rows = [t]
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    rows.append(lines[i].trimmingCharacters(in: .whitespaces))
                    i += 1
                }
                let cells = rows.enumerated()
                    .filter { !($0.offset == 1 && NoteParts.isDivider($0.element)) }
                    .map { MarkdownTable.split($0.element).map(MarkdownTable.shown) }
                var block = Block(id: start, kind: .table(cells), text: "")
                if rows.count > 1, NoteParts.isDivider(rows[1]) { block.aligns = MarkdownTable.aligns(divider: rows[1]) }
                out.append(block)
            } else if t == "/tabela" || t == "/board" {
                out.append(Block(id: start, kind: .tasks(board: t == "/board"), text: ""))
            } else if t == "---" {
                out.append(Block(id: start, kind: .divider, text: ""))
            } else if t.hasPrefix("#"), let space = t.firstIndex(of: " "), t[..<space].allSatisfy({ $0 == "#" }) {
                out.append(Block(id: start, kind: .heading(t[..<space].count), text: String(t[t.index(after: space)...])))
            } else if let item = check(t) {
                if let task = taskMark(item.rest) {
                    out.append(Block(id: start, kind: .task(slug: task.slug, done: item.done), text: task.rest))
                } else {
                    out.append(Block(id: start, kind: .check(item.done), text: item.rest))
                }
            } else if t.hasPrefix("- ") {
                out.append(Block(id: start, kind: .bullet, text: String(t.dropFirst(2))))
            } else if t.hasPrefix("> ") {
                out.append(Block(id: start, kind: .quote, text: String(t.dropFirst(2))))
            } else if let image = image(t) {
                out.append(Block(id: start, kind: .image(path: image.path, alt: image.alt), text: ""))
            } else if t.hasPrefix("![["), t.hasSuffix("]]") {
                out.append(Block(id: start, kind: .drawing(path: String(t.dropFirst(3).dropLast(2))), text: ""))
            } else {
                out.append(Block(id: start, kind: .paragraph, text: t))
            }
        }
        return out
    }

    /// Trechos de uma linha: marca-texto `=={w}assim==` e links `[[Título]]`.
    public static func segments(_ text: String) -> [Segment] {
        // linha sem marca nenhuma, o caso comum: não precisa andar letra por letra
        if !text.contains("[["), !text.contains("==") { return text.isEmpty ? [] : [Segment(text)] }
        var out: [Segment] = []
        var plain = ""
        var rest = Substring(text)
        func flush() {
            if !plain.isEmpty { out.append(Segment(plain)) }
            plain = ""
        }
        while !rest.isEmpty {
            if rest.hasPrefix("=="), let end = rest.dropFirst(2).range(of: "=="), end.lowerBound > rest.dropFirst(2).startIndex {
                var inner = rest[rest.index(rest.startIndex, offsetBy: 2)..<end.lowerBound]
                var kind = Highlight.focus
                if inner.count > 3, inner.first == "{", inner.dropFirst(2).first == "}",
                   let k = Highlight(rawValue: String(inner.dropFirst().prefix(1))) {
                    kind = k
                    inner = inner.dropFirst(3)
                }
                flush()
                out.append(Segment(String(inner), highlight: kind))
                rest = rest[end.upperBound...]
            } else if rest.hasPrefix("[["), let end = rest.range(of: "]]") {
                let name = String(rest[rest.index(rest.startIndex, offsetBy: 2)..<end.lowerBound])
                flush()
                out.append(Segment(name, link: name))
                rest = rest[end.upperBound...]
            } else {
                plain.append(rest.removeFirst())
            }
        }
        flush()
        return out
    }

    /// A linha sem as marcas `=={a}…==` e `[[…]]`, para diff e prévias.
    public static func plain(_ text: String) -> String {
        segments(text).map(\.text).joined()
    }

    /// A linha sem imagens (`![[…]]`, `![…](…)` e o resto `!assets/…`), para trechos e prévias.
    public static func withoutImages(_ line: String) -> String {
        if line.trimmingCharacters(in: CharacterSet(charactersIn: ">-* \t")).hasPrefix("!assets/") { return "" }
        return line.replacingOccurrences(of: #"!\[\[[^\]]*\]\]|!\[[^\]]*\]\([^)]*\)"#, with: "",
                                         options: .regularExpression)
    }

    /// Primeiro texto corrido da nota, sem títulos nem imagens.
    public static func excerpt(_ body: String) -> String {
        // linha a linha: quase sempre a resposta está no começo da nota
        var rest = Substring(body)
        while !rest.isEmpty {
            let end = rest.utf8.firstIndex(of: 10)
            let line = String(rest[..<(end ?? rest.endIndex)])
            rest = end.map { rest[rest.utf8.index(after: $0)...] } ?? ""
            if line.hasPrefix("#") { continue }
            let trimmed = withoutImages(line).trimmingCharacters(in: CharacterSet(charactersIn: ">-* \t"))
            let text = plain(trimmed).trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { return String(text.prefix(160)) }
        }
        return ""
    }

    /// Títulos citados com `[[...]]` (tarefas promovidas ficam de fora).
    public static func links(_ body: String) -> [String] {
        guard body.utf8.count > 1, body.contains("[[") else { return [] }
        return linksMemo.value(body) { parseLinks($0) }
    }

    private static func parseLinks(_ body: String) -> [String] {
        var fenced = false
        return body.components(separatedBy: "\n").flatMap { line -> [String] in
            // exemplo dentro de bloco de código não é link
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fenced.toggle() }
            return fenced || !line.contains("[[") ? [] : segments(line).compactMap(\.link)
        }
        .filter { !$0.hasPrefix("task:") }
    }

    public static func taskLinks(_ body: String) -> [(line: Int, slug: String, done: Bool, title: String)] {
        guard body.contains("[[task:") else { return [] }
        return taskLinksMemo.value(body) { text in
            blocks(text).compactMap { block in
                if case .task(let slug, let done) = block.kind { return (block.id, slug, done, block.text) }
                return nil
            }
        }
    }

    private static func edit(_ body: String, line: Int, _ change: (String) -> String) -> String {
        var lines = body.components(separatedBy: "\n")
        guard lines.indices.contains(line) else { return body }
        lines[line] = change(lines[line])
        return lines.joined(separator: "\n")
    }

    private static func mark(_ line: String, done: Bool) -> String {
        guard check(line) != nil, let open = line.firstIndex(of: "[") else { return line }
        var out = line
        let inside = out.index(after: open)
        out.replaceSubrange(inside...inside, with: done ? "x" : " ")
        return out
    }

    public static func toggle(_ body: String, line: Int) -> String {
        edit(body, line: line) { l in check(l).map { mark(l, done: !$0.done) } ?? l }
    }

    /// Item local vira referência a uma tarefa de verdade.
    public static func promote(_ body: String, line: Int, slug: String) -> String {
        edit(body, line: line) { l in
            guard let item = check(l), taskMark(item.rest) == nil else { return l }
            let indent = l.prefix { $0 == " " || $0 == "\t" }
            return "\(indent)- [\(item.done ? "x" : " ")] [[task:\(slug)]] \(item.rest)"
        }
    }

    /// Desfazer a promoção: a linha volta a ser um item local.
    public static func demote(_ body: String, slug: String) -> String {
        body.replacingOccurrences(of: "[[task:\(slug)]] ", with: "")
            .replacingOccurrences(of: "[[task:\(slug)]]", with: "")
    }

    /// Espelha na nota o estado da tarefa.
    public static func mirror(_ body: String, done: [String: Bool]) -> String {
        var out = body
        for link in taskLinks(body) {
            if let value = done[link.slug], value != link.done { out = edit(out, line: link.line) { mark($0, done: value) } }
        }
        return out
    }

    /// Passa o marca-texto na primeira ocorrência do trecho; se já estiver marcado, troca a cor.
    public static func highlight(_ body: String, line: Int, text: String, kind: Highlight?) -> String {
        guard !text.isEmpty else { return body }
        return edit(body, line: line) { l in
            var clean = l
            for k in Highlight.allCases { clean = clean.replacingOccurrences(of: "=={\(k.rawValue)}\(text)==", with: text) }
            clean = clean.replacingOccurrences(of: "==\(text)==", with: text)
            guard let kind, let found = clean.range(of: text) else { return clean }
            return clean.replacingCharacters(in: found, with: "=={\(kind.rawValue)}\(text)==")
        }
    }
}

/// Lembra o resultado dos últimos textos lidos. Seguro entre threads.
final class TextMemo<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(text: String, value: Value)] = []

    func value(_ text: String, _ make: (String) -> Value) -> Value {
        // o texto vindo do editor é do sistema: convertido uma vez, comparar e ler ficam baratos
        var key = text
        key.makeContiguousUTF8()
        // texto curto sai mais barato ler de novo do que guardar
        guard key.utf8.count > 512 else { return make(key) }
        lock.lock()
        let found = entries.first { Self.same($0.text, key) }?.value
        lock.unlock()
        if let found { return found }
        let value = make(key)
        lock.lock()
        entries.insert((key, value), at: 0)
        if entries.count > 4 { entries.removeLast() }
        lock.unlock()
        return value
    }

    /// Byte a byte, em bloco (sem a comparação Unicode de `==`).
    private static func same(_ a: String, _ b: String) -> Bool {
        guard a.utf8.count == b.utf8.count else { return false }
        return a.utf8.withContiguousStorageIfAvailable { x in
            b.utf8.withContiguousStorageIfAvailable { y in memcmp(x.baseAddress!, y.baseAddress!, x.count) == 0 }
        } == true
    }
}
