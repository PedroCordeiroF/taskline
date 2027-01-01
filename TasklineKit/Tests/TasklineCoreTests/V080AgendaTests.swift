import XCTest
@testable import TasklineCore

final class V080AgendaTests: XCTestCase {
    private let today = Day("2030-03-10")

    private func task(_ title: String, due: String? = nil, scheduled: String? = nil, project: UUID? = nil,
                      status: TaskStatus = .todo) -> TaskItem {
        var item = TaskItem(title: title, status: status, dueDate: due.map { Day($0) }, projectID: project)
        item.scheduledAt = scheduled.map { Day($0).date(minute: 600) }
        return item
    }

    func testBuckets() {
        XCTAssertEqual(TaskList.bucket(task("a", due: "2030-03-09"), today: today), .overdue)
        XCTAssertEqual(TaskList.bucket(task("a", due: "2030-03-09", scheduled: "2030-03-10"), today: today), .overdue)
        XCTAssertEqual(TaskList.bucket(task("a", due: "2030-03-10"), today: today), .today)
        XCTAssertEqual(TaskList.bucket(task("a", due: "2030-03-20", scheduled: "2030-03-10"), today: today), .today)
        XCTAssertEqual(TaskList.bucket(task("a", due: "2030-03-11"), today: today), .next)
        XCTAssertEqual(TaskList.bucket(task("a", scheduled: "2030-03-12"), today: today), .next)
        XCTAssertEqual(TaskList.bucket(task("a", scheduled: "2030-03-01"), today: today), .overdue)
        XCTAssertEqual(TaskList.bucket(task("a"), today: today), .undated)
    }

    func testEmptySectionsDisappearAndOrderIsKept() {
        let groups = TaskList.groups([task("sem"), task("zeta", due: "2030-03-10"),
                                      task("hora", scheduled: "2030-03-10")], today: today)
        XCTAssertEqual(groups.map(\.bucket), [.today, .undated])
        XCTAssertEqual(groups[0].tasks.map(\.title), ["hora", "zeta"])
    }

    func testModes() {
        var archived = task("arquivada")
        archived.archivedAt = Date()
        var deleted = task("apagada")
        deleted.deletedAt = Date()
        XCTAssertTrue(TaskList.includes(task("a"), .open))
        XCTAssertFalse(TaskList.includes(archived, .open))
        XCTAssertTrue(TaskList.includes(archived, .archive))
        XCTAssertTrue(TaskList.includes(task("a", status: .done), .archive))
        XCTAssertFalse(TaskList.includes(deleted, .archive))
    }

    func testNoProjectFilter() {
        let project = UUID()
        func facts(_ item: TaskItem) -> ItemFacts {
            ItemFacts(item, project: item.projectID == nil ? nil : "Casa", today: today)
        }
        let loose = task("solta"), inside = task("da casa", project: project)
        let done = task("feita", status: .done)
        var filter = PropertyFilter()
        filter.toggle("project", ItemFacts.noProject)
        XCTAssertTrue(filter.matches(facts(loose)))
        XCTAssertTrue(filter.matches(facts(done)))
        XCTAssertFalse(filter.matches(facts(inside)))
        var secret = facts(loose)
        secret.isPrivate = true
        XCTAssertFalse(filter.matchesForAssistant(secret))
        XCTAssertTrue(filter.matchesForAssistant(facts(loose)))

        filter.setNegated("project", true)
        XCTAssertFalse(filter.matches(facts(loose)))
        XCTAssertTrue(filter.matches(facts(inside)))
    }

    func testNoProjectComesFirstAndCombinesWithAssignee() {
        var mine = task("minha")
        mine.assignee = "eu"
        var theirs = task("do agente")
        theirs.assignee = "nira"
        let facts = [ItemFacts(mine, project: nil, today: today), ItemFacts(theirs, project: nil, today: today),
                     ItemFacts(task("casa"), project: "Casa", today: today)]
        var filter = PropertyFilter()
        XCTAssertEqual(filter.options("project", in: facts).map(\.value), [ItemFacts.noProject, "Casa"])
        XCTAssertEqual(filter.options("project", in: [facts[2]]).map(\.value), [ItemFacts.noProject, "Casa"])
        filter.toggle("project", ItemFacts.noProject)
        filter.toggle("assignee", Assignee.title("eu"))
        XCTAssertEqual(facts.filter(filter.matches).count, 1)
    }
}
