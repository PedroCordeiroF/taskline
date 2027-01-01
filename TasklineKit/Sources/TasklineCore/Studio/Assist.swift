import Foundation

/// O que o `[[` sugere enquanto a pessoa escreve. Posições em UTF-16, como no editor.
public enum LinkSuggest {
    public struct Item: Identifiable, Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case note, project, task, create }
        public var id: String
        public var kind: Kind
        public var title: String
        /// Pasta à direita; o caminho inteiro quando o título se repete.
        public var detail: String
        public var isPrivate: Bool
        /// Texto que entra no lugar de `[[…`.
        public var insert: String
    }

    /// `[[algo` aberto antes do cursor, na mesma linha e fora de bloco de código.
    public static func query(in text: String, cursor: Int) -> (start: Int, query: String)? {
        let ns = text as NSString
        guard cursor >= 2, cursor <= ns.length else { return nil }
        let lineStart = ns.lineRange(for: NSRange(location: cursor, length: 0)).location
        let line = ns.substring(with: NSRange(location: lineStart, length: cursor - lineStart))
        guard let open = line.range(of: "[[", options: .backwards) else { return nil }
        let typed = String(line[open.upperBound...])
        guard !typed.contains("]"), !typed.contains("["), typed.utf16.count <= 60, !typed.hasPrefix("task:") else { return nil }
        guard Markdown.fences(ns, before: lineStart) % 2 == 0 else { return nil }
        return (cursor - typed.utf16.count - 2, typed)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
    }

    /// Notas, projetos e tarefas que combinam, e no fim "Criar nota".
    /// Numa nota compartilhada as privadas vão para o fim; no Demo nunca aparecem.
    public static func items(_ query: String, docs: [StudioDoc], projects: [(name: String, folder: String)],
                             tasks: [String], current: String, demo: Bool, limit: Int = 8) -> [Item] {
        let wanted = fold(query.trimmingCharacters(in: .whitespaces))
        func score(_ title: String) -> Int? {
            if wanted.isEmpty { return 1 }
            let value = fold(title)
            if value.hasPrefix(wanted) { return 0 }
            return value.contains(wanted) ? 1 : nil
        }
        let sharedNote = docs.first { $0.id == current }.map { !$0.isPrivate } ?? true
        var found: [(Item, Int, Int)] = []
        var titles: [String: Int] = [:]
        for doc in docs { titles[StudioDoc.slug(doc.title), default: 0] += 1 }

        for (order, doc) in docs.enumerated() {
            guard doc.id != current, doc.folder != .templates, !(demo && doc.isPrivate), let rank = score(doc.title) else { continue }
            let repeated = (titles[StudioDoc.slug(doc.title)] ?? 0) > 1
            let path = doc.id.hasSuffix(".md") ? String(doc.id.dropLast(3)) : doc.id
            let folder = (doc.directory as NSString).lastPathComponent
            let detail = doc.isPrivate ? "privada" : repeated ? path : folder
            let item = Item(id: doc.id, kind: .note, title: doc.title, detail: detail, isPrivate: doc.isPrivate,
                            insert: Wikilink.link(to: doc, docs: docs))
            found.append((item, (doc.isPrivate && sharedNote ? 10 : 0) + rank * 2, order))
        }
        let noteNames = Set(docs.map { StudioDoc.slug($0.title) })
        for (order, project) in projects.enumerated() where !noteNames.contains(StudioDoc.slug(project.name)) {
            guard let rank = score(project.name) else { continue }
            let item = Item(id: "projeto:" + project.folder, kind: .project, title: project.name, detail: "Projeto",
                            isPrivate: false, insert: "[[\(project.name)]]")
            found.append((item, rank * 2 + 1, order))
        }
        var seen = noteNames
        for (order, task) in tasks.enumerated() where !task.contains(where: { "[]|#".contains($0) }) {
            guard let rank = score(task), seen.insert(StudioDoc.slug(task)).inserted else { continue }
            let item = Item(id: "tarefa:" + task, kind: .task, title: task, detail: "Tarefa", isPrivate: false,
                            insert: "[[\(task)]]")
            found.append((item, rank * 2 + 1, order))
        }
        let name = query.trimmingCharacters(in: .whitespaces)
        let exact = docs.contains { StudioDoc.slug($0.title) == StudioDoc.slug(name) }
        let canCreate = !name.isEmpty && !exact && !name.contains { "[]|#/".contains($0) }
        var out = found.sorted { ($0.1, $0.2) < ($1.1, $1.2) }.prefix(max(0, limit - (canCreate ? 1 : 0))).map(\.0)
        if canCreate {
            out.append(Item(id: "criar", kind: .create, title: name, detail: "", isPrivate: false, insert: "[[\(name)]]"))
        }
        return out
    }
}

/// Uma troca no texto do editor (entra no desfazer do próprio editor).
public struct TextEdit: Equatable, Sendable {
    public var range: NSRange
    public var text: String
    /// Seleção depois da troca.
    public var selection: NSRange

    public init(range: NSRange, text: String, selection: NSRange) {
        self.range = range
        self.text = text
        self.selection = selection
    }
}

/// Os botões da barra de seleção.
public enum TextFormat {
    public enum LineStyle: String, CaseIterable, Sendable {
        case paragraph, h1, h2, h3, bullet, numbered, check

        public var title: String {
            switch self {
            case .paragraph: return "Texto"
            case .h1: return "Título 1"
            case .h2: return "Título 2"
            case .h3: return "Título 3"
            case .bullet: return "Lista"
            case .numbered: return "Lista numerada"
            case .check: return "Checklist"
            }
        }
    }

    /// Envolve a seleção com o sinal; se já estiver envolvida, tira.
    public static func wrap(_ text: String, _ range: NSRange, open: String, close: String) -> TextEdit {
        let ns = text as NSString
        let o = (open as NSString).length, c = (close as NSString).length
        // sem seleção (barra do teclado): os sinais entram com o cursor no meio; no meio deles, saem
        if range.length == 0 {
            let at = range.location
            if at >= o, at + c <= ns.length,
               ns.substring(with: NSRange(location: at - o, length: o)) == open,
               ns.substring(with: NSRange(location: at, length: c)) == close {
                return TextEdit(range: NSRange(location: at - o, length: o + c), text: "",
                                selection: NSRange(location: at - o, length: 0))
            }
            return TextEdit(range: range, text: open + close, selection: NSRange(location: at + o, length: 0))
        }
        // espaços e quebras das pontas ficam de fora, senão o Markdown não vale
        var start = range.location, end = NSMaxRange(range)
        func blank(_ i: Int) -> Bool { [" ", "\n", "\t"].contains(ns.substring(with: NSRange(location: i, length: 1))) }
        while start < end, blank(start) { start += 1 }
        while end > start, blank(end - 1) { end -= 1 }
        let inner = NSRange(location: start, length: end - start)
        let chosen = ns.substring(with: inner)
        if start >= o, end + c <= ns.length,
           ns.substring(with: NSRange(location: start - o, length: o)) == open,
           ns.substring(with: NSRange(location: end, length: c)) == close {
            return TextEdit(range: NSRange(location: start - o, length: inner.length + o + c), text: chosen,
                            selection: NSRange(location: start - o, length: inner.length))
        }
        // em várias linhas, cada uma é envolvida (depois do marcador de lista)
        let wrapped = chosen.components(separatedBy: "\n").map { line -> String in
            let prefix = String(line.prefix(line.count - strip(line).count))
            let body = String(line.dropFirst(prefix.count))
            return body.isEmpty ? line : prefix + open + body + close
        }.joined(separator: "\n")
        let length = (wrapped as NSString).length
        let single = !chosen.contains("\n")
        return TextEdit(range: inner, text: wrapped,
                        selection: single ? NSRange(location: start + o, length: inner.length) : NSRange(location: start, length: length))
    }

    /// A linha sem o marcador de título, lista ou checklist.
    private static func strip(_ line: String) -> String {
        let indent = line.prefix { $0 == " " || $0 == "\t" }
        let rest = line.dropFirst(indent.count)
        for marker in ["- [ ] ", "- [x] ", "- [X] ", "- ", "* ", "> ", "### ", "## ", "# ", "#### "] where rest.hasPrefix(marker) {
            return String(rest.dropFirst(marker.count))
        }
        let digits = rest.prefix { $0.isNumber }
        if !digits.isEmpty, rest.dropFirst(digits.count).hasPrefix(". ") { return String(rest.dropFirst(digits.count + 2)) }
        return String(rest)
    }

    /// Troca o tipo das linhas tocadas pela seleção.
    public static func lines(_ text: String, _ range: NSRange, style: LineStyle) -> TextEdit {
        let ns = text as NSString
        var whole = ns.lineRange(for: range)
        if whole.length > 0, ns.substring(with: NSRange(location: NSMaxRange(whole) - 1, length: 1)) == "\n" { whole.length -= 1 }
        var number = 0
        let out = ns.substring(with: whole).components(separatedBy: "\n").map { line -> String in
            if line.trimmingCharacters(in: .whitespaces).isEmpty { return line }
            let indent = String(line.prefix { $0 == " " || $0 == "\t" })
            let body = strip(line)
            number += 1
            switch style {
            case .paragraph: return indent + body
            case .h1: return "# " + body
            case .h2: return "## " + body
            case .h3: return "### " + body
            case .bullet: return indent + "- " + body
            case .numbered: return indent + "\(number). " + body
            case .check: return indent + "- [ ] " + body
            }
        }.joined(separator: "\n")
        return TextEdit(range: whole, text: out,
                        selection: NSRange(location: whole.location, length: (out as NSString).length))
    }
}

/// Que linhas do texto podem virar tarefa.
public enum LineTasks {
    /// Onde fica "Virar tarefa" no Mac: logo depois do fim do texto da linha, sempre no mesmo lugar.
    /// Sem espaço para o botão inteiro, sobra só o ícone, para não cobrir o que está escrito.
    /// Lado do botão só com o ícone.
    public static let compactButton: CGFloat = 28

    public static func buttonPlace(textEnd: CGFloat, width: CGFloat, button: CGFloat) -> (x: CGFloat, compact: Bool) {
        if textEnd + 12 + button <= width { return (textEnd + 12, false) }
        return (min(textEnd + 6, width - compactButton), true)
    }

    /// Itens de checklist com texto e ainda sem tarefa, tocados pela seleção. Números a partir de 0.
    public static func eligible(_ text: String, _ range: NSRange) -> [Int] {
        let ns = text as NSString
        guard NSMaxRange(range) <= ns.length else { return [] }
        // só as linhas tocadas são lidas: ler a nota inteira a cada tecla pesava nas grandes
        let start = ns.lineRange(for: NSRange(location: range.location, length: 0)).location
        // seleção que termina no começo de uma linha não a inclui
        let end = range.length > 0 ? NSMaxRange(range) - 1 : range.location
        let stop = NSMaxRange(ns.lineRange(for: NSRange(location: end, length: 0)))
        let first = text.utf16.prefix(start).reduce(0) { $1 == 10 ? $0 + 1 : $0 }
        var fenced = Markdown.fences(ns, before: start) % 2 == 1
        var found: [Int] = []
        let lines = ns.substring(with: NSRange(location: start, length: stop - start)).components(separatedBy: "\n")
        for (offset, line) in lines.enumerated() {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                fenced.toggle()
            } else if !fenced, let block = Markdown.blocks(line).first, case .check = block.kind, !block.text.isEmpty {
                found.append(first + offset)
            }
        }
        return found
    }

    /// Rótulo da ação na barra do teclado.
    public static func barTitle(_ count: Int) -> String {
        count == 1 ? "Virar tarefa" : "Transformar em tarefas (\(count))"
    }

    /// Texto do item de checklist da linha; nil se não for um item local.
    public static func check(_ text: String, line: Int) -> String? {
        let lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(line), let block = Markdown.blocks(lines[line]).first, case .check = block.kind else { return nil }
        return block.text
    }
}

/// Onde o cursor vai parar quando o texto muda por fora (a tarefa entrou na linha, por exemplo).
public enum Caret {
    public static func moved(_ cursor: Int, from old: String, to new: String) -> Int {
        let a = Array(old.utf16), b = Array(new.utf16)
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        if cursor <= prefix { return cursor }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        if cursor >= a.count - suffix { return max(0, min(b.count, cursor + b.count - a.count)) }
        return min(cursor, b.count)
    }
}
