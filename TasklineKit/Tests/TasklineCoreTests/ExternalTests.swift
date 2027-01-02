import XCTest
@testable import TasklineCore

/// No Linux o XCTest não descobre métodos `@MainActor`; quem precisa entra no ator por dentro.
final class ExternalTests: XCTestCase {
    private var vault: Vault!

    override func setUpWithError() throws {
        vault = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent("kuroe-" + UUID().uuidString))
        try FileManager.default.createDirectory(at: vault.root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: vault.root) }

    private func link(_ text: String) -> DeepLink? { DeepLink(URL(string: text)!) }

    func testDeepLinksAreOnlyTheAllowedOnes() {
        let id = UUID()
        XCTAssertEqual(link("kuroe://today"), .today)
        XCTAssertEqual(link("kuroe://daily"), .daily)
        XCTAssertEqual(link("kuroe://tasks"), .tasks)
        XCTAssertEqual(link("kuroe://habits"), .habits)
        XCTAssertEqual(link("kuroe://task/\(id.uuidString.lowercased())"), .task(id))
        for bad in ["kuroe://open?note=human%2Fa.md", "kuroe://today?x=1", "kuroe://task/abc", "kuroe://task",
                    "kuroe://daily/x", "kuroe://tasks/x", "kuroe://habits?day=1", "kuroe://delete", "https://today"] {
            XCTAssertNil(link(bad), bad)
        }
    }

    private func note(_ path: String, _ body: String, visibility: String? = nil) throws {
        var meta = Frontmatter()
        meta["type"] = .text("note")
        if let visibility { meta["visibility"] = .text(visibility) }
        try vault.write(StudioDoc(id: path, meta: meta, body: body))
    }

    private func entries() -> [SpotlightEntry] {
        SpotlightIndex.entries(vault: vault, docs: vault.docs(), tasks: FileStore(vault).load().tasks)
    }

    func testSpotlightNeverSeesPrivateContent() throws {
        try note("projects/a/publica.md", "# Pública\nplano aberto\n![](../../human/assets/x.png)\nver [[Segredo]] e human/y\n")
        try note("human/segredo.md", "# Segredo\nsenha do cofre\n")
        try note("projects/a/fechada.md", "# Fechada\nsó minha\n", visibility: "private")
        try note("projects/a/fechada2.md", "# Fechada dois\n", visibility: "Private")
        let found = entries()
        XCTAssertEqual(found.map(\.id), ["doc:projects/a/publica.md"])
        XCTAssertEqual(found[0].summary, "Pública plano aberto")
    }

    func testSpotlightRemovesWhenNoteTurnsPrivateMovesOrDies() throws {
        try note("projects/a/n.md", "# N\n")
        let before = Dictionary(uniqueKeysWithValues: entries().map { ($0.id, $0) })
        try note("projects/a/n.md", "# N\n", visibility: "private")
        XCTAssertEqual(SpotlightIndex.changes(from: before, to: entries()).remove, ["doc:projects/a/n.md"])
        try note("projects/a/n.md", "# N\n")
        XCTAssertTrue(SpotlightIndex.changes(from: before, to: entries()).add.isEmpty)
        try vault.remove("projects/a/n.md")
        XCTAssertEqual(SpotlightIndex.changes(from: before, to: entries()).remove, ["doc:projects/a/n.md"])
    }

    func testCaptureCreatesTaskOrPrivateNote() throws {
        try MainActor.assumeIsolated {
            let actions = ExternalActions(vault: vault)
            XCTAssertEqual(try actions.capture("revisar contrato"), "Tarefa criada")
            XCTAssertEqual(FileStore(vault).load().tasks.map(\.title), ["revisar contrato"])
            XCTAssertEqual(try actions.capture("ideia solta", asNote: true), "Nota criada")
            XCTAssertEqual(try actions.capture("ideia solta", asNote: true), "Nota criada")
            XCTAssertEqual(vault.docs().map(\.id).sorted(), ["human/ideia-solta-2.md", "human/ideia-solta.md"])
            XCTAssertThrowsError(try actions.capture("   "))
            XCTAssertEqual(entries().map(\.title), ["revisar contrato"])
        }
    }

    func testImageGoesToPrivateFolderForPrivateNotes() throws {
        try MainActor.assumeIsolated {
            let actions = ExternalActions(vault: vault)
            try actions.addImage(Data([1, 2, 3]), ext: "png", text: "texto lido")
            let daily = vault.read("human/diario/\(actions.today.value).md")!
            XCTAssertTrue(daily.body.contains("](../assets/imagem-"), daily.body)
            XCTAssertTrue(daily.body.contains("> texto lido"))
            XCTAssertFalse(FileManager.default.fileExists(atPath: vault.location("assets")!.path))
            try note("projects/a/n.md", "# Aberta\n")
            try actions.addImage(Data([1]), ext: "png", note: "aberta")
            XCTAssertTrue(vault.read("projects/a/n.md")!.body.contains("](assets/imagem-"))
            XCTAssertThrowsError(try actions.addImage(Data([1]), ext: "png", note: "não existe"))
            XCTAssertTrue(entries().allSatisfy { !$0.summary.contains("texto lido") })
        }
    }

    func testCheckInNeverUnchecks() throws {
        try MainActor.assumeIsolated {
            let example = Demo.snapshot(today: Day(date: Date()))
            _ = try vault.mirror(example.projects)
            try FileStore(vault).addMissing(example)
            let actions = ExternalActions(vault: vault)
            let habit = try XCTUnwrap(actions.habits().first { $0.kind != .count })
            _ = try actions.checkIn(habit.id)
            XCTAssertTrue(FileStore(vault).load().habitData!.isDone(habit, actions.today))
            XCTAssertTrue(try actions.checkIn(habit.id).contains("já estava feito"))
            XCTAssertTrue(FileStore(vault).load().habitData!.isDone(habit, actions.today))
            XCTAssertThrowsError(try actions.checkIn(UUID()))
        }
    }

    func testCheckInPastDayOnly() throws {
        try MainActor.assumeIsolated {
            let example = Demo.snapshot(today: Day(date: Date()))
            _ = try vault.mirror(example.projects)
            try FileStore(vault).addMissing(example)
            let actions = ExternalActions(vault: vault)
            let data = try XCTUnwrap(FileStore(vault).load().habitData)
            let past = (1...60).map { actions.today.adding(days: -$0) }
            let open = actions.habits().lazy.flatMap { habit in past.map { (habit, $0) } }
                .first { data.isDue($0.0, $0.1) && !data.isDone($0.0, $0.1) }
            let (habit, day) = try XCTUnwrap(open)
            _ = try actions.checkIn(habit.id, on: day)
            XCTAssertTrue(FileStore(vault).load().habitData!.isDone(habit, day))
            XCTAssertTrue(try actions.checkIn(habit.id, on: day).contains("já estava feito em "))
            XCTAssertThrowsError(try actions.checkIn(habit.id, on: actions.today.adding(days: 1)))
        }
    }

    func testHabitMatchByVoice() {
        let omega = Habit(name: "Ômega 3"), water = Habit(name: "Beber água"), read = Habit(name: "Ler")
        let all = [omega, water, read]
        for spoken in ["Ômega 3", "omega três", "ômega-3", "o hábito do ômega 3", "tomei ômega 3", "ômega"] {
            XCTAssertEqual(HabitMatch.find(spoken, in: all), [omega], spoken)
        }
        XCTAssertEqual(HabitMatch.find("agua", in: all), [water])
        XCTAssertEqual(HabitMatch.find("ler", in: all), [read])
        XCTAssertTrue(HabitMatch.find("correr", in: all).isEmpty)
        XCTAssertTrue(HabitMatch.find("  ", in: all).isEmpty)
    }

    func testHabitMatchUsesWholeWordsAndSpokenNames() {
        let omega = Habit(name: "Omega3"), read = Habit(name: "Ler"), water = Habit(name: "Beber água"),
            coffee = Habit(name: "Beber café")
        let all = [omega, read, water, coffee]
        for spoken in ["ômega 3", "omega três", "Omega3", "ômega"] {
            XCTAssertEqual(HabitMatch.find(spoken, in: all), [omega], spoken)
        }
        XCTAssertTrue(HabitMatch.find("alergia", in: all).isEmpty)
        XCTAssertEqual(HabitMatch.find("beber", in: all), [water, coffee])
        XCTAssertEqual(HabitMatch.spokenNames("Omega3"), ["Omega 3", "Omega três"])
        XCTAssertEqual(HabitMatch.spokenNames("Ler"), [])
    }
}
