import XCTest
@testable import TasklineCore

/// O que roda a cada tecla não pode crescer com a biblioteca nem com o tamanho da nota.
final class TypingCostTests: XCTestCase {
    private let note = "# Título\ntexto **forte**\n\n## Parte\n- [ ] item\n```\n# não é título\n```\n==marca== e [[nota]]\nfim"

    private func line(_ text: String, _ index: Int) -> NSRange {
        let lines = text.components(separatedBy: "\n")
        let location = lines.prefix(index).reduce(0) { $0 + $1.utf16.count + 1 }
        return NSRange(location: location, length: 0)
    }

    func testRegionSpansMatchTheWholeText() {
        let ns = note as NSString
        let all = MarkdownStyle.spans(note)
        for index in 0..<note.components(separatedBy: "\n").count {
            let region = ns.lineRange(for: line(note, index))
            let inside = all.filter { NSLocationInRange($0.range.location, region) }
            XCTAssertEqual(MarkdownStyle.spans(note, in: region), inside, "linha \(index)")
        }
    }

    func testTypingRepaintsOnlyTheLineAndTheOneBelow() {
        let new = note.replacingOccurrences(of: "texto", with: "textos")
        let old = line(note, 1), cursor = NSRange(location: old.location + 6, length: 0)
        let regions = MarkdownStyle.dirty(old: note, new: new, oldCursor: old, cursor: cursor)
        let ns = new as NSString
        XCTAssertEqual(regions, [ns.lineRange(for: line(new, 1)), ns.lineRange(for: line(new, 2))])
    }

    func testMovingTheCursorRepaintsBothLinesAndStayingRepaintsNothing() {
        let a = line(note, 1), b = line(note, 3), ns = note as NSString
        XCTAssertEqual(MarkdownStyle.dirty(old: note, new: note, oldCursor: a, cursor: b), [ns.lineRange(for: b), ns.lineRange(for: a)])
        XCTAssertEqual(MarkdownStyle.dirty(old: note, new: note, oldCursor: a, cursor: NSRange(location: a.location + 3, length: 0)), [])
        XCTAssertEqual(MarkdownStyle.dirty(old: note, new: note, oldCursor: nil, cursor: nil), [])
    }

    func testOpeningACodeBlockRepaintsEverything() {
        let new = note.replacingOccurrences(of: "texto", with: "```\ntexto")
        XCTAssertNil(MarkdownStyle.dirty(old: note, new: new, oldCursor: nil, cursor: nil))
        XCTAssertNil(MarkdownStyle.dirty(old: new, new: note, oldCursor: nil, cursor: nil))
    }

    func testLinkIndexAnswersManyTasksQuickly() {
        let docs = (0..<300).map { i in
            StudioDoc(id: "projects/p/nota-\(i).md", body: "# Nota \(i)\n" + String(repeating: "texto [[nota-1]]\n", count: 40)
                      + "- [ ] [[task:t\(i)]] item \(i)\n")
        }
        let tasks = (0..<300).map { i -> TaskItem in
            var task = TaskItem(title: "Tarefa \(i)")
            task.description = "ver [[nota-\(i)]]"
            task.externalRef = "t\(i)"
            return task
        }
        let start = Date()
        let index = LinkIndex(docs)
        for task in tasks { XCTAssertFalse(index.notes(of: task, refs: []).isEmpty) }
        _ = StudioGraph(docs: docs, tasks: tasks)
        print("LinkIndex + 300 tarefas + mapa: \(Date().timeIntervalSince(start)) s")
    }

    func testTaskLinkTableKeepsOrderAndNoticesChanges() {
        let docs = [StudioDoc(id: "projects/p/a.md", body: "# A\n- [ ] [[task:x]] item\n"), StudioDoc(id: "projects/p/b.md", body: "# B\n")]
        var cites = TaskItem(title: "Cita"); cites.description = "ver [[a]]"
        var promoted = TaskItem(title: "Promovida"); promoted.externalRef = "x"
        var gone = cites; gone.id = UUID(); gone.deletedAt = Date()
        let named = TaskItem(title: "Pelo Título")
        let tasks = [named, cites, gone, promoted]
        let index = LinkIndex(docs)
        let table = TaskLinkTable(index, tasks: tasks, refs: [:])
        XCTAssertEqual(table.linked(note: "projects/p/a.md", named: ["pelo-titulo"]).map(\.title), ["Pelo Título", "Cita", "Promovida"])
        XCTAssertEqual(table.linked(note: "projects/p/b.md", named: []), [])
        XCTAssertTrue(table.isCurrent(LinkIndex(docs), tasks: tasks, refs: [:]))
        XCTAssertFalse(table.isCurrent(index, tasks: [named], refs: [:]))
        XCTAssertFalse(table.isCurrent(index, tasks: tasks, refs: [named.id: ["b"]]))
        XCTAssertFalse(table.isCurrent(LinkIndex([docs[1]]), tasks: tasks, refs: [:]))
    }

    func testAgendasMatchesAgendaDayByDay() {
        let today = Day(date: Date())
        let snapshot = Demo.snapshot(today: today)
        let days = (-7..<14).map { today.adding(days: $0) }
        let all = snapshot.agendas(on: days)
        for day in days { XCTAssertEqual(all[day], snapshot.agenda(on: day)) }
        XCTAssertFalse(days.allSatisfy { all[$0]?.isEmpty ?? true })
    }

    func testVaultNoticesChangedFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = Vault(root: root)
        let id = UUID()
        try vault.write("tasks/a.md", "---\nid: \(id.uuidString)\n---\n\n[[um]]\n")
        var cache: [String: Vault.TaskRefEntry] = [:]
        XCTAssertEqual(vault.taskReferences(cache: &cache)[id], ["um"])
        let mark = vault.fingerprint()
        XCTAssertEqual(vault.fingerprint(), mark)
        XCTAssertEqual(vault.taskReferences(cache: &cache)[id], ["um"])
        try vault.write("tasks/a.md", "---\nid: \(id.uuidString)\n---\n\n[[um]] [[dois]]\n")
        XCTAssertNotEqual(vault.fingerprint(), mark)
        XCTAssertEqual(vault.taskReferences(cache: &cache)[id], ["um", "dois"])
        try FileManager.default.removeItem(at: root.appendingPathComponent("tasks/a.md"))
        XCTAssertNil(vault.taskReferences(cache: &cache)[id])
    }
}
