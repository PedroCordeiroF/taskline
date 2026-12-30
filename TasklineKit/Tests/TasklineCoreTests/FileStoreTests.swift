import Foundation
import XCTest
@testable import TasklineCore

final class FileStoreTests: XCTestCase {
    private var root: URL!
    private var store: FileStore { FileStore(Vault(root: root)) }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("kuroe-store-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func change(_ mutations: [Mutation], in snapshot: inout Snapshot) throws {
        let old = snapshot
        for m in mutations { snapshot.apply(m) }
        try store.commit(from: old, to: snapshot)
    }

    func testDemoRoundTrip() throws {
        let demo = Demo.snapshot(today: Day("2026-03-10"))
        XCTAssertGreaterThan(try store.addMissing(demo), 0)
        let loaded = store.load()
        XCTAssertEqual(Set(loaded.projects.map(\.id)), Set(demo.projects.map(\.id)))
        XCTAssertEqual(loaded.tasks.map(\.title), demo.tasks.map(\.title))
        XCTAssertEqual(loaded.tasks.map(\.projectID), demo.tasks.map(\.projectID))
        XCTAssertEqual(loaded.tasks.first?.color, "lilac")
        XCTAssertEqual(loaded.checklist.map(\.title), demo.checklist.map(\.title))
        XCTAssertEqual(loaded.attachments.map(\.url), demo.attachments.map(\.url))
        XCTAssertEqual(loaded.habitData?.habits.count, demo.habitData?.habits.count)
        XCTAssertEqual(loaded.habitData?.logs.count, demo.habitData?.logs.count)
        XCTAssertEqual(loaded.proposals.count, demo.proposals.count)
        XCTAssertEqual(loaded.events.count, demo.events.count)
        // nada a acrescentar na segunda vez
        XCTAssertEqual(try store.addMissing(demo), 0)
    }

    func testPatchChangesOnlyTouchedLinesAndKeepsUnknownOnes() throws {
        let id = "11111111-2222-4333-8444-555555555555"
        let original = """
        ---
        type: task
        id: "\(id)"
        title: "Exemplo"
        status: "todo"
        priority: "medium"
        meu_campo: "fica"
        recur_anchor: null
        due_date: null
        created_at: "2026-01-02 10:00:00.5+00"
        updated_at: "2026-01-02 10:00:00.5+00"
        ---

        Texto da tarefa.

        - [ ] isto é da descrição

        Fim.

        """
        try Vault(root: root).write("tasks/\(id).md", original)
        var s = store.load()
        XCTAssertEqual(s.tasks.count, 1)
        XCTAssertTrue(s.checklist.isEmpty)
        try change([.patch(.tasks, id: id, ["status": .string("done")])], in: &s)
        let text = try XCTUnwrap(Vault(root: root).source("tasks/\(id).md"))
        XCTAssertTrue(text.contains("status: \"done\""))
        XCTAssertTrue(text.contains("meu_campo: \"fica\""))
        XCTAssertTrue(text.contains("created_at: \"2026-01-02 10:00:00.5+00\""))
        XCTAssertFalse(text.contains("updated_at: \"2026-01-02 10:00:00.5+00\""))
        XCTAssertTrue(text.contains("completed_at: "))
        XCTAssertFalse(text.contains("location"))
        XCTAssertTrue(text.hasSuffix("Texto da tarefa.\n\n- [ ] isto é da descrição\n\nFim.\n"))
    }

    func testChecklistLinksAndColorLiveInTheFile() throws {
        var s = store.load()
        var task = TaskItem(title: "Com lista")
        task.description = "Descrição"
        try change([XCTUnwrap(Mutation.add(.tasks, task)),
                    XCTUnwrap(Mutation.add(.checklist, ChecklistItem(taskID: task.id, title: "Um", position: 1))),
                    XCTUnwrap(Mutation.add(.attachments, TaskAttachment(taskID: task.id, name: "Doc",
                                                                        url: "https://example.com/a_(b)")))], in: &s)
        try change([.patch(.checklist, id: s.checklist[0].id.uuidString, ["done": .bool(true)]),
                    .patch(.tasks, id: task.id.uuidString, ["color": .string("coral")])], in: &s)
        let text = try XCTUnwrap(Vault(root: root).source(TaskFile.path(task.id)))
        XCTAssertTrue(text.contains("color: \"coral\""))
        XCTAssertTrue(text.contains("- [x] Um"))
        let loaded = store.load()
        XCTAssertEqual(loaded.tasks.first?.description, "Descrição")
        XCTAssertEqual(loaded.checklist.first?.done, true)
        XCTAssertEqual(loaded.attachments.first?.url, "https://example.com/a_(b)")
    }

    func testProjectAndHabitChanges() throws {
        var s = store.load()
        let project = Project(name: "Projeto Exemplo", color: "mint")
        var habit = Habit(name: "Caminhar", createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        habit.weekdays = [1, 3]
        habit.frequency = .days
        s.habitData = HabitData()
        try change([XCTUnwrap(Mutation.add(.projects, project)), XCTUnwrap(Mutation.add(.habits, habit)),
                    .habitLog(habit: habit.id, date: Day("2026-02-03"), op: UUID(), delta: 1, set: nil,
                              skipped: nil, source: .manual)], in: &s)
        try change([.patch(.projects, id: project.id.uuidString, ["name": .string("Outro nome")])], in: &s)
        let loaded = store.load()
        XCTAssertEqual(loaded.projects.map(\.name), ["Outro nome"])
        XCTAssertEqual(loaded.habitData?.habits, [habit])
        XCTAssertEqual(loaded.habitData?.logs.first?.value, 1)
        XCTAssertNotNil(Vault(root: root).source("habits/log/2026-02.md"))
    }
}
