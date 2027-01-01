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

    public mutating func duplicateRow(_ index: Int) {
        guard index >= 0, index < rowCount else { return }
        cells.insert(cells[index], at: max(index + 1, 1))
    }

    public mutating func duplicateColumn(_ index: Int) {
        guard aligns.indices.contains(index) else { return }
        for row in cells.indices { cells[row].insert(cells[row][index], at: index + 1) }
        aligns.insert(aligns[index], at: index + 1)
    }

    public mutating func clearRow(_ index: Int) {
        guard cells.indices.contains(index) else { return }
        cells[index] = Array(repeating: "", count: columnCount)
    }

    /// Limpa o conteúdo; o nome da coluna fica.
    public mutating func clearColumn(_ index: Int) {
        guard aligns.indices.contains(index) else { return }
        for row in cells.indices.dropFirst() { cells[row][index] = "" }
    }

    /// O cabeçalho não sai do lugar.
    public mutating func moveRow(_ index: Int, to target: Int) {
        guard index > 0, index < rowCount, target > 0, target < rowCount, index != target else { return }
        let row = cells.remove(at: index)
        cells.insert(row, at: target)
    }

    public mutating func moveColumn(_ index: Int, to target: Int) {
        guard aligns.indices.contains(index), aligns.indices.contains(target), index != target else { return }
        for row in cells.indices {
            let value = cells[row].remove(at: index)
            cells[row].insert(value, at: target)
        }
        let align = aligns.remove(at: index)
        aligns.insert(align, at: target)
    }

    /// Uma mudança de estrutura, aplicada junto nas larguras ajustadas à mão.
    public enum Edit: Equatable, Sendable {
        case insertRow(Int), removeRow(Int), duplicateRow(Int), clearRow(Int), moveRow(Int, to: Int)
        case insertColumn(Int), removeColumn(Int), duplicateColumn(Int), clearColumn(Int), moveColumn(Int, to: Int)
        case align(Align, column: Int)
        case sort(column: Int, ascending: Bool)
    }

    public mutating func apply(_ edit: Edit, widths: inout [Double]) {
        let before = columnCount
        var sized = widths
        if sized.count < before { sized += Array(repeating: 0, count: before - sized.count) }
        switch edit {
        case .insertRow(let i): insertRow(at: i)
        case .removeRow(let i): removeRow(i)
        case .duplicateRow(let i): duplicateRow(i)
        case .clearRow(let i): clearRow(i)
        case .moveRow(let i, let j): moveRow(i, to: j)
        case .insertColumn(let i):
            let at = min(max(i, 0), before)
            insertColumn(at: at)
            sized.insert(0, at: at)
        case .removeColumn(let i):
            removeColumn(i)
            if columnCount < before { sized.remove(at: i) }
        case .duplicateColumn(let i):
            duplicateColumn(i)
            if columnCount > before { sized.insert(sized[i], at: i + 1) }
        case .clearColumn(let i): clearColumn(i)
        case .moveColumn(let i, let j):
            if aligns.indices.contains(i), aligns.indices.contains(j), i != j {
                moveColumn(i, to: j)
                let width = sized.remove(at: i)
                sized.insert(width, at: j)
            }
        case .align(let align, let column): setAlign(align, column: column)
        case .sort(let column, let ascending): sort(column: column, ascending: ascending)
        }
        widths = sized.contains { $0 > 0 } ? sized : []
    }

    // MARK: copiar

    public var csv: String {
        func field(_ value: String) -> String {
            guard value.contains(where: { ",;\"\n".contains($0) }) else { return value }
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return cells.map { $0.map(field).joined(separator: ",") }.joined(separator: "\n")
    }

    /// Alinhamentos da linha divisória (`|:---|---:|`).
    public static func aligns(divider line: String) -> [Align] {
        split(line).map { align($0) ?? .none }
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

    /// "Ajustar à largura da página": as colunas repartem o espaço na proporção que já têm.
    public static func fitted(_ widths: [Double], to available: Double) -> [Double] {
        let total = widths.reduce(0, +)
        guard available > 0, total > 0 else { return widths }
        var out = widths
        var free = Array(widths.indices)
        var room = available
        // quem ficaria menor que o mínimo para no mínimo; o resto divide o que sobra
        while !free.isEmpty {
            let sum = free.reduce(0) { $0 + widths[$1] }
            let small = free.filter { widths[$0] / sum * room < minimumWidth }
            if small.isEmpty {
                for i in free { out[i] = widths[i] / sum * room }
                break
            }
            for i in small {
                out[i] = minimumWidth
                room -= minimumWidth
            }
            free.removeAll { small.contains($0) }
        }
        return out
    }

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
