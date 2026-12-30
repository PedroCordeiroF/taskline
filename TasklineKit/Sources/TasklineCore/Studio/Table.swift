import Foundation

/// Tabela GFM como grade (TL-17). A linha 0 é o cabeçalho; o arquivo continua Markdown puro.
/// Quebra de linha dentro da célula vira `<br>` e `|` vira `\|`.
public struct MarkdownTable: Equatable, Sendable {
    public enum Align: String, Equatable, Sendable, CaseIterable {
        case none, left, center, right

        var divider: String {
            switch self {
            case .none: return "---"
            case .left: return ":---"
            case .center: return ":---:"
            case .right: return "---:"
            }
        }
    }

    public struct Cell: Equatable, Hashable, Sendable {
        public var row: Int
        public var column: Int
        public init(_ row: Int, _ column: Int) {
            self.row = row
            self.column = column
        }
    }

    public private(set) var cells: [[String]]
    public private(set) var aligns: [Align]

    public var rowCount: Int { cells.count }
    public var columnCount: Int { aligns.count }

    public init(cells: [[String]], aligns: [Align] = []) {
        let width = max(cells.map(\.count).max() ?? 1, 1)
        var grid = cells.map { $0 + Array(repeating: "", count: width - $0.count) }
        // o editor precisa de cabeçalho e ao menos uma linha
        while grid.count < 2 { grid.append(Array(repeating: "", count: width)) }
        self.cells = grid
        self.aligns = Array((aligns + Array(repeating: .none, count: width)).prefix(width))
    }

    // MARK: ler e escrever

    /// Células de uma linha `| a | b |`, respeitando `\|`.
    static func split(_ line: String) -> [String] {
        var out: [String] = []
        var current = ""
        var escaped = false
        var t = Substring(line.trimmingCharacters(in: .whitespaces))
        if t.hasPrefix("|") { t = t.dropFirst() }
        for character in t {
            if escaped {
                if character != "|" { current.append("\\") }
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                out.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        if escaped { current.append("\\") }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty || out.isEmpty { out.append(current) }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func align(_ cell: String) -> Align? {
        guard cell.contains("-"), cell.allSatisfy({ "-:".contains($0) }) else { return nil }
        switch (cell.hasPrefix(":"), cell.hasSuffix(":")) {
        case (true, true): return .center
        case (true, false): return .left
        case (false, true): return .right
        default: return Align.none
        }
    }

    /// Texto visível de uma célula do arquivo.
    static func shown(_ cell: String) -> String {
        cell.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
    }

    public init?(_ source: String) {
        let lines = source.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 2 else { return nil }
        let divider = Self.split(lines[1]).map(Self.align)
        guard !divider.contains(where: { $0 == nil }) else { return nil }
        let rows = ([lines[0]] + lines.dropFirst(2)).map { Self.split($0).map(Self.shown) }
        self.init(cells: rows, aligns: divider.compactMap { $0 })
    }

    private static func written(_ cell: String) -> String {
        cell.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "<br>")
    }

    public var markdown: String {
        func line(_ values: [String]) -> String { "| " + values.joined(separator: " | ") + " |" }
        var out = [line(cells[0].map(Self.written)), line(aligns.map(\.divider))]
        out += cells.dropFirst().map { line($0.map(Self.written)) }
        return out.joined(separator: "\n")
    }

    // MARK: editar

    public subscript(_ cell: Cell) -> String {
        get { contains(cell) ? cells[cell.row][cell.column] : "" }
        set { if contains(cell) { cells[cell.row][cell.column] = newValue } }
    }

    public func contains(_ cell: Cell) -> Bool {
        cells.indices.contains(cell.row) && aligns.indices.contains(cell.column)
    }

    /// Nunca acima do cabeçalho.
    public mutating func insertRow(at index: Int) {
        cells.insert(Array(repeating: "", count: columnCount), at: min(max(index, 1), rowCount))
    }

    public mutating func removeRow(_ index: Int) {
        guard index > 0, index < rowCount, rowCount > 2 else { return }
        cells.remove(at: index)
    }

    public mutating func insertColumn(at index: Int) {
        let at = min(max(index, 0), columnCount)
        for row in cells.indices { cells[row].insert("", at: at) }
        aligns.insert(.none, at: at)
    }

    public mutating func removeColumn(_ index: Int) {
        guard aligns.indices.contains(index), columnCount > 1 else { return }
        for row in cells.indices { cells[row].remove(at: index) }
        aligns.remove(at: index)
    }

    public mutating func setAlign(_ align: Align, column: Int) {
        if aligns.indices.contains(column) { aligns[column] = align }
    }

    private static func number(_ text: String) -> Double? {
        var t = text.replacingOccurrences(of: "R$", with: "").replacingOccurrences(of: "%", with: "")
            .trimmingCharacters(in: .whitespaces)
        if t.contains(",") { t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        return Double(t)
    }

    /// Ordena as linhas (o cabeçalho fica); vazias sempre no fim.
    public mutating func sort(column: Int, ascending: Bool) {
        guard aligns.indices.contains(column) else { return }
        let body = cells.dropFirst().enumerated().sorted { a, b in
            let x = a.element[column], y = b.element[column]
            if x.isEmpty || y.isEmpty { return x.isEmpty == y.isEmpty ? a.offset < b.offset : y.isEmpty }
            let order: ComparisonResult
            if let m = Self.number(x), let n = Self.number(y) {
                order = m == n ? .orderedSame : m < n ? .orderedAscending : .orderedDescending
            } else {
                order = x.compare(y, options: [.caseInsensitive, .diacriticInsensitive, .numeric])
            }
            if order == .orderedSame { return a.offset < b.offset }
            return (order == .orderedAscending) == ascending
        }
        cells = [cells[0]] + body.map(\.element)
    }

    // MARK: teclado

    /// `Tab`: próxima célula; na última, abre uma linha.
    public mutating func next(after cell: Cell) -> Cell {
        if cell.column + 1 < columnCount { return Cell(cell.row, cell.column + 1) }
        if cell.row + 1 >= rowCount { insertRow(at: rowCount) }
        return Cell(cell.row + 1, 0)
    }

    /// `⇧Tab`: célula anterior.
    public func previous(before cell: Cell) -> Cell {
        if cell.column > 0 { return Cell(cell.row, cell.column - 1) }
        return cell.row > 0 ? Cell(cell.row - 1, columnCount - 1) : cell
    }

    /// `↩`: a de baixo; na última linha, abre outra.
    public mutating func below(_ cell: Cell) -> Cell {
        if cell.row + 1 >= rowCount { insertRow(at: rowCount) }
        return Cell(cell.row + 1, cell.column)
    }

    // MARK: colar

    /// Planilha copiada (TSV) ou CSV. Sem `lenient`, só o que é claramente uma grade,
    /// para uma frase com vírgulas continuar sendo frase.
    public static func delimited(_ text: String, lenient: Bool = false) -> [[String]]? {
        var source = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        while source.hasSuffix("\n") { source.removeLast() }
        guard !source.isEmpty else { return nil }
        if source.contains("\t") { return records(source, "\t") }
        let first = String(source.prefix { $0 != "\n" })
        let separator: Character = first.filter { $0 == ";" }.count >= first.filter { $0 == "," }.count && first.contains(";") ? ";" : ","
        let rows = records(source, separator)
        let width = rows.first?.count ?? 0
        guard width > 1 else { return nil }
        if lenient { return rows }
        return rows.count > 1 && rows.allSatisfy { $0.count == width } ? rows : nil
    }

    /// CSV com aspas: `"a, b"` é um campo, `""` é uma aspa.
    private static func records(_ text: String, _ separator: Character) -> [[String]] {
        var rows: [[String]] = [[]]
        var field = ""
        var quoted = false
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            if quoted {
                if c == "\"" {
                    let after = text.index(after: i)
                    if after < text.endIndex, text[after] == "\"" {
                        field.append("\"")
                        i = after
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(c)
                }
            } else if c == "\"", field.isEmpty {
                quoted = true
            } else if c == separator {
                rows[rows.count - 1].append(field.trimmingCharacters(in: .whitespaces))
                field = ""
            } else if c == "\n" {
                rows[rows.count - 1].append(field.trimmingCharacters(in: .whitespaces))
                rows.append([])
                field = ""
            } else {
                field.append(c)
            }
            i = text.index(after: i)
        }
        rows[rows.count - 1].append(field.trimmingCharacters(in: .whitespaces))
        return rows
    }

    /// Preenche a partir de `cell`, abrindo linhas e colunas que faltarem.
    public mutating func paste(_ rows: [[String]], at cell: Cell) {
        let width = rows.map(\.count).max() ?? 0
        while columnCount < cell.column + width { insertColumn(at: columnCount) }
        while rowCount < cell.row + rows.count { insertRow(at: rowCount) }
        for (r, row) in rows.enumerated() {
            for (c, value) in row.enumerated() { self[Cell(cell.row + r, cell.column + c)] = value }
        }
    }

    // MARK: larguras

    public static let minimumWidth = 88.0
    public static let maximumWidth = 360.0
    /// Largura de leitura de uma coluna de texto longo numa tabela que rola de lado.
    public static let readingWidth = 200.0

    /// Largura que cada coluna pede pelo texto (aproximação estável, igual no Mac e no iPhone).
    public func naturalWidths(character: Double = 7.4, padding: Double = 24) -> [Double] {
        (0..<columnCount).map { c in
            let longest = cells.flatMap { $0[c].components(separatedBy: "\n") }.map(\.count).max() ?? 0
            return min(max(Double(longest) * character + padding, Self.minimumWidth), Self.maximumWidth)
        }
    }

    /// O menor que cada coluna aceita sem partir palavra no meio (letra um pouco folgada: cabeçalho é negrito).
    public func floorWidths(character: Double = 8, padding: Double = 24) -> [Double] {
        (0..<columnCount).map { c in
            let longest = cells.flatMap { $0[c].split(whereSeparator: \.isWhitespace) }.map(\.count).max() ?? 0
            return min(max(Double(longest) * character + padding, Self.minimumWidth), Self.maximumWidth)
        }
    }

    /// Quebrando linha, a tabela cabe no espaço; rolando, cada coluna fica do tamanho do texto.
    /// Uma largura ajustada à mão (`custom`, 0 = automática) sempre vale.
    /// `floors`: a largura da maior palavra medida com a letra real, quando a tela sabe medir.
    public func widths(available: Double, custom: [Double] = [], wrap: Bool, floors measured: [Double]? = nil) -> [Double] {
        let floors = measured.map { $0.map { min(max($0, Self.minimumWidth), Self.maximumWidth) } } ?? floorWidths()
        var out = zip(naturalWidths(), floors).map { max($0, $1) }
        let fixed = out.indices.map { custom.indices.contains($0) && custom[$0] > 0 }
        for i in out.indices where fixed[i] { out[i] = max(custom[i], Self.minimumWidth) }
        guard wrap, available > 0 else { return out }
        let taken = out.indices.filter { fixed[$0] }.reduce(0) { $0 + out[$1] }
        // se nem as palavras cabem, a tabela vai rolar de qualquer jeito: texto longo ganha respiro
        if floors.indices.reduce(0, { $0 + (fixed[$1] ? out[$1] : floors[$1]) }) > available {
            return out.indices.map { fixed[$0] ? out[$0] : min(out[$0], max(floors[$0], Self.readingWidth)) }
        }
        var free = out.indices.filter { !fixed[$0] }
        var room = available - taken
        let wanted = free.reduce(0) { $0 + out[$1] }
        if wanted <= room || free.isEmpty { return out }
        // as colunas curtas ficam inteiras; as longas dividem o que sobra
        while !free.isEmpty {
            let share = room / Double(free.count)
            let small = free.filter { out[$0] <= share }
            if small.isEmpty {
                for i in free { out[i] = max(share, floors[i]) }
                break
            }
            for i in small { room -= out[i] }
            free.removeAll { small.contains($0) }
        }
        return out
    }
}
