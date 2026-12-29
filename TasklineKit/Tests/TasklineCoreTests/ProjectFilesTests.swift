import XCTest
@testable import TasklineCore

/// Dados inventados, no mesmo formato do vault exportado.
final class ProjectFilesTests: XCTestCase {
    private func vault() -> Vault {
        Vault(root: FileManager.default.temporaryDirectory.appendingPathComponent("aelira-" + UUID().uuidString))
    }

    private let exported = """
    ---
    type: project
    id: "11111111-2222-3333-4444-555555555555"
    name: "Loja Fictícia - Piloto"
    slug: "loja-ficticia-piloto"
    status: "on_hold"
    color: "mint"
    tags: []
    start_date: null
    due_date: "2027-01-10"
    end_date: null
    archived_at: null
    source: "exemplo"
    legacy_ref: "https://example.com/p/1"
    ---

    # Loja Fictícia - Piloto
    """

    func testReadsExportedProjectAndTask() throws {
        let v = vault()
        try v.write("projects/loja-ficticia-piloto/_project.md", exported)
        try v.write("projects/loja-ficticia-piloto/ata.md", "# Ata\n")
        try v.write("tasks/aaaaaaaa-0000-0000-0000-000000000001.md", """
        ---
        type: task
        id: "aaaaaaaa-0000-0000-0000-000000000001"
        title: "Tarefa de exemplo"
        status: "doing"
        priority: "high"
        pinned: false
        project: "loja-ficticia-piloto"
        project_id: null
        position: 11
        completed_at: null
        created_at: "2026-12-05 12:00:11.856+00"
        ---

        Descrição inventada.
        """)
        let snapshot = v.fileSnapshot()
        let project = try XCTUnwrap(snapshot.projects.first)
        XCTAssertEqual(project.name, "Loja Fictícia - Piloto")
        XCTAssertEqual(project.status, .onHold)
        XCTAssertEqual(project.dueDate, Day("2027-01-10"))
        XCTAssertNil(project.startDate)
        XCTAssertNil(project.archivedAt)
        let task = try XCTUnwrap(snapshot.tasks.first)
        XCTAssertEqual(task.projectID, project.id)
        XCTAssertEqual(task.status, .doing)
        XCTAssertEqual(task.position, 11)
        XCTAssertNotNil(task.createdAt)
        XCTAssertNil(task.completedAt)
        XCTAssertEqual(task.description, "Descrição inventada.")
        // a ficha não vira nota, e a nota sabe o nome do projeto mesmo com a pasta em slug
        XCTAssertEqual(v.docs().map(\.id), ["projects/loja-ficticia-piloto/ata.md"])
        XCTAssertEqual(v.docs().first?.project, "Loja Fictícia - Piloto")
    }

    func testMirrorCreatesFoldersKeepsFileEditsAndDoesNotResurrect() throws {
        let v = vault()
        var one = Project(name: "Produto Aurora", color: "lilac")
        let two = Project(name: "Casa", color: "mint")
        XCTAssertTrue(try v.mirror([one, two]))
        XCTAssertEqual(v.projects().map(\.folder), ["projects/casa", "projects/produto-aurora"])
        XCTAssertEqual(v.projects().map(\.id), [two.id, one.id])
        XCTAssertFalse(try v.mirror([one, two]))

        // cor mudada no arquivo continua; só o que mudou no banco é gravado
        let path = "projects/produto-aurora/_project.md"
        try v.write(path, try XCTUnwrap(v.source(path)).replacingOccurrences(of: "\"lilac\"", with: "\"coral\""))
        one.status = .onHold
        XCTAssertTrue(try v.mirror([one, two]))
        let updated = try XCTUnwrap(v.projects().first { $0.id == one.id }?.project)
        XCTAssertEqual(updated.color, "coral")
        XCTAssertEqual(updated.status, .onHold)

        try v.removeFolder("projects/casa")
        XCTAssertFalse(try v.mirror([one, two]))
        XCTAssertEqual(v.projects().map(\.id), [one.id])
    }

    func testMirrorUsesExistingFolderAndImportedFile() throws {
        let v = vault()
        try v.write("projects/aelira/nota.md", "# Nota\n")
        try v.write("projects/loja-ficticia-piloto/_project.md", exported)
        let aelira = Project(name: "Aelira")
        var shop = Project(id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!, name: "Outro nome")
        shop.status = .doing
        try v.mirror([aelira, shop])
        XCTAssertEqual(v.projects().count, 2)
        XCTAssertEqual(v.projects().first { $0.folder == "projects/aelira" }?.id, aelira.id)
        XCTAssertEqual(v.source("projects/loja-ficticia-piloto/_project.md"), exported)
    }

    func testNewAndRenamedProject() throws {
        let v = vault()
        let folder = try v.newProject(name: "Meu Projeto Novo")
        XCTAssertEqual(folder, "projects/meu-projeto-novo")
        XCTAssertThrowsError(try v.newProject(name: "meu projeto novo"))
        try v.renameProject(folder, to: "Nome \"final\"")
        XCTAssertEqual(v.projects().map(\.folder), [folder])
        XCTAssertEqual(v.projects().first?.project.name, "Nome \"final\"")
    }

    func testDemoProjectsAllHaveFolders() throws {
        let v = vault()
        try StudioDemo.seed(v, today: Day("2026-12-28"))
        let demo = Demo.snapshot(today: Day("2026-12-28"))
        try v.mirror(demo.projects)
        XCTAssertEqual(Set(v.projects().map(\.id)), Set(demo.projects.map(\.id)))
        XCTAssertTrue(v.projects().allSatisfy(\.hasFile))
        XCTAssertEqual(Demo.snapshot().projects.map(\.id), demo.projects.map(\.id))
    }

    func testImportNeverOverwrites() throws {
        let source = vault(), target = vault()
        try source.write("projects/loja-ficticia-piloto/_project.md", exported)
        try source.write("human/nota.md", "do repositório\n")
        try source.write("export/copia.json", "{}")
        try target.write("human/nota.md", "minha\n")
        XCTAssertEqual(try target.importMissing(from: source.root), ["projects/loja-ficticia-piloto/_project.md"])
        XCTAssertEqual(target.source("human/nota.md"), "minha\n")
        XCTAssertEqual(try target.importMissing(from: source.root), [])
    }
}
