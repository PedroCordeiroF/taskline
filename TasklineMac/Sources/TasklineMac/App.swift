import AppKit
import SwiftUI
import TasklineCore

@main
struct TasklineApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @StateObject private var updater = Updater()
    @AppStorage(ShortcutMap.key) private var shortcuts = ""

    var body: some Scene {
        Window("Kuroe", id: "main") {
            RootView(studio: model.studio)
                .kExternalEntry(model.studio, host: model)
                .environmentObject(model)
                .environmentObject(updater)
                .frame(minWidth: 900, minHeight: 600)
                .kuroeFocus()
                .preferredColorScheme(model.theme.scheme)
                .onAppear {
                    model.start()
                    updater.checkAutomatically()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nova tarefa") { model.openCapture() }
                    .kShortcut(.newTask, ShortcutMap(stored: shortcuts))
                Button("Nova nota") { model.studio.newNote(today: model.today) }
                    .kShortcut(.newNote, ShortcutMap(stored: shortcuts))
            }
            CommandGroup(replacing: .appSettings) { SettingsCommand(studio: model.studio) }
            KuroeCommands(model: model, studio: model.studio)
        }
    }
}

/// ⌘, abre as Configurações dentro da janela principal.
struct SettingsCommand: View {
    var themed = Themed()
    let studio: StudioModel
    @Environment(\.openWindow) private var openWindow
    @AppStorage(ShortcutMap.key) private var shortcuts = ""

    var body: some View {
        Button("Configurações…") {
            openWindow(id: "main")
            studio.settingsOpen = true
        }
        .kShortcut(.settings, ShortcutMap(stored: shortcuts))
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        refreshRegistration()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Depois de atualizar, pede ao macOS para reler nome, ícone e `kuroe://` do pacote.
    private func refreshRegistration() {
        let bundle = Bundle.main.bundleURL
        guard bundle.pathExtension == "app" else { return }
        let version = [kCFBundleVersionKey as String, "CFBundleShortVersionString"]
            .compactMap { Bundle.main.object(forInfoDictionaryKey: $0) as? String }.joined(separator: "-")
        guard UserDefaults.standard.string(forKey: "registeredVersion") != version else { return }
        if LSRegisterURL(bundle as CFURL, true) == noErr { UserDefaults.standard.set(version, forKey: "registeredVersion") }
    }

    /// Fechar a janela não encerra: o atalho global continua valendo.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Menus e atalhos.
struct KuroeCommands: Commands {
    let model: AppModel
    let studio: StudioModel
    @AppStorage("sidebarCollapsed") private var collapsed = false
    @AppStorage(ShortcutMap.key) private var shortcuts = ""

    var body: some Commands {
        let keys = ShortcutMap(stored: shortcuts)
        CommandMenu("Ir") {
            Button("Buscar ou agir") { studio.paletteOpen.toggle() }.kShortcut(.palette, keys)
            Divider()
            Button("Início") { model.go(.home) }.kShortcut(.home, keys)
            Button("Agenda") { model.go(.agenda) }.kShortcut(.agenda, keys)
            Button("Tarefas") { model.go(.tasks) }.kShortcut(.tasks, keys)
            Button("Mapa Geral") { model.go(.map) }.kShortcut(.map, keys)
            Button("Alterações") { model.go(.changes) }.kShortcut(.changes, keys)
            Button("Grafo") { model.go(.map) }.kShortcut(.graph, keys)
            Button("Diário de hoje") { studio.daily(host: model) }.kShortcut(.daily, keys)
            Divider()
            Button("Atualizar") { model.refresh() }.kShortcut(.refresh, keys)
        }
        CommandMenu("Aparência") {
            Button("Claro ↔ Escuro") { model.toggleScheme() }.kShortcut(.toggleScheme, keys)
            Button("Temas…") {
                studio.settingsTab = "aparencia"
                studio.settingsOpen = true
            }
            .kShortcut(.themes, keys)
            Button("Recolher barra lateral") { withAnimation(.easeInOut(duration: 0.2)) { collapsed.toggle() } }.kShortcut(.toggleSidebar, keys)
            Button("Propriedades da nota") { studio.showProperties.toggle() }.kShortcut(.properties, keys)
        }
    }
}
