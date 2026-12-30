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
        let local = StudioDoc(path: "skills/base/b.md", source: "---\ntype: knowledge\nscope: [Kuroe]\n---\n")
        XCTAssertTrue(global.applies(to: "Outro"))
        XCTAssertTrue(local.applies(to: "kuroe"))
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
        let v = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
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
        let v = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let today = Day("2026-12-28")
        try StudioDemo.seed(v, today: today)
        try StudioDemo.seed(v, today: today)
        let docs = v.docs()
        XCTAssertEqual(docs.count, 10)
        XCTAssertEqual(v.proposals().count, 1)
        let graph = StudioGraph(docs: docs, projects: [Project(name: "Kuroe")])
        let skill = "skills/deploy-swift/SKILL.md", note = "projects/kuroe/atualizacao-mac-e-iphone.md"
        XCTAssertEqual(graph.dependents(of: skill)[note], 1)
        XCTAssertTrue(graph.neighbors(note).contains(StudioGraph.projectID("Kuroe")))
        XCTAssertEqual(StudioGraph.stale(docs).map(\.doc.id), [note])
        let pack = ContextPack(subject: note, project: "Kuroe", linked: ["Deploy Swift e CI", "Diário de decisões"], docs: docs)
        XCTAssertTrue(pack.included.contains { $0.id == skill })
        XCTAssertTrue(pack.included.contains { $0.title == "Assinatura Apple" })
        XCTAssertFalse(pack.included.contains { $0.id.hasPrefix("human/") })
        XCTAssertTrue(pack.excluded.contains { $0.title == "Tom de voz" })
        XCTAssertTrue(pack.excluded.contains { $0.id == "human/diario-de-decisoes.md" })
    }

    func testNoteAndTaskLinksBothWays() throws {
        let docs = [
            StudioDoc(path: "projects/k/plano.md", source: "# Plano de IA\n\nVer [[Ler o plano]].\n"),
            StudioDoc(path: "projects/k/06-ia.md", source: "# Atalhos\n"),
            StudioDoc(path: "projects/outro/06-ia.md", source: "# Outro\n"),
            StudioDoc(path: "projects/k/solta.md", source: "# Solta\n"),
        ]
        let read = TaskItem(title: "Ler o plano")
        var done = TaskItem(title: "Aprovar")
        done.description = "- base: [[06-ia|os atalhos]]"
        done.status = .done
        let header = TaskItem(title: "Pelo cabeçalho")
        let graph = StudioGraph(docs: docs, tasks: [read, done, header], refs: [header.id: ["projects/k/solta"]])
        let link = { (from: String, to: String) in graph.edges.contains { $0.from == from && $0.to == to } }
        XCTAssertTrue(link("projects/k/plano.md", StudioGraph.taskID(read.id)))
        // tarefa feita continua no mapa por citar uma nota
        XCTAssertTrue(link(StudioGraph.taskID(done.id), "projects/k/06-ia.md"))
        XCTAssertTrue(link(StudioGraph.taskID(header.id), "projects/k/solta.md"))

        XCTAssertEqual(Wikilink.notes(of: done, refs: [], docs: docs).map(\.id), ["projects/k/06-ia.md"])
        // dois arquivos com o mesmo nome: o caminho escolhe
        XCTAssertEqual(Wikilink.notes(of: read, refs: ["projects/outro/06-ia"], docs: docs).map(\.id), ["projects/outro/06-ia.md"])
        for doc in docs {
            var task = TaskItem(title: "x")
            task.description = Wikilink.link(to: doc, docs: docs)
            XCTAssertEqual(Wikilink.notes(of: task, refs: [], docs: docs).map(\.id), [doc.id])
        }
        XCTAssertEqual(Wikilink.targets("- [ ] [[task:x]] a [[b]] [[ c [[d]]"), ["b", "d"])
    }

    func testPromotedTaskShowsItsNote() {
        let docs = [
            StudioDoc(path: "projects/k/origem.md", source: "# Origem\n\n- [ ] [[task:conta]] Confirmar conta\n"),
            StudioDoc(path: "templates/modelo.md", source: "# Modelo\n\n- [ ] [[task:conta]] Confirmar conta\n"),
        ]
        var task = TaskItem(title: "Confirmar conta")
        XCTAssertTrue(Wikilink.notes(of: task, refs: [], docs: docs).isEmpty)
        task.externalRef = "conta"
        XCTAssertEqual(Wikilink.notes(of: task, refs: [], docs: docs).map(\.id), ["projects/k/origem.md"])
        task.description = "[[Origem]]"
        XCTAssertEqual(Wikilink.notes(of: task, refs: [], docs: docs).map(\.id), ["projects/k/origem.md"])
    }

    func testTemplatesAndRepeatedTitles() {
        let docs = [
            StudioDoc(path: "projects/a/resumo.md", source: "# Resumo\n"),
            StudioDoc(path: "projects/b/resumo.md", source: "# Resumo\n"),
            StudioDoc(path: "templates/reuniao.md", source: "# Reunião\n"),
            StudioDoc(path: "projects/a/ata.md", source: "[[Reunião]]\n\n```\n[[Resumo]]\n```\n"),
        ]
        let task = TaskItem(title: "Reunião")
        let graph = StudioGraph(docs: docs, tasks: [task])
        XCTAssertEqual(graph.edges.filter { $0.from == "projects/a/ata.md" && $0.kind == .link }.map(\.to), [StudioGraph.taskID(task.id)])
        XCTAssertEqual(Wikilink.link(to: docs[0], docs: docs), "[[projects/a/resumo]]")
        XCTAssertEqual(Wikilink.link(to: docs[1], docs: docs), "[[projects/b/resumo]]")
    }

    func testVaultReadsTaskReferences() throws {
        let v = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let id = UUID()
        try v.write("tasks/a.md", "---\nid: \(id.uuidString.lowercased())\ntitle: A\nlinks: [\"[[nota-um]]\"]\n---\n\n- [[nota-dois]]\n")
        XCTAssertEqual(v.taskReferences()[id], ["nota-um", "nota-dois"])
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
        let projects = [Project(name: "Kuroe")]
        XCTAssertEqual(Palette.results(">nota", docs: docs, tasks: [], projects: projects).first?.action, .command("newNote"))
        XCTAssertEqual(Palette.results("@kur", docs: docs, tasks: [], projects: projects).first?.action, .project("Kuroe"))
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
        let project = Project(name: "Kuroe")
        var task = TaskItem(title: "x", projectID: project.id)
        task.description = "Bloqueio: falta a conta"
        XCTAssertEqual(task.blocker, "falta a conta")
        XCTAssertEqual(ProjectPulse.all(projects: [project], tasks: [task], docs: [], proposals: []).first?.mood, "Travado")
    }
}

final class RoundTwoTests: XCTestCase {
    private func makeVault() -> Vault {
        Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent("r2-" + UUID().uuidString))
    }

    func testEmptyPaletteNeverComesBackEmpty() {
        let bare = Palette.results("", docs: [], tasks: [], projects: [])
        XCTAssertEqual(Set(bare.map(\.section)), ["Ações", "Ir para"])
        let template = StudioDoc(path: "templates/ata.md", source: "# Ata\n")
        let note = StudioDoc(path: "human/ideia.md", source: "# Ideia\n")
        XCTAssertTrue(Palette.results("", docs: [template], tasks: [], projects: []).contains { $0.title == "Ata" })
        let full = Palette.results("", docs: [template, note], tasks: [], projects: [], recents: ["human/ideia.md"])
        XCTAssertEqual(full.first { $0.title == "Ideia" }?.section, "Recentes")
        XCTAssertEqual(Set(full.map(\.id)).count, full.count)
    }

    func testPlainStripsMarks() {
        XCTAssertEqual(Markdown.plain("- um =={a}trecho== com [[Link]] e ==outro=="), "- um trecho com Link e outro")
    }

    func testVaultOrganizesNotesAndFolders() throws {
        let vault = makeVault()
        try vault.write("human/ideia.md", "# Ideia\n\ntexto\n")
        try vault.write("human/cita.md", "# Cita\n\nver [[Ideia]]\n")
        let renamed = try vault.rename("human/ideia.md", to: "Plano novo")
        XCTAssertEqual(renamed, "human/plano-novo.md")
        XCTAssertEqual(vault.read(renamed)?.title, "Plano novo")
        XCTAssertTrue(vault.source("human/cita.md")!.contains("[[Plano novo]]"))
        XCTAssertFalse(vault.history(renamed).isEmpty)

        let copy = try vault.duplicate(renamed)
        XCTAssertEqual(vault.read(copy)?.title, "Plano novo (cópia)")

        let folder = try vault.newFolder(in: "human", name: "Arquivo")
        XCTAssertEqual(vault.directories(), ["human/Arquivo"])
        XCTAssertThrowsError(try vault.newFolder(in: "human", name: "Arquivo"))
        XCTAssertThrowsError(try vault.newFolder(in: "human", name: ".."))
        let moved = try vault.move(renamed, to: folder)
        XCTAssertEqual(moved, "human/Arquivo/plano-novo.md")
        XCTAssertNil(vault.source(renamed))

        let other = try vault.renameFolder(folder, to: "Guardado")
        XCTAssertNotNil(vault.source(other + "/plano-novo.md"))
        XCTAssertThrowsError(try vault.removeFolder("human"))
        try vault.removeFolder(other)
        XCTAssertTrue(vault.directories().isEmpty)
        XCTAssertFalse(vault.history(other + "/plano-novo.md").isEmpty)
    }

    func testHabitCreateEditArchive() throws {
        var snapshot = Demo.snapshot()
        let count = snapshot.habitData!.active.count
        var habit = Habit(name: "Meditar", createdAt: Date())
        snapshot.apply(try XCTUnwrap(Mutation.add(.habits, habit)))
        XCTAssertEqual(snapshot.habitData?.active.count, count + 1)
        habit.name = "Respirar"
        habit.kind = .count
        habit.target = 3
        habit.unit = "vezes"
        let id = habit.id.uuidString.lowercased()
        snapshot.apply(.patch(.habits, id: id, habit.editableFields))
        XCTAssertEqual(snapshot.habitData?.habit(habit.id)?.name, "Respirar")
        XCTAssertEqual(snapshot.habitData?.habit(habit.id)?.target, 3)
        snapshot.apply(.patch(.habits, id: id, ["archived_at": .date(Date())]))
        XCTAssertEqual(snapshot.habitData?.active.count, count)
    }

    func testLocalHabitsSurviveADatabaseWithoutHabitTables() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "r2-" + UUID().uuidString))
        var snapshot = Snapshot()
        snapshot.habitData = HabitLocalStore.load(defaults)
        XCTAssertEqual(snapshot.habitData?.localOnly, true)
        let habit = Habit(name: "Ler", createdAt: Date())
        let add = try XCTUnwrap(Mutation.add(.habits, habit))
        XCTAssertTrue(add.isHabit)
        snapshot.apply(add)
        HabitLocalStore.save(try XCTUnwrap(snapshot.habitData), to: defaults)
        XCTAssertEqual(HabitLocalStore.load(defaults).active.map(\.name), ["Ler"])
    }
}

final class LiveEditorTests: XCTestCase {
    private func found(_ text: String) -> [(String, MarkdownStyle.Kind)] {
        MarkdownStyle.spans(text).map { ((text as NSString).substring(with: $0.range), $0.kind) }
    }

    func testSpansUseUTF16AndCoverTheSyntax() {
        let spans = found("# Olá 🇵🇱\n- [ ] **forte** e *leve* ==ponto== [[Nota]]\n```\n**não**\n```")
        XCTAssertTrue(spans.contains { $0 == ("# ", .marker) })
        XCTAssertTrue(spans.contains { $0 == ("[ ]", .checkbox(false)) })
        XCTAssertTrue(spans.contains { $0 == ("forte", .bold) })
        XCTAssertTrue(spans.contains { $0 == ("leve", .italic) })
        XCTAssertTrue(spans.contains { $0 == ("ponto", .highlight(.focus)) })
        XCTAssertTrue(spans.contains { $0 == ("Nota", .link("Nota")) })
        XCTAssertFalse(spans.contains { $0 == ("não", .bold) })
    }

    func testCheckboxAndListContinuation() {
        let text = "- [ ] a"
        XCTAssertEqual(MarkdownStyle.toggle(text, checkbox: NSRange(location: 2, length: 3)), "- [x] a")
        XCTAssertEqual(MarkdownStyle.continuation(of: "- [x] feito")?.insert, "\n- [ ] ")
        XCTAssertEqual(MarkdownStyle.continuation(of: "- ")?.clear, true)
        XCTAssertNil(MarkdownStyle.continuation(of: "texto"))
    }

    func testPropertyTypesRoundTrip() {
        XCTAssertEqual(PropertyType.infer(key: "x", value: .text("2026-12-29")), .date)
        XCTAssertEqual(PropertyType.infer(key: "x", value: .text("true")), .checkbox)
        XCTAssertEqual(PropertyType.infer(key: "tags", value: .text("a")), .list)
        var meta = Frontmatter()
        meta["ver"] = .text("[[Outra]]")
        meta["n"] = .list([])
        let back = Frontmatter.parse(meta.serialized(body: "x")).0
        XCTAssertEqual(back.text("ver"), "[[Outra]]")
        XCTAssertEqual(back.list("n"), [])
        XCTAssertNil(PropertyNames.key(" : "))
    }

    func testCollectionAndOnDemandBlocks() {
        let a = StudioDoc(id: "projects/kuroe/plano.md")
        let b = StudioDoc(id: "projects/kuroe/sub/nota.md")
        let c = StudioDoc(id: "projects/kuroe-2/outra.md")
        XCTAssertEqual(StudioCollection.docs(in: "projects/kuroe", [a, b, c]).map(\.id), [a.id, b.id])
        let kinds = Markdown.blocks("Texto\n\n/tabela\n/board\n/tabelas").map(\.kind)
        XCTAssertEqual(kinds, [.paragraph, .tasks(board: false), .tasks(board: true), .paragraph])
    }

    func testDividerLineAndRemovedProperties() {
        XCTAssertEqual(MarkdownStyle.spans("a\n---\nb").map(\.kind), [.divider])
        XCTAssertEqual(MarkdownStyle.spans("```\n---\n```").map(\.kind), [.codeBlock, .codeBlock, .codeBlock])
        let keys = PropertyNames.visible(type: "note", keys: ["type", "artista", "hidden"], hidden: ["project"])
        XCTAssertEqual(keys, ["type", "artista", "status", "tags", "scope"])
    }

    func testPrivateNotesNeverReachTheAgent() throws {
        let v = Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        try v.write("projects/site/plano.md", "# Plano\n\nVer [[Diario]] e [[Segredo]] e [[Guia]].\n")
        try v.write("projects/site/segredo.md", "---\nvisibility: private\n---\n\n# Segredo\n")
        try v.write("projects/site/guia.md", "# Guia\n")
        try v.write("human/diario.md", "---\nproject: Site\n---\n\n# Diario\n")
        try v.write("human/solta.md", "# Solta\n\nSobre o [[Plano]].\n")
        let docs = v.docs()

        let shown = StudioCollection.linked(to: "projects/site", project: "Site", docs).map(\.id).sorted()
        XCTAssertEqual(shown, ["human/diario.md", "human/solta.md"])

        let pack = ContextPack(subject: "projects/site/plano.md", project: "Site",
                               linked: ["Diario", "Segredo", "Guia", "Solta"], docs: docs)
        XCTAssertEqual(pack.included.map(\.id), ["projects/site/guia.md"])
        // mesmo um pacote montado errado não leva nota privada para a caixa de saída
        var forced = pack
        forced.included += ["human/diario.md", "projects/site/segredo.md"].map { .init(id: $0, title: $0, reason: "") }
        let out = try XCTUnwrap(v.source(try v.send(subject: "projects/site/plano.md", request: "Revise", pack: forced)))
        XCTAssertFalse(out.contains("diario"))
        XCTAssertFalse(out.contains("segredo"))
        XCTAssertFalse(out.contains("solta"))
        XCTAssertThrowsError(try v.send(subject: "human/diario.md", request: "x", pack: pack))
        XCTAssertThrowsError(try v.send(subject: "projects/site/segredo.md", request: "x", pack: pack))
    }
}
