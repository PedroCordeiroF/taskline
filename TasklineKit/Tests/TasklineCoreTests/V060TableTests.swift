import XCTest
@testable import TasklineCore

final class V060TableTests: XCTestCase {
    func testColumnFloorFitsLongestWord() throws {
        let table = try XCTUnwrap(MarkdownTable("| Responsável | Nota |\n| --- | --- |\n| Eu | " + String(repeating: "palavra ", count: 30) + "|"))
        XCTAssertGreaterThanOrEqual(table.floorWidths()[0], 112)
        XCTAssertGreaterThanOrEqual(table.widths(available: 200, wrap: true)[0], 112)
    }

    typealias Cell = MarkdownTable.Cell

    func testRoundTripKeepsAlignmentPipesAndLineBreaks() throws {
        let source = "| Item | Valor |\n| :--- | ---: |\n| a \\| b | um<br>dois |"
        let table = try XCTUnwrap(MarkdownTable(source))
        XCTAssertEqual(table.aligns, [.left, .right])
        XCTAssertEqual(table[Cell(1, 0)], "a | b")
        XCTAssertEqual(table[Cell(1, 1)], "um\ndois")
        XCTAssertEqual(table.markdown, source)
        // o resto do app continua vendo duas colunas
        guard case .table(let rows)? = Markdown.blocks(source).first?.kind else { return XCTFail("sem tabela") }
        XCTAssertEqual(rows, [["Item", "Valor"], ["a | b", "um\ndois"]])
        XCTAssertTrue(NoteParts.split(table.markdown).contains { $0.isMedia })
    }

    func testRowsAndColumnsNeverBreakTheGrid() throws {
        var table = try XCTUnwrap(MarkdownTable("| A |\n| --- |\n| 1 |"))
        table.removeRow(1)
        table.removeColumn(0)
        XCTAssertEqual(table.rowCount, 2)
        XCTAssertEqual(table.columnCount, 1)
        table.insertRow(at: 0)
        XCTAssertEqual(table[Cell(0, 0)], "A")
        table.insertColumn(at: 0)
        XCTAssertEqual(table.markdown, "|  | A |\n| --- | --- |\n|  |  |\n|  | 1 |")
    }

    func testKeyboardWalksAndOpensRows() {
        var table = MarkdownTable(cells: [["A", "B"], ["1", "2"]])
        XCTAssertEqual(table.next(after: Cell(1, 0)), Cell(1, 1))
        XCTAssertEqual(table.next(after: Cell(1, 1)), Cell(2, 0))
        XCTAssertEqual(table.rowCount, 3)
        XCTAssertEqual(table.previous(before: Cell(2, 0)), Cell(1, 1))
        XCTAssertEqual(table.previous(before: Cell(0, 0)), Cell(0, 0))
        XCTAssertEqual(table.below(Cell(2, 1)), Cell(3, 1))
        XCTAssertEqual(table.rowCount, 4)
    }

    func testSortUnderstandsNumbersAndKeepsEmptyLast() {
        var table = MarkdownTable(cells: [["N"], ["10"], [""], ["2"], ["1.000,5"]])
        table.sort(column: 0, ascending: true)
        XCTAssertEqual(table.cells.map { $0[0] }, ["N", "2", "10", "1.000,5", ""])
        table.sort(column: 0, ascending: false)
        XCTAssertEqual(table.cells.map { $0[0] }, ["N", "1.000,5", "10", "2", ""])
    }

    func testPasteSpreadsheetAndCSV() {
        XCTAssertNil(MarkdownTable.delimited("uma frase, com vírgula"))
        XCTAssertEqual(MarkdownTable.delimited("a\tb\n1\t2\n"), [["a", "b"], ["1", "2"]])
        XCTAssertEqual(MarkdownTable.delimited("nome;nota\n\"Silva; A\";\"diz \"\"oi\"\"\""),
                       [["nome", "nota"], ["Silva; A", "diz \"oi\""]])
        XCTAssertEqual(MarkdownTable.delimited("x, y", lenient: true), [["x", "y"]])
        var table = MarkdownTable(cells: [["A"], [""]])
        table.paste([["1", "2"], ["3", "4"]], at: Cell(1, 0))
        XCTAssertEqual(table.cells, [["A", ""], ["1", "2"], ["3", "4"]])
    }

    func testWidthsFitWhenWrappingAndGrowWhenScrolling() {
        let long = String(repeating: "palavra ", count: 30)
        let table = MarkdownTable(cells: [["Id", "Descrição", "Obs"], ["1", long, long]])
        let wrapped = table.widths(available: 600, wrap: true)
        XCTAssertEqual(wrapped.reduce(0, +), 600, accuracy: 0.5)
        XCTAssertEqual(wrapped[0], MarkdownTable.minimumWidth)
        XCTAssertGreaterThan(table.widths(available: 600, wrap: false).reduce(0, +), 600)
        XCTAssertEqual(table.widths(available: 600, custom: [0, 200], wrap: true)[1], 200)
    }
}

final class V060PrintTests: XCTestCase {
    func testPrintGoesToTheEndAndItsTextStaysAQuote() {
        let body = PrintCapture.appending(to: "# Dia\n\n", link: "assets/a.png", text: "- [ ] pagar\n\n[[x]]")
        XCTAssertEqual(body, "# Dia\n\n![](assets/a.png)\n\n> - [ ] pagar\n> [ [x]]\n")
        XCTAssertFalse(Markdown.blocks(body).contains { if case .check = $0.kind { return true } else { return false } })
        XCTAssertEqual(PrintCapture.appending(to: "", link: "a.png", text: nil), "![](a.png)\n")
    }

    func testPrintIsRefusedOnlyInDemo() {
        XCTAssertNotNil(PrintCapture.refusal(demo: true))
        XCTAssertNil(PrintCapture.refusal(demo: false))
    }

    func testMeasuredFloorsWinAndCrowdedTableGivesLongTextRoom() {
        let table = MarkdownTable("| Etapa | Responsável | O que falta |\n| --- | --- | --- |\n| Desenho | Ana | Conferir cores nos temas claros e escuros antes de fechar a direção |")!
        let widths = table.widths(available: 300, wrap: true, floors: [92, 130, 90])
        XCTAssertEqual(widths[1], 130)
        XCTAssertEqual(widths[2], MarkdownTable.readingWidth)
        XCTAssertGreaterThanOrEqual(widths[0], 92)
    }
}
