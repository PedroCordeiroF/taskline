import AppKit
import SwiftUI
import TasklineCore

/// Verifica e instala versões publicadas nas Releases do GitHub.
@MainActor
final class Updater: ObservableObject {
    enum Phase: Equatable { case idle, checking, upToDate, installing }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var release: AppRelease?
    @Published private(set) var error: String?

    /// Sem valor fora de um pacote .app (ex.: `swift run`).
    let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String

    private let checker = UpdateChecker()
    private let defaults = UserDefaults.standard

    init() {
        if let data = defaults.data(forKey: "availableUpdate"),
           let saved = try? JSONDecoder().decode(AppRelease.self, from: data),
           let currentVersion, UpdateChecker.isNewer(saved.version, than: currentVersion) {
            release = saved
        }
    }

    func checkAutomatically() {
        guard currentVersion != nil,
              UpdateChecker.isDue(last: defaults.object(forKey: "lastUpdateCheck") as? Date) else { return }
        check(silent: true)
    }

    func check(silent: Bool = false) {
        guard phase != .checking, phase != .installing, let currentVersion else { return }
        phase = .checking
        if !silent { error = nil }
        Task {
            do {
                let found = try await checker.check(current: currentVersion)
                release = found
                defaults.set(Date(), forKey: "lastUpdateCheck")
                defaults.set(found.flatMap { try? JSONEncoder().encode($0) }, forKey: "availableUpdate")
                phase = found == nil ? .upToDate : .idle
            } catch {
                if !silent { self.error = error.localizedDescription }
                phase = .idle
            }
        }
    }

    func install() {
        guard phase != .installing, let release, let currentVersion,
              UpdateChecker.isNewer(release.version, than: currentVersion) else { return }
        phase = .installing
        error = nil
        let app = Bundle.main.bundleURL
        let pid = ProcessInfo.processInfo.processIdentifier
        Task {
            do {
                try await Task.detached { try await Installer.run(release, replacing: app, pid: pid) }.value
                NSApp.terminate(nil)
            } catch {
                self.error = error.localizedDescription
                phase = .idle
            }
        }
    }
}

private enum InstallError: LocalizedError {
    case readOnly, noPackage, download, invalidApp

    var errorDescription: String? {
        switch self {
        case .readOnly:
            return "O app está numa pasta só de leitura. Mova o Kuroe para Aplicativos, abra de novo e atualize."
        case .noPackage: return "Esta Release não tem o pacote para Mac. Abra a Release no navegador."
        case .download: return "O download falhou. Tente de novo."
        case .invalidApp: return "O app baixado não passou na conferência. Nada foi instalado."
        }
    }
}

private enum Installer {
    static func run(_ release: AppRelease, replacing app: URL, pid: Int32) async throws {
        let files = FileManager.default
        let parent = app.deletingLastPathComponent()
        guard app.pathExtension == "app", !app.path.hasPrefix("/Volumes/"), !app.path.contains("/AppTranslocation/"),
              files.isWritableFile(atPath: parent.path), files.isWritableFile(atPath: app.path) else {
            throw InstallError.readOnly
        }
        guard let zipURL = release.zipURL, let sumsURL = release.checksumsURL else { throw InstallError.noPackage }

        let work = files.temporaryDirectory.appendingPathComponent("taskline-update-" + UUID().uuidString)
        let staged = parent.appendingPathComponent(".taskline-update-\(UUID().uuidString).app")
        try files.createDirectory(at: work, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        var handedOff = false
        defer {
            if !handedOff {
                try? files.removeItem(at: work)
                try? files.removeItem(at: staged)
            }
        }

        let sums = try await download(sumsURL, to: work.appendingPathComponent(UpdateChecker.checksumsName), limit: 65_536)
        let zip = work.appendingPathComponent(UpdateChecker.zipName)
        let data = try await download(zipURL, to: zip, limit: 200_000_000)
        try Checksums.verify(data, named: UpdateChecker.zipName, checksums: String(decoding: sums, as: UTF8.self))

        let unpacked = work.appendingPathComponent("unpacked")
        try tool("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
        // qualquer nome serve: assinatura, identificador e versão são conferidos a seguir
        guard let new = UpdateBundle.find(in: unpacked) else { throw InstallError.invalidApp }
        try validate(new, version: release.version)
        // Cópia ao lado do app atual: a troca vira um simples renomear no mesmo disco.
        try tool("/usr/bin/ditto", [new.path, staged.path])
        try validate(staged, version: release.version)

        let script = work.appendingPathComponent("trocar.sh")
        try Data(UpdateScript.swap.utf8).write(to: script)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        process.arguments = ["/bin/sh", script.path, String(pid), app.path, staged.path, work.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        handedOff = true
    }

    private static func download(_ url: URL, to destination: URL, limit: Int) async throws -> Data {
        guard UpdateHosts.isOfficial(url, under: "download") else { throw UpdateError.unsafeAddress }
        let session = URLSession(configuration: .ephemeral,
                                 delegate: RedirectGuard(hosts: UpdateHosts.download), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (file, response) = try await session.download(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let final = http.url, UpdateHosts.isSafe(final) else { throw InstallError.download }
        try FileManager.default.moveItem(at: file, to: destination)
        let size = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= limit else { throw InstallError.download }
        return try Data(contentsOf: destination)
    }

    private static func validate(_ app: URL, version: String) throws {
        let type = try? FileManager.default.attributesOfItem(atPath: app.path)[.type] as? FileAttributeType
        guard type == .typeDirectory else { throw InstallError.invalidApp }
        try tool("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == "app.taskline.mac",
              info["CFBundleShortVersionString"] as? String == version else { throw InstallError.invalidApp }
    }

    private static func tool(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw InstallError.invalidApp }
    }
}

struct UpdateSettings: View {
    var themed = Themed()
    @EnvironmentObject private var updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Versão atual: " + (updater.currentVersion ?? "desenvolvimento")).font(.callout)
            HStack {
                Button(updater.phase == .checking ? "Verificando…" : "Verificar atualizações") { updater.check() }
                    .buttonStyle(AeliraButtonStyle())
                    .disabled(updater.currentVersion == nil || updater.phase == .checking || updater.phase == .installing)
                if updater.phase == .upToDate { Text("Você está na versão mais recente.").font(.system(size: 12)) }
            }
            if let release = updater.release { card(release) }
            if let error = updater.error {
                Text(error).font(.system(size: 12)).foregroundStyle(TLColor.red)
                Link("Abrir a Release no navegador", destination: updater.release?.pageURL ?? UpdateChecker.releasesPage)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func card(_ release: AppRelease) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Versão \(release.version) disponível").font(.system(size: 13, weight: .semibold))
            if !release.notes.isEmpty {
                Text(release.notes).font(.system(size: 12)).foregroundStyle(TLColor.muted).lineLimit(5)
            }
            Button(updater.phase == .installing ? "Atualizando…" : "Atualizar agora") { updater.install() }
                .buttonStyle(AeliraButtonStyle(filled: true))
                .disabled(updater.phase == .installing)
            Text("O app fecha e abre sozinho. Depois, o macOS pode pedir de novo \"Abrir Mesmo Assim\" ou acesso ao Calendário.")
                .font(.system(size: 11)).foregroundStyle(TLColor.muted)
        }
    }
}

/// Linha discreta na barra lateral, só quando há versão nova.
struct UpdateBadge: View {
    var themed = Themed()
    @EnvironmentObject private var updater: Updater
    @ObservedObject var studio: StudioModel
    var collapsed: Bool

    var body: some View {
        if let release = updater.release {
            Button {
                studio.settingsTab = "sync"
                studio.settingsOpen = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle").font(.system(size: 14, weight: .semibold))
                    if !collapsed {
                        Text("Atualizar").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text(release.version).font(.system(size: 11)).foregroundStyle(TLColor.muted)
                    }
                }
                .foregroundStyle(TLColor.text)
                .padding(.horizontal, collapsed ? 0 : 10)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(TLColor.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(TLColor.edge))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            .help("Versão \(release.version) disponível")
            .accessibilityLabel("Atualizar para a versão \(release.version)")
        }
    }
}
