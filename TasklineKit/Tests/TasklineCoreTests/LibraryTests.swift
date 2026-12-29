import XCTest
@testable import TasklineCore

final class LibraryTests: XCTestCase {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("lib-" + UUID().uuidString)
    }

    func testDemoIsSeededOnceAndReadFromFiles() throws {
        let vault = Vault(root: folder())
        let first = try Library.open(vault, demo: true, today: Day("2026-12-28"), legacy: folder())
        XCTAssertFalse(first.tasks.isEmpty)
        XCTAssertEqual(try Library.open(vault, demo: true, today: Day("2026-12-28"), legacy: folder()).tasks.count,
                       first.tasks.count)
    }

    func testOldCacheBecomesFilesOnce() throws {
        let legacy = folder(), vault = Vault(root: folder())
        let project = Project(name: "Loja Fictícia")
        var old = Snapshot()
        old.projects = [project]
        old.tasks = [TaskItem(title: "Tarefa antiga", projectID: project.id)]
        PrivateFile.write(try TLJSON.encoder.encode(old), to: legacy.appendingPathComponent("cache.json"))
        PrivateFile.write(Data("{}".utf8), to: legacy.appendingPathComponent("config.json"))
        let defaults = UserDefaults(suiteName: "lib-" + UUID().uuidString)!
        XCTAssertFalse(Library.startsInDemo(vault, legacy: legacy, defaults: defaults))

        let opened = try Library.open(vault, demo: false, today: Day("2026-12-28"), legacy: legacy, habits: HabitData())
        XCTAssertEqual(opened.tasks.map(\.title), ["Tarefa antiga"])
        XCTAssertEqual(opened.tasks.first?.projectID, project.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.appendingPathComponent("cache.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.appendingPathComponent("config.json").path))
        XCTAssertFalse(Library.startsInDemo(vault, legacy: legacy, defaults: defaults))
    }

    func testEmptyDeviceStartsInDemo() {
        let defaults = UserDefaults(suiteName: "lib-" + UUID().uuidString)!
        XCTAssertTrue(Library.startsInDemo(Vault(root: folder()), legacy: folder(), defaults: defaults))
        Library.remember(demo: false, defaults: defaults)
        XCTAssertFalse(Library.startsInDemo(Vault(root: folder()), legacy: folder(), defaults: defaults))
    }
}
