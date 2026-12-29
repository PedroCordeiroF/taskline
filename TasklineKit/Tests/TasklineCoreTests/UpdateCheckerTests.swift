import Foundation
import XCTest
@testable import TasklineCore

final class UpdateCheckerTests: XCTestCase {
    private let base = "https://github.com/PedroCordeiroF/taskline/releases"

    private func payload(tag: String = "v0.2.0", draft: Bool = false, prerelease: Bool = false,
                         zip: String? = nil) -> Data {
        let zipURL = zip ?? "\(base)/download/\(tag)/taskline-macos.zip"
        let json: [String: Any] = [
            "tag_name": tag, "html_url": "\(base)/tag/\(tag)", "draft": draft, "prerelease": prerelease,
            "body": "## Novidades\n\n- **Semana** melhor\n\n**Full Changelog**: exemplo",
            "assets": [
                ["name": "taskline-macos.zip", "browser_download_url": zipURL],
                ["name": "SHA256SUMS.txt", "browser_download_url": "\(base)/download/\(tag)/SHA256SUMS.txt"],
            ],
        ]
        return try! JSONSerialization.data(withJSONObject: json)
    }

    private func checker(_ status: Int, _ data: Data = Data()) -> UpdateChecker {
        UpdateChecker(fetch: { _ in (data, status) })
    }

    func testFindsTheAppWhateverItsName() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("OutroNome.app"),
                                                withIntermediateDirectories: true)
        XCTAssertEqual(UpdateBundle.find(in: root)?.lastPathComponent, "OutroNome.app")
        XCTAssertNil(UpdateBundle.find(in: root.appendingPathComponent("OutroNome.app")))
    }

    func testSemVer() {
        XCTAssertEqual(SemVer("v0.2.0"), SemVer("0.2.0"))
        XCTAssertTrue(UpdateChecker.isNewer("v0.10.0", than: "0.9.9"))
        XCTAssertTrue(UpdateChecker.isNewer("1.0", than: "0.99.0"))
        XCTAssertFalse(UpdateChecker.isNewer("v0.1.0", than: "0.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.0.9", than: "0.1.0"))
        for bad in ["", "v", "1..2", "1.2.3.4", "1.2.0-beta", "-1.0.0", "abc"] { XCTAssertNil(SemVer(bad), bad) }
    }

    func testNewVersion() async throws {
        let release = try await checker(200, payload()).check(current: "0.1.0")
        XCTAssertEqual(release?.version, "0.2.0")
        XCTAssertEqual(release?.notes, "Novidades\n- Semana melhor")
        XCTAssertNotNil(release?.zipURL)
        XCTAssertNotNil(release?.checksumsURL)
    }

    func testIgnoresDraftPrereleaseAndSameVersion() async throws {
        for data in [payload(draft: true), payload(prerelease: true), payload(tag: "v0.1.0")] {
            let release = try await checker(200, data).check(current: "0.1.0")
            XCTAssertNil(release)
        }
    }

    func testNoReleaseYetIsUpToDate() async throws {
        let release = try await checker(404).check(current: "0.1.0")
        XCTAssertNil(release)
    }

    func testFailures() async {
        await assertFails(checker(403), .rateLimited)
        await assertFails(checker(500), .invalidResponse)
        await assertFails(checker(200, Data("x".utf8)), .invalidResponse)
        await assertFails(UpdateChecker(fetch: { _ in throw URLError(.notConnectedToInternet) }), .offline)
    }

    func testRejectsForeignDownloadAddresses() async {
        for bad in ["http://github.com/PedroCordeiroF/taskline/releases/download/v0.2.0/taskline-macos.zip",
                    "https://exemplo.com/taskline-macos.zip",
                    "https://github.com.exemplo.com/PedroCordeiroF/taskline/releases/download/a.zip",
                    "https://github.com/outra-conta/outro/releases/download/v0.2.0/taskline-macos.zip",
                    "https://github.com/PedroCordeiroF/taskline/releases/download/../../x.zip"] {
            await assertFails(checker(200, payload(zip: bad)), .unsafeAddress)
        }
    }

    func testRedirectHosts() {
        XCTAssertTrue(UpdateHosts.isSafe(URL(string: "https://release-assets.githubusercontent.com/a?b=c")!))
        XCTAssertTrue(UpdateHosts.isSafe(URL(string: "https://objects.githubusercontent.com/a")!))
        XCTAssertFalse(UpdateHosts.isSafe(URL(string: "https://raw.githubusercontent.com/a")!))
        XCTAssertFalse(UpdateHosts.isSafe(URL(string: "https://user@github.com/a")!))
        XCTAssertFalse(UpdateHosts.isSafe(URL(string: "https://github.com:8443/a")!))
    }

    func testChecksums() throws {
        let data = Data("abc".utf8)
        let hash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        try Checksums.verify(data, named: "taskline-macos.zip", checksums: "\(hash)  taskline-macos.zip\n")
        try Checksums.verify(data, named: "a.zip", checksums: "\(hash.uppercased()) *a.zip\r\n")
        XCTAssertThrowsError(try Checksums.verify(Data("abd".utf8), named: "a.zip", checksums: "\(hash)  a.zip")) {
            XCTAssertEqual($0 as? UpdateError, .checksumMismatch)
        }
        for bad in ["", "\(hash)  outro.zip", "1234  a.zip", "\(hash)  a.zip\n\(String(repeating: "0", count: 64))  a.zip"] {
            XCTAssertThrowsError(try Checksums.verify(data, named: "a.zip", checksums: bad)) {
                XCTAssertEqual($0 as? UpdateError, .checksumMissing)
            }
        }
    }

    func testOncePerDay() {
        let now = Date()
        XCTAssertTrue(UpdateChecker.isDue(last: nil, now: now))
        XCTAssertFalse(UpdateChecker.isDue(last: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(UpdateChecker.isDue(last: now.addingTimeInterval(-90_000), now: now))
    }

    #if os(macOS) || os(Linux)
    func testSwapReplacesApp() throws {
        try runSwap(withNewApp: true, opener: "/usr/bin/true", status: 0, expected: "novo")
    }

    func testSwapKeepsOldAppWhenNewIsMissing() throws {
        try runSwap(withNewApp: false, opener: "/usr/bin/true", status: 1, expected: "antigo")
    }

    func testSwapRestoresOldAppWhenNewDoesNotOpen() throws {
        try runSwap(withNewApp: true, opener: "/usr/bin/false", status: 1, expected: "antigo")
    }

    private func runSwap(withNewApp: Bool, opener: String, status: Int32, expected: String) throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("swap teste " + UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let app = root.appendingPathComponent("taskline.app")
        let new = root.appendingPathComponent(".novo.app")
        let work = root.appendingPathComponent("trabalho")
        for folder in [app, work] + (withNewApp ? [new] : []) {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data("antigo".utf8).write(to: app.appendingPathComponent("marca"))
        if withNewApp { try Data("novo".utf8).write(to: new.appendingPathComponent("marca")) }
        let script = work.appendingPathComponent("trocar.sh")
        try Data(UpdateScript.swap.utf8).write(to: script)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path, "999999999", app.path, new.path, work.path, opener]
        try process.run()
        process.waitUntilExit()

        XCTAssertEqual(process.terminationStatus, status)
        XCTAssertEqual(try String(contentsOf: app.appendingPathComponent("marca"), encoding: .utf8), expected)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: root.path), ["taskline.app"])
    }
    #endif

    private func assertFails(_ checker: UpdateChecker, _ expected: UpdateError,
                             file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await checker.check(current: "0.1.0")
            XCTFail("deveria falhar", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? UpdateError, expected, file: file, line: line)
        }
    }
}
