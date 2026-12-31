import XCTest
@testable import TasklineCore

final class V070AssigneeTests: XCTestCase {
    private func task(_ assignee: String? = nil, agent: String? = nil, state: AgentState? = nil) -> TaskItem {
        var task = TaskItem(title: "x")
        task.assignee = assignee
        task.agentName = agent
        task.agentState = state
        return task
    }

    func testWhoHoldsTheTask() {
        XCTAssertNil(task().holder)
        XCTAssertNil(task("eu").holder)
        XCTAssertNil(task("EU", agent: "karus").holder)
        XCTAssertEqual(task("karus").holder, "karus")
        XCTAssertEqual(task(agent: "nira").holder, "nira")
        XCTAssertEqual(task(agent: "nira", state: .awaitingOK).holder, "nira")
        // proposta aceita: veio de um agente, mas é minha
        XCTAssertNil(task(agent: "cos", state: .mine).holder)
    }

    func testScopes() {
        let mine = task("eu"), old = task(), theirs = task(agent: "Karus")
        XCTAssertEqual([mine, old, theirs].filter(AssigneeScope.mine.includes).count, 2)
        XCTAssertEqual([mine, old, theirs].filter(AssigneeScope.agent("karus").includes), [theirs])
        XCTAssertEqual([mine, old, theirs].filter(AssigneeScope.all.includes).count, 3)
    }

    func testStoredRoundTripAndFallback() {
        for scope in [AssigneeScope.all, .mine, .agent("nira")] {
            XCTAssertEqual(AssigneeScope(stored: scope.stored, fallback: .all), scope)
        }
        XCTAssertEqual(AssigneeScope(stored: "?", fallback: .mine), .mine)
    }

    func testEmptyListSaysWhatTheFilterHid() {
        let theirs = [task(agent: "nira"), task("karus")]
        XCTAssertEqual(AssigneeScope.mine.hiddenNote(theirs), "Nenhuma sua sem hora · 2 de agentes")
        XCTAssertEqual(AssigneeScope.agent("cos").hiddenNote(theirs), "Nenhuma de Cos sem hora · 2 de outros")
        XCTAssertNil(AssigneeScope.mine.hiddenNote([]))
        XCTAssertNil(AssigneeScope.mine.hiddenNote(theirs + [task("eu")]))
        XCTAssertNil(AssigneeScope.all.hiddenNote(theirs))
    }

    func testOptionsKeepTheChosenAgent() {
        let options = AssigneeScope.options([task("karus"), task(agent: "Karus")], selected: .agent("nira"))
        XCTAssertEqual(options, [.all, .mine, .agent("karus"), .agent("nira")])
    }

    func testCapturedTaskIsMine() {
        XCTAssertEqual(QuickCapture.parse("Comprar pão", today: Day("2026-01-05")).task(today: Day("2026-01-05")).assignee, Assignee.me)
    }
}
