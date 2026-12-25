import XCTest
@testable import TasklineCore

final class CoreTests: XCTestCase {
    private let today = Day("2030-03-13")  // quarta-feira
    private let projects = [Project(name: "Casa", color: "mint"), Project(name: "Site novo", color: "blue")]

    private func parse(_ text: String) -> QuickCapture.Result {
        QuickCapture.parse(text, today: today, projects: projects)
    }

    func testCaptureFullExample() {
        let r = parse("Revisar contrato qua 14h 1h #casa !alta")
        XCTAssertEqual(r.title, "Revisar contrato")
        XCTAssertEqual(r.day, today)
        XCTAssertEqual(r.minute, 14 * 60)
        XCTAssertEqual(r.durationMin, 60)
        XCTAssertEqual(r.priority, .high)
        XCTAssertEqual(r.projectID, projects[0].id)
        let task = r.task(today: today)
        XCTAssertEqual(task.scheduledAt, today.date(minute: 840))
        XCTAssertNil(task.dueDate)
    }

    func testCaptureDatesDeadlineAndRecurrence() {
        XCTAssertEqual(parse("Pagar amanhã").task(today: today).dueDate, Day("2030-03-14"))
        XCTAssertEqual(parse("Enviar até sexta").deadline, Day("2030-03-15"))
        XCTAssertEqual(parse("Enviar até sexta-feira").title, "Enviar")
        XCTAssertEqual(parse("Regar plantas toda semana").recurUnit, .weeks)
        XCTAssertEqual(parse("Ligar 30m #sitenovo").durationMin, 30)
        XCTAssertEqual(parse("Ligar 30m #sitenovo").projectID, projects[1].id)
        XCTAssertEqual(parse("Consulta 12/03 9:30").day, Day("2031-03-12"))
        XCTAssertEqual(parse("Consulta 12/03 9:30").minute, 570)
        XCTAssertEqual(parse("Treino 1h30").durationMin, 90)
    }

    func testCapturePlainTextAndIgnoredChip() {
        XCTAssertEqual(parse("Comprar 2 pães para o time").title, "Comprar 2 pães para o time")
        let r = QuickCapture.parse("Ler sobre hoje", today: today, ignoring: ["hoje"])
        XCTAssertEqual(r.title, "Ler sobre hoje")
        XCTAssertNil(r.day)
        XCTAssertEqual(parse("x #nada").unknownProject, "nada")
    }

    func testOnlyFiveHighWithoutDateAreVisible() {
        var tasks = (1...7).map { TaskItem(title: "alta \($0)", priority: .high) }
        tasks.append(TaskItem(title: "vence", dueDate: today))
        let urgent = Urgency.urgent(tasks, today: today)
        XCTAssertEqual(urgent.visible.count, 6)
        XCTAssertEqual(urgent.visible.first?.title, "vence")
        XCTAssertEqual(urgent.hidden.count, 2)
    }

    func testBriefingTaskIsNotDuplicatedAndProposalUndo() {
        var s = Demo.snapshot(today: today)
        let count = s.tasks.count
        s.apply(.taskFromBriefing(date: today, ref: "demo-a", projectID: nil, localTaskID: UUID()))
        s.apply(.taskFromBriefing(date: today, ref: "demo-a", projectID: nil, localTaskID: UUID()))
        XCTAssertEqual(s.tasks.count, count + 1)
        let proposal = s.proposals[1]
        s.apply(.decideProposal(id: proposal.id, accept: true, edit: nil, localTaskID: UUID()))
        XCTAssertEqual(s.liveTasks.count, count + 2)
        s.apply(.undoProposal(id: proposal.id))
        XCTAssertEqual(s.liveTasks.count, count + 1)
        XCTAssertEqual(s.proposals[1].status, .pending)
    }

    func testPatchClearsAndCompletes() {
        var s = Snapshot()
        let task = TaskItem(title: "a", dueDate: today)
        s.apply(Mutation.add(.tasks, task)!)
        let id = task.id.uuidString.lowercased()
        s.apply(.patch(.tasks, id: id, ["due_date": .null, "status": .string("done")]))
        XCTAssertNil(s.tasks[0].dueDate)
        XCTAssertNotNil(s.tasks[0].completedAt)
        s.apply(.patch(.tasks, id: id, ["status": .string("todo")]))
        XCTAssertNil(s.tasks[0].completedAt)
    }

    func testSuggestNeverOverlapsAndOnlyProposes() {
        let s = Demo.snapshot(today: today)
        let agenda = s.agenda(on: today)
        let suggestions = Planner.suggest(tasks: s.tasks, agenda: agenda, day: today, notBefore: today.date(minute: 480))
        XCTAssertEqual(suggestions.count, 3)
        for item in suggestions {
            let end = item.start.addingTimeInterval(Double(item.minutes) * 60)
            XCTAssertFalse(agenda.contains { $0.start < end && item.start < $0.end })
        }
    }

    func testMetricsUseIntervalUnion() {
        let tasks = (0..<2).map { _ -> TaskItem in
            var t = TaskItem(title: "bloco")
            t.scheduledAt = today.date(minute: 600)
            t.durationMin = 60
            return t
        }
        XCTAssertEqual(Planner.metrics(tasks: tasks, today: today, weeks: 1).plannedMinutes, 60)
    }

    func testRecurrenceMonthEndInDemo() {
        var t = TaskItem(title: "mensal", dueDate: Day("2030-01-31"))
        t.recurInterval = 1
        t.recurUnit = .months
        XCTAssertEqual(Snapshot().nextOccurrence(of: t, today: Day("2030-01-31"))?.dueDate, Day("2030-02-28"))
    }

    func testDatesFromPostgres() {
        XCTAssertNotNil(TLJSON.date(from: "2030-03-13T10:00:00.123456+00:00"))
        XCTAssertNotNil(TLJSON.date(from: "2030-03-13T10:00:00+00:00"))
        XCTAssertEqual(TLJSON.date(from: "2030-03-13T10:00:00-03:00"), today.date(minute: 600))
    }

    func testSHA256() {
        XCTAssertEqual(SHA256.hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testMirrorNeverCarriesPrivateFields() throws {
        let event = LocalEvent(externalID: "x", calendarKey: "w", title: "Assunto", start: today.date(), end: today.date(minute: 60),
                               location: "Sala", url: URL(string: "https://example.com"), notes: "nota")
        let busy = CalendarMirror.events(from: [event], modes: ["w": .busy])
        let text = String(data: try TLJSON.encoder.encode(busy), encoding: .utf8)!
        XCTAssertEqual(busy.first?.title, "Ocupado")
        for secret in ["Assunto", "Sala", "example.com", "nota"] { XCTAssertFalse(text.contains(secret)) }
    }
}

final class ChangesTests: XCTestCase {
    func testOnlyChangedFieldsAndNullForRemoved() {
        let old = TaskItem(title: "a", dueDate: Day("2030-01-01"))
        var new = old
        new.title = "b"
        new.dueDate = nil
        XCTAssertEqual(new.changes(from: old), ["title": .string("b"), "due_date": .null])
        XCTAssertTrue(old.changes(from: old).isEmpty)
    }
}
