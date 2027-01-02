import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import TasklineCore

/// 2030-03-13 é uma quarta-feira.
private let wednesday = Day("2030-03-13")

@MainActor
private final class Host: HabitHost {
    var snapshot = Snapshot()
    var display: Snapshot { snapshot }
    var now = wednesday.date(minute: 14 * 60)
    var today: Day { Day(date: now) }
    var localEvents: [LocalEvent] = []
    var habitDismissed: Set<String> = []
    var undo: [Mutation] = []
    var message = ""
    func perform(_ mutations: [Mutation]) { for m in mutations { snapshot.apply(m, now: now) } }
    func habitToast(_ text: String, undo: [Mutation]) { message = text; self.undo = undo }
}

private func habit(_ name: String, _ change: (inout Habit) -> Void = { _ in }) -> Habit {
    var h = Habit(name: name, createdAt: Day("2030-01-01").date(minute: 600))
    change(&h)
    return h
}

private let today = wednesday
private let water = habit("Água") { $0.kind = .count; $0.target = 8; $0.step = 1; $0.unit = "copos" }
private let read = habit("Ler") { $0.calendarMatchMode = .keyword; $0.calendarMatchValue = "leitura" }

@MainActor
private func host() -> Host {
    let h = Host()
    h.snapshot.habitData = HabitData(habits: [water, read])
    return h
}

private func event(_ title: String, from: Int, to: Int, id: String = "e1") -> LocalEvent {
    LocalEvent(externalID: id, calendarKey: "c", title: title, start: today.date(minute: from), end: today.date(minute: to))
}

/// No Linux o XCTest não descobre métodos `@MainActor`; cada teste entra no ator por dentro.
final class HabitTests: XCTestCase {
    func testTapUndoAndNeverATask() {
        MainActor.assumeIsolated {
            let h = host()
            h.tapHabit(water)
            XCTAssertEqual(h.habitData?.value(water, today), 1)
            XCTAssertEqual(h.message, "Água: 1/8 copos")
            h.perform(h.undo)
            XCTAssertEqual(h.habitData?.value(water, today), 0)
            h.tapHabit(read)
            XCTAssertTrue(h.habitData!.isDone(read, today))
            h.tapHabit(read)
            XCTAssertFalse(h.habitData!.isDone(read, today))
            XCTAssertTrue(h.snapshot.tasks.isEmpty)
        }
    }

    func testSameOperationCountsOnce() {
        MainActor.assumeIsolated {
            let h = host(), op = UUID()
            let add = Mutation.habitLog(habit: water.id, date: today, op: op, delta: 2, set: nil, skipped: nil, source: .manual)
            h.perform([add, add])
            XCTAssertEqual(h.habitData?.value(water, today), 2)
        }
    }

    func testSkipLeavesTheCountAndMarkingClearsIt() {
        MainActor.assumeIsolated {
            let h = host()
            h.toggleSkip(read)
            XCTAssertEqual(h.habitData?.summary(today).total, 1)
            h.tapHabit(read)
            XCTAssertFalse(h.habitData!.isSkipped(read, today))
            XCTAssertTrue(h.habitData!.isDone(read, today))
        }
    }

    func testOldRuleStillCountsForThePast() {
        MainActor.assumeIsolated {
            let h = host()
            var changed = read
            changed.frequency = .days
            changed.weekdays = [1]
            h.saveHabit(changed, isNew: false)
            let data = h.habitData!
            let now = data.habit(read.id)!
            XCTAssertTrue(data.isDue(now, Day("2030-03-12")))
            XCTAssertFalse(data.isDue(now, today))
        }
    }

    private func marks(_ habit: Habit, _ days: [String], skipped: [String] = []) -> HabitData {
        HabitData(habits: [habit],
                  logs: days.map { HabitLog(habitID: habit.id, date: Day($0), value: habit.target, target: habit.target) }
                    + skipped.map { HabitLog(habitID: habit.id, date: Day($0), target: habit.target, skipped: true) })
    }

    func testStreakKeepsGoingWhenTodayIsOpenAndOnDaysOff() {
        let data = marks(read, ["2030-03-08", "2030-03-09", "2030-03-11", "2030-03-12"], skipped: ["2030-03-10"])
        XCTAssertEqual(data.streak(read, today: today), 4)
        XCTAssertEqual(data.streakText(read, today: today), "4 dias seguidos")
        XCTAssertNil(marks(read, ["2030-03-12"]).streakText(read, today: today))
        XCTAssertEqual(marks(read, ["2030-03-10", "2030-03-12"]).streak(read, today: today), 1)
    }

    func testStreakOnlyCountsScheduledDaysAndRetroactiveMarks() {
        var gym = read
        gym.frequency = .days
        gym.weekdays = [1, 3]
        gym.ruleSince = Day("2029-01-01")
        // segundas e quartas; a quinta marcada "mesmo assim" não soma
        let data = marks(gym, ["2029-12-31", "2030-03-04", "2030-03-06", "2030-03-07", "2030-03-11"])
        XCTAssertEqual(data.streak(gym, today: today), 3)
        // antes da criação vale o que foi marcado
        let old = marks(read, ["2029-12-30", "2029-12-31", "2030-01-01"])
        XCTAssertEqual(old.streak(read, today: Day("2030-01-01")), 3)
    }

    func testWeeklyStreakCountsWeeksOnTarget() {
        var run = read
        run.frequency = .weekly
        run.timesPerWeek = 2
        run.ruleSince = Day("2030-01-01")
        let past = ["2030-02-25", "2030-02-27", "2030-03-04", "2030-03-08"]
        XCTAssertEqual(marks(run, past).streak(run, today: today), 2)
        XCTAssertEqual(marks(run, past + ["2030-03-11", "2030-03-12"]).streakText(run, today: today), "3 semanas seguidas")
    }

    func testFillingAGapShowsTheNewStreakAndDayOffKeepsIt() {
        let data = marks(read, ["2030-03-09", "2030-03-10", "2030-03-12"])
        XCTAssertEqual(data.streakPreview(read, Day("2030-03-11"), skip: false, today: today), "Completando: 1 → 4 dias seguidos")
        XCTAssertEqual(data.streakPreview(read, Day("2030-03-11"), skip: true, today: today), "Com folga: 3 dias seguidos")
        XCTAssertNil(data.streakPreview(read, Day("2030-03-01"), skip: false, today: today))
    }

    func testPastDayCanBeCountedAndSkippedWithUndo() {
        MainActor.assumeIsolated {
            let h = host(), day = Day("2030-03-11")
            h.adjustHabit(water, by: 1, on: day)
            XCTAssertEqual(h.habitData?.value(water, day), 1)
            XCTAssertEqual(h.habitData?.value(water, today), 0)
            h.toggleSkip(water, on: day)
            XCTAssertTrue(h.habitData!.isSkipped(water, day))
            h.perform(h.undo)
            XCTAssertFalse(h.habitData!.isSkipped(water, day))
            h.adjustHabit(water, by: 1, on: Day("2030-03-14"))
            XCTAssertEqual(h.habitData?.value(water, Day("2030-03-14")), 0)
        }
    }

    func testRhythmIgnoresSkipsAndTodayUntilDone() {
        MainActor.assumeIsolated {
            var data = HabitData(habits: [read], logs: (1...10).map {
                HabitLog(habitID: read.id, date: Day(String(format: "2030-03-%02d", $0)), value: 1)
            })
            data.logs.append(HabitLog(habitID: read.id, date: Day("2030-03-11"), skipped: true))
            XCTAssertEqual(data.rhythm(read, today: today), "10 de 11 dias em março")
        }
    }

    func testWeeklyRhythmUsesLastFourWeeks() {
        MainActor.assumeIsolated {
            let gym = habit("Treino") { $0.frequency = .weekly; $0.timesPerWeek = 2 }
            let done = ["2030-02-11", "2030-02-13", "2030-03-04", "2030-03-06"]
            let data = HabitData(habits: [gym], logs: done.map { HabitLog(habitID: gym.id, date: Day($0), value: 1) })
            XCTAssertEqual(data.rhythm(gym, today: today), "2 de 4 semanas na meta")
        }
    }

    func testCalendarOnlySuggestsAfterTheEventEnds() {
        MainActor.assumeIsolated {
            let h = host()
            h.localEvents = [event("Clube de LEITURA", from: 780, to: 900)]
            XCTAssertNil(h.habitSuggestion(read))
            h.localEvents = [event("Clube de LEITURA", from: 720, to: 795)]
            XCTAssertNotNil(h.habitSuggestion(read))
            h.runHabitAutoComplete()
            XCTAssertFalse(h.habitData!.isDone(read, today), "automático vem desligado")
            h.acceptSuggestion(read)
            XCTAssertTrue(h.habitData!.isDone(read, today))
        }
    }

    func testCanceledEventAndDismissedSuggestionStayQuiet() {
        MainActor.assumeIsolated {
            let h = host()
            h.localEvents = [event("Canceled: leitura", from: 600, to: 660)]
            XCTAssertNil(h.habitSuggestion(read))
            h.localEvents = [event("Leitura", from: 600, to: 660)]
            h.dismissSuggestions(read)
            XCTAssertNil(h.habitSuggestion(read))
        }
    }

    func testAutoCompleteRunsOnceAndRespectsUnmark() {
        MainActor.assumeIsolated {
            var auto = read
            auto.calendarAutoComplete = true
            let h = host()
            h.snapshot.habitData = HabitData(habits: [auto])
            h.localEvents = [event("Leitura", from: 600, to: 660), event("Leitura", from: 600, to: 660, id: "e2")]
            h.runHabitAutoComplete()
            XCTAssertTrue(h.habitData!.isDone(auto, today))
            h.tapHabit(auto)
            h.runHabitAutoComplete()
            XCTAssertFalse(h.habitData!.isDone(auto, today))
        }
    }

    func testBookingUsesFreeTimeAndCreatesNoTask() {
        MainActor.assumeIsolated {
            let h = host()
            h.now = today.date(minute: 9 * 60)
            var snapshot = h.snapshot
            snapshot.events = [CalendarEvent(eventKey: "k", title: "Reunião", startsAt: today.date(minute: 540),
                                             endsAt: today.date(minute: 600), allDay: false)]
            h.snapshot = snapshot
            h.toggleBooking(read)
            XCTAssertEqual(h.habitBlocks(on: today).first?.start, today.date(minute: 600))
            XCTAssertTrue(h.snapshot.tasks.isEmpty)
            XCTAssertFalse(h.habitData!.isDone(read, today))
            h.toggleBooking(read)
            XCTAssertTrue(h.habitBlocks(on: today).isEmpty)
        }
    }

    func testOldCacheAndMissingTablesHideHabits() throws {
        let old = try TLJSON.object(Snapshot())
        XCTAssertNil(try TLJSON.value(Snapshot.self, from: old).habitData)
        var empty = Snapshot()
        empty.apply(.habitLog(habit: water.id, date: today, op: UUID(), delta: 1, set: nil, skipped: nil, source: .manual))
        XCTAssertNil(empty.habitData)
    }

    func testDatabaseRowsDecode() throws {
        let json = """
        [{"id":"00000000-0000-0000-0000-000000000101","name":"Ler","color":"blue","kind":"check","target":1,"unit":null,
        "step":1,"frequency":"daily","weekdays":null,"times_per_week":null,"suggested_min":30,"position":0,
        "rule_since":"2030-03-01","previous_rules":[],"calendar_match_mode":"none","calendar_match_value":null,
        "calendar_auto_complete":false,"archived_at":null,"created_at":"2030-03-01T12:00:00.123456+00:00",
        "updated_at":"2030-03-01T12:00:00+00:00"}]
        """
        XCTAssertEqual(try TLJSON.decoder.decode([Habit].self, from: Data(json.utf8)).first?.name, "Ler")
        let log = """
        [{"habit_id":"00000000-0000-0000-0000-000000000101","date":"2030-03-13","value":1,"target":1,"skipped":false,
        "source":"manual","block_start":null,"block_min":null,"applied_ops":["00000000-0000-0000-0000-000000000001"],
        "updated_at":"2030-03-13T12:00:00+00:00"}]
        """
        XCTAssertEqual(try TLJSON.decoder.decode([HabitLog].self, from: Data(log.utf8)).first?.appliedOps.count, 1)
    }
}
