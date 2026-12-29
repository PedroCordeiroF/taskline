import Foundation

/// Um Vim pequeno (opcional). Só texto e posição, sem tela: o editor aplica o resultado.
public struct VimEngine: Equatable, Sendable {
    public enum Mode: String, Sendable { case normal = "NORMAL", insert = "INSERT" }
    public enum Command: Equatable, Sendable { case save, undo }

    public struct Result: Equatable, Sendable {
        /// Troca a fazer no texto (posições UTF-16).
        public var range: NSRange?
        public var replacement = ""
        /// Onde o cursor fica depois da troca.
        public var cursor: Int
        public var command: Command?
    }

    public static let escape = "\u{1b}"
    public static let backspace = "\u{7f}"

    public var mode: Mode = .normal
    /// Primeira tecla de `dd` ou `yy`.
    public private(set) var pending = ""
    /// Linha de comando (`:w`), sem os dois-pontos; nil fora dela.
    public private(set) var commandLine: String?
    public private(set) var register = ""
    private var lineRegister = false

    public init() {}

    public var indicator: String { commandLine.map { ":" + $0 } ?? mode.rawValue }

    public mutating func toggleMode() {
        mode = mode == .normal ? .insert : .normal
        pending = ""
        commandLine = nil
    }

    /// Devolve nil quando a tecla deve seguir para o editor como sempre.
    public mutating func handle(_ key: String, text: String, cursor: Int) -> Result? {
        let ns = text as NSString
        let at = min(max(cursor, 0), ns.length)
        var result = Result(cursor: at)
        if mode == .insert {
            guard key == Self.escape else { return nil }
            mode = .normal
            // como no Vim, o cursor volta uma letra, sem sair da linha
            result.cursor = left(ns, at)
            return result
        }
        if let line = commandLine {
            switch key {
            case Self.escape: commandLine = nil
            case "\n", "\r":
                if line == "w" { result.command = .save }
                commandLine = nil
            case Self.backspace: commandLine = line.isEmpty ? nil : String(line.dropLast())
            default: commandLine = line + key
            }
            return result
        }
        let waiting = pending
        pending = ""
        let start = lineStart(ns, at), end = lineEnd(ns, at)
        if waiting == "d" || waiting == "y" {
            guard key == waiting else { return result }
            register = ns.substring(with: NSRange(location: start, length: end - start))
            lineRegister = true
            if key == "d" {
                // leva junto a quebra de linha (a de baixo, ou a de cima na última)
                var range = NSRange(location: start, length: end - start)
                if end < ns.length { range.length += 1 } else if start > 0 { range = NSRange(location: start - 1, length: range.length + 1) }
                result.range = range
                result.cursor = end < ns.length ? start : (start > 0 ? lineStart(ns, start - 1) : 0)
            }
            return result
        }
        switch key {
        case "h", Self.backspace: result.cursor = left(ns, at)
        case "l", " ": result.cursor = at < end ? NSMaxRange(ns.rangeOfComposedCharacterSequence(at: at)) : at
        case "0": result.cursor = start
        case "$": result.cursor = end > start ? ns.rangeOfComposedCharacterSequence(at: end - 1).location : start
        case "j":
            if end < ns.length { result.cursor = column(ns, lineAt: end + 1, at - start) }
        case "k":
            if start > 0 { result.cursor = column(ns, lineAt: lineStart(ns, start - 1), at - start) }
        case "i": mode = .insert
        case "a":
            mode = .insert
            result.cursor = at < end ? NSMaxRange(ns.rangeOfComposedCharacterSequence(at: at)) : at
        case "o":
            mode = .insert
            let next = MarkdownStyle.continuation(of: ns.substring(with: NSRange(location: start, length: end - start)))
            let insert = next.map { $0.clear ? "\n" : $0.insert } ?? "\n"
            result.range = NSRange(location: end, length: 0)
            result.replacement = insert
            result.cursor = end + (insert as NSString).length
        case "x":
            if at < end {
                let range = ns.rangeOfComposedCharacterSequence(at: at)
                register = ns.substring(with: range)
                lineRegister = false
                result.range = range
            }
        case "d", "y": pending = key
        case "p":
            guard !register.isEmpty || lineRegister else { break }
            if lineRegister {
                result.range = NSRange(location: end, length: 0)
                result.replacement = "\n" + register
                result.cursor = end + 1
            } else {
                let spot = at < end ? NSMaxRange(ns.rangeOfComposedCharacterSequence(at: at)) : at
                result.range = NSRange(location: spot, length: 0)
                result.replacement = register
                result.cursor = spot + (register as NSString).length - 1
            }
        case "u": result.command = .undo
        case ":": commandLine = ""
        default: break
        }
        // no modo normal nenhuma tecla escreve
        return result
    }

    private func lineStart(_ ns: NSString, _ at: Int) -> Int {
        var i = at
        while i > 0, ns.character(at: i - 1) != 10 { i -= 1 }
        return i
    }

    private func lineEnd(_ ns: NSString, _ at: Int) -> Int {
        var i = at
        while i < ns.length, ns.character(at: i) != 10 { i += 1 }
        return i
    }

    private func left(_ ns: NSString, _ at: Int) -> Int {
        at > lineStart(ns, at) ? ns.rangeOfComposedCharacterSequence(at: at - 1).location : at
    }

    private func column(_ ns: NSString, lineAt start: Int, _ offset: Int) -> Int {
        let spot = min(start + offset, lineEnd(ns, start))
        return spot < ns.length ? ns.rangeOfComposedCharacterSequence(at: spot).location : spot
    }
}
