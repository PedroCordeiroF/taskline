import XCTest
@testable import TasklineCore

final class V080TableTests: XCTestCase {
    typealias Cell = MarkdownTable.Cell

    private func sample() -> MarkdownTable {
        MarkdownTable(cells: [["Etapa", "Quem"], ["Desenho", "Ana"], ["Código", "Bruno"]], aligns: [.left, .right])
    }

    func testDuplicateAndClearKeepTheGrid() {
        var table = sample()
        table.duplicateRow(0)
        XCTAssertEqual(table.cells[1], ["Etapa", "Quem"])
        table.duplicateColumn(1)
        XCTAssertEqual(table.aligns, [.left, .right, .right])
        table.clearColumn(2)
        XCTAssertEqual(table[Cell(0, 2)], "Quem")
        XCTAssertEqual(table[Cell(2, 2)], "")
        table.clearRow(2)
        XCTAssertEqual(table.cells[2], ["", "", ""])
        XCTAssertNotNil(MarkdownTable(table.markdown))
    }

    func testMoveKeepsHeaderAndAlignment() {
        var table = sample()
        table.moveRow(0, to: 1)
        XCTAssertEqual(table[Cell(0, 0)], "Etapa")
        table.moveRow(2, to: 1)
        XCTAssertEqual(table[Cell(1, 0)], "Código")
        table.moveColumn(1, to: 0)
        XCTAssertEqual(table.cells[0], ["Quem", "Etapa"])
        XCTAssertEqual(table.aligns, [.right, .left])
    }

    func testManualWidthsFollowTheirColumns() {
        var table = sample()
        var widths = [120.0, 200.0]
        table.apply(.insertColumn(0), widths: &widths)
        XCTAssertEqual(widths, [0, 120, 200])
        table.apply(.moveColumn(2, to: 0), widths: &widths)
        XCTAssertEqual(widths, [200, 0, 120])
        table.apply(.duplicateColumn(0), widths: &widths)
        XCTAssertEqual(widths, [200, 200, 0, 120])
        table.apply(.removeColumn(1), widths: &widths)
        XCTAssertEqual(widths, [200, 0, 120])
        table.apply(.sort(column: 2, ascending: true), widths: &widths)
        XCTAssertEqual(widths, [200, 0, 120])
    }

    func testFitFillsThePage() {
        let widths = MarkdownTable.fitted([100, 300], to: 800)
        XCTAssertEqual(widths, [200, 600])
        let tight = MarkdownTable.fitted([90, 900], to: 400)
        XCTAssertEqual(tight[0], MarkdownTable.minimumWidth)
        XCTAssertEqual(tight.reduce(0, +), 400, accuracy: 0.001)
    }

    func testCSVAndReadingAlignment() throws {
        var table = sample()
        table[Cell(1, 1)] = "Ana, \"A\""
        XCTAssertEqual(table.csv.components(separatedBy: "\n")[1], "Desenho,\"Ana, \"\"A\"\"\"")
        XCTAssertEqual(MarkdownTable.delimited(table.csv, lenient: true), table.cells)
        let block = try XCTUnwrap(Markdown.blocks("| a | b | c |\n| :--- | :---: | ---: |\n| 1 | 2 | 3 |").first)
        XCTAssertEqual(block.aligns, [.left, .center, .right])
    }
}
