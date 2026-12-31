import XCTest
@testable import TasklineCore

final class V070BlockBTests: XCTestCase {
    private func doc(_ name: String, _ head: String) -> StudioDoc {
        StudioDoc(path: "projects/k/\(name).md", source: "---\n\(head)\n---\n\nx")
    }

    func testFilterIsAndAcrossFieldsOrWithinAndCanNegate() {
        let docs = [doc("a", "status: Rascunho\ntags: [mac, ci]"), doc("b", "status: Concluído\ntags: [mac]"),
                    doc("c", "tags: [ios]\nfase: beta"), doc("d", "status: Rascunho\nvisibility: private")]
        func stems(_ filter: PropertyFilter) -> [String] { docs.filter { filter.matches(ItemFacts($0)) }.map(\.stem) }

        var filter = PropertyFilter()
        filter.toggle("status", "Rascunho")
        filter.toggle("status", "Concluído")
        XCTAssertEqual(stems(filter), ["a", "b", "d"])
        filter.toggle("tag", "mac")
        XCTAssertEqual(stems(filter), ["a", "b"])
        filter.setNegated("tag", true)
        XCTAssertEqual(stems(filter), ["d"])
        XCTAssertEqual(filter.active.count, 2)
        // assistente nunca recebe nota privada
        XCTAssertTrue(docs.filter { filter.matchesForAssistant(ItemFacts($0)) }.isEmpty)

        filter.clear()
        filter.toggle("prop:fase", "beta")
        XCTAssertEqual(stems(filter), ["c"])
        filter.toggle("prop:fase", "beta")
        XCTAssertTrue(filter.clauses.isEmpty)
    }

    func testFilterOptionsCountAndKeepChosenValues() {
        let facts = [doc("a", "tags: [mac, ci]"), doc("b", "tags: [mac]"), doc("c", "title: c")].map { ItemFacts($0) }
        var filter = PropertyFilter()
        filter.toggle("tag", "sumiu")
        let options = filter.options("tag", in: facts)
        XCTAssertEqual(options.first { $0.value == "mac" }?.count, 2)
        XCTAssertEqual(options.first { $0.value == "sumiu" }?.count, 0)
        XCTAssertEqual(options.last?.value, "Sem tag")
    }

    func testDueBucketsAndTaskProject() {
        let today = Day("2026-12-31")
        XCTAssertEqual(ItemFacts.dueBucket(Day("2026-12-30"), today: today), "Atrasado")
        XCTAssertEqual(ItemFacts.dueBucket(today, today: today), "Hoje")
        XCTAssertEqual(ItemFacts.dueBucket(today.adding(days: 7), today: today), "Próximos 7 dias")
        XCTAssertEqual(ItemFacts.dueBucket(today.adding(days: 8), today: today), "Depois")
        let facts = ItemFacts(TaskItem(title: "t"), project: "Kuroe", today: today)
        XCTAssertEqual(facts.values("project"), ["Kuroe"])
        XCTAssertEqual(facts.values("due"), ["Sem prazo"])
    }

    func testSavedFiltersFromBeforeAreMigrated() throws {
        // o v0.6 gravava o dicionário de enum como lista: chave, valores
        let old = #"{"filters":["Tag",["mac"]],"group":"Status"}"#
        let prefs = try JSONDecoder().decode(CollectionPrefs.self, from: Data(old.utf8))
        XCTAssertEqual(prefs.filter.values("tag"), ["mac"])
        XCTAssertEqual(prefs.group, .status)
        let again = try JSONDecoder().decode(CollectionPrefs.self, from: JSONEncoder().encode(prefs))
        XCTAssertEqual(again.filter, prefs.filter)
    }

    func testHiddenPropertyRulesArePerType() throws {
        var rules = PropertyRules()
        XCTAssertTrue(rules.isHidden("width", type: "note", isEmpty: false))
        XCTAssertTrue(rules.isHidden("favorite", type: "skill", isEmpty: false))
        rules.set(.always, "width", type: "note")
        rules.set(.whenEmpty, "scope", type: "note")
        rules.set(.hidden, "visibility", type: "note")
        XCTAssertFalse(rules.isHidden("width", type: "note", isEmpty: false))
        XCTAssertTrue(rules.isHidden("width", type: "skill", isEmpty: false))
        XCTAssertTrue(rules.isHidden("scope", type: "note", isEmpty: true))
        XCTAssertFalse(rules.isHidden("scope", type: "note", isEmpty: false))
        XCTAssertFalse(rules.isHidden("visibility", type: "note", isEmpty: true))
        XCTAssertEqual(try JSONDecoder().decode(PropertyRules.self, from: JSONEncoder().encode(rules)), rules)
    }

    func testAgentsGetTheSameContextWithOrWithoutWidth() {
        func pack(_ extra: String) -> ContextPack {
            let doc = StudioDoc(path: "projects/k/guia.md", source: "---\ntype: skill\nscope: [global]\(extra)\n---\n\nx")
            return ContextPack(subject: "projects/k/a.md", project: "k", linked: [], docs: [doc])
        }
        XCTAssertEqual(pack(""), pack("\nwidth: full\nfavorite: true"))
    }

    func testHighlightKeepsTextReadableInEveryTheme() {
        for theme in ThemeCatalog.all {
            for (dark, p) in [(true, theme.dark), (false, theme.light)] {
                for kind in [Highlight.focus, .attention, .positive, .note] {
                    let fill = p.highlightFill(kind, dark: dark)
                    XCTAssertGreaterThanOrEqual(RGBA.contrast(RGBA(p.tx), fill), 4.5, "\(theme.id) \(dark) \(kind)")
                    XCTAssertNotEqual(fill, RGBA(p.bg), "\(theme.id) \(dark) \(kind)")
                }
            }
        }
    }
}

final class V070ClosingTests: XCTestCase {
    func testTaskStatusHasOneVocabulary() {
        XCTAssertEqual(TaskStatus.allCases.map(\.title), ["A fazer", "Em andamento", "Feita", "Cancelada"])
        var task = TaskItem(title: "t")
        for status in TaskStatus.allCases {
            task.status = status
            XCTAssertEqual(ItemFacts(task).values("status"), [status.title])
        }
    }

    func testSavedFiltersWithOldStatusNamesStillMatch() throws {
        let legacy = #"{"filters":["Status",["Fazendo","Feito"]],"group":"Status","collapsed":["Feito"]}"#
        let current = #"{"filter":{"clauses":[{"field":"status","negated":false,"values":["Fazendo"]}]}}"#
        let old = try JSONDecoder().decode(CollectionPrefs.self, from: Data(legacy.utf8))
        XCTAssertEqual(old.filter.values("status"), ["Em andamento", "Feita"])
        XCTAssertEqual(old.collapsed, ["Feita"])
        let saved = try JSONDecoder().decode(CollectionPrefs.self, from: Data(current.utf8))
        XCTAssertEqual(saved.filter.values("status"), ["Em andamento"])
    }

    func testExcerptSkipsImages() {
        let body = "# Título\n![[assets/fluxo.svg]]\n![print](assets/a.png)\n!assets/b.png\n> Texto ![x](y.png)depois"
        XCTAssertEqual(Markdown.excerpt(body), "Texto depois")
        XCTAssertEqual(Markdown.excerpt("![[assets/fluxo.svg]]"), "")
    }
}
