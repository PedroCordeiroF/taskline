import XCTest
@testable import TasklineCore

final class StudioTests: XCTestCase {
    private func vault() -> Vault {
        Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    }

    func testFrontmatterRoundTrip() {
        let source = "---\ntype: skill\ntitle: \"[rascunho] a, b\"\nscope: [global, \"x, y\"]\ntags:\n  - um\n  - dois\n---\n\n# Corpo\n"
        let doc = StudioDoc(path: "skills/a/SKILL.md", source: source)
        XCTAssertEqual(doc.title, "[rascunho] a, b")
        XCTAssertEqual(doc.scope, ["global", "x, y"])
        XCTAssertEqual(doc.tags, ["um", "dois"])
        XCTAssertEqual(doc.body, "# Corpo\n")
        XCTAssertEqual(StudioDoc(path: doc.id, source: doc.source), doc)
        XCTAssertEqual(StudioDoc(path: "human/x.md", source: "---\nsem fim").body, "---\nsem fim")
    }

    func testScopePerProject() {
        let global = StudioDoc(path: "skills/base/a.md", source: "---\ntype: knowledge\n---\n")
        let local = StudioDoc(path: "skills/base/b.md", source: "---\ntype: knowledge\nscope: [Aelira]\n---\n")
        XCTAssertTrue(global.applies(to: "Outro"))
        XCTAssertTrue(local.applies(to: "aelira"))
        XCTAssertFalse(local.applies(to: "Outro"))
        XCTAssertFalse(local.applies(to: nil))
    }

    func testChecklistPromotedTaskAndMirror() {
        let body = "- [ ] local\n  - [x] feito\n```\n- [ ] código\n```"
        XCTAssertEqual(Markdown.toggle(body, line: 0).components(separatedBy: "\n")[0], "- [x] local")
        XCTAssertEqual(Markdown.toggle(body, line: 3), Markdown.toggle(body, line: 3))
        let promoted = Markdown.promote(body, line: 0, slug: "local")
        XCTAssertEqual(Markdown.taskLinks(promoted).map(\.slug), ["local"])
        XCTAssertEqual(Markdown.promote(promoted, line: 0, slug: "outra"), promoted)
        let mirrored = Markdown.mirror(promoted, done: ["local": true])
        XCTAssertTrue(Markdown.taskLinks(mirrored)[0].done)
        XCTAssertEqual(Markdown.links(mirrored), [])
    }

    func testHighlights() {
        let marked = Markdown.highlight("um texto aqui", line: 0, text: "texto", kind: .attention)
        XCTAssertEqual(marked, "um =={w}texto== aqui")
        XCTAssertEqual(Markdown.segments(marked)[1], Markdown.Segment("texto", highlight: .attention))
        XCTAssertEqual(Markdown.highlight(marked, line: 0, text: "texto", kind: .note), "um =={n}texto== aqui")
        XCTAssertEqual(Markdown.highlight(marked, line: 0, text: "texto", kind: nil), "um texto aqui")
        XCTAssertEqual(Markdown.segments("a == b"), [Markdown.Segment("a == b")])
    }

    func testDiffProposalAndConflict() throws {
        XCTAssertEqual(Diff.lines("a\nb\nc", "a\nx\nc").map(\.kind), [.same, .removed, .added, .same])
        let v = vault()
        try v.write("projects/p/a.md", "um\n")
        let proposal = Proposal(target: "projects/p/a.md", author: "ia", reason: "", base: "um\n", proposed: "dois\n")
        try v.save(proposal)
        XCTAssertEqual(v.proposals().count, 1)
        try v.write("projects/p/a.md", "mexi\n", now: Date(timeIntervalSince1970: 1000))
        XCTAssertThrowsError(try v.accept(proposal))
        XCTAssertEqual(v.source("projects/p/a.md"), "mexi\n")
        try v.accept(proposal, force: true, now: Date(timeIntervalSince1970: 2000))
        XCTAssertEqual(v.source("projects/p/a.md"), "dois\n")
        XCTAssertTrue(v.proposals().isEmpty)
        // a versão da pessoa continua no histórico
        let latest = try XCTUnwrap(v.history("projects/p/a.md").first)
        XCTAssertEqual(v.versionText("projects/p/a.md", latest), "mexi\n")
        XCTAssertThrowsError(try v.write("../fora.md", "x"))
    }

    func testGraphImpactStaleAndContextPack() throws {
        let v = vault()
        let today = Day("2026-12-28")
        try StudioDemo.seed(v, today: today)
        try StudioDemo.seed(v, today: today)
        let docs = v.docs()
        XCTAssertEqual(docs.count, 9)
        XCTAssertEqual(v.proposals().count, 1)
        let graph = StudioGraph(docs: docs, projects: [Project(name: "Aelira")])
        let skill = "skills/deploy-swift/SKILL.md", note = "projects/aelira/atualizacao-mac-e-iphone.md"
        XCTAssertEqual(graph.dependents(of: skill)[note], 1)
        XCTAssertTrue(graph.neighbors(note).contains(StudioGraph.projectID("Aelira")))
        XCTAssertEqual(StudioGraph.stale(docs).map(\.doc.id), [note])
        let pack = ContextPack(subject: note, project: "Aelira", linked: ["Deploy Swift e CI", "Diário de decisões"], docs: docs)
        XCTAssertTrue(pack.included.contains { $0.id == skill })
        XCTAssertTrue(pack.included.contains { $0.title == "Assinatura Apple" })
        XCTAssertFalse(pack.included.contains { $0.id.hasPrefix("human/") })
        XCTAssertTrue(pack.excluded.contains { $0.title == "Tom de voz" })
        XCTAssertTrue(pack.excluded.contains { $0.id == "human/diario-de-decisoes.md" })
    }

    func testLayoutKeepsPinnedNodes() {
        var points = GraphLayout.seed(["a", "b", "c"])
        let pinned = points["a"]
        for _ in 0..<50 { GraphLayout.step(&points, edges: [GraphEdge(from: "a", to: "b", kind: .link)], pinned: ["a"]) }
        XCTAssertEqual(points["a"], pinned)
        XCTAssertTrue(points.values.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }

    func testPalettePrefixes() {
        let docs = StudioDemo.files(today: Day("2026-12-28")).filter { $0.0.hasSuffix(".md") }.map { StudioDoc(path: $0.0, source: $0.1) }
        let projects = [Project(name: "Aelira")]
        XCTAssertEqual(Palette.results(">nota", docs: docs, tasks: [], projects: projects).first?.action, .command("newNote"))
        XCTAssertEqual(Palette.results("@ael", docs: docs, tasks: [], projects: projects).first?.action, .project("Aelira"))
        XCTAssertEqual(Palette.results("#ci", docs: docs, tasks: [], projects: projects).first?.action, .tag("ci"))
        XCTAssertEqual(Palette.results("/nord", docs: docs, tasks: [], projects: projects).first?.action, .theme("nord"))
        XCTAssertEqual(Palette.results("assinatura apple", docs: docs, tasks: [], projects: projects).first?.title, "Assinatura Apple")
    }

    func testAgentFilterIncludesTasks() {
        var task = TaskItem(title: "Revisar textos")
        task.agentName = "dev-agent"
        let found = Palette.tagged("dev-agent", docs: [], tasks: [task, TaskItem(title: "outra")])
        XCTAssertEqual(found.map(\.title), ["Revisar textos"])
        XCTAssertTrue(Palette.tagged("dev-agent", docs: [], tasks: [task], matching: "nada").isEmpty)
    }

    func testMapItemsNeverOverlap() {
        let ids = (0..<36).map { "n\($0)" }
        var seed = GraphLayout.seed(ids)
        seed["n0"] = GraphLayout.Point(3, 7)
        for half in [GraphLayout.Point(330, 290), GraphLayout.Point(180, 110)] {
            let out = GraphLayout.declutter(seed, pinned: ["n0"], half: half)
            XCTAssertEqual(out.count, ids.count)
            XCTAssertEqual(out["n0"], seed["n0"])
            for (i, a) in ids.enumerated() {
                for b in ids[(i + 1)...] {
                    let p = out[a]!, q = out[b]!
                    XCTAssertFalse(abs(p.x - q.x) < 111 && abs(p.y - q.y) < 46, "\(a) e \(b)")
                }
            }
        }
    }

    func testBlockerAndPulse() {
        let project = Project(name: "Aelira")
        var task = TaskItem(title: "x", projectID: project.id)
        task.description = "Bloqueio: falta a conta"
        XCTAssertEqual(task.blocker, "falta a conta")
        XCTAssertEqual(ProjectPulse.all(projects: [project], tasks: [task], docs: [], proposals: []).first?.mood, "Travado")
    }
}
