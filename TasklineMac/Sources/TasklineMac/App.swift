import AppKit
import SwiftUI
import TasklineCore

@main
struct TasklineApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @StateObject private var updater = Updater()

    var body: some Scene {
        Window("Kuroe", id: "main") {
            RootView(studio: model.studio)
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
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandGroup(replacing: .appSettings) { SettingsCommand(studio: model.studio) }
            KuroeCommands(model: model, studio: model.studio)
        }
    }
}

/// ⌘, abre as Configurações dentro da janela principal.
struct SettingsCommand: View {
    let studio: StudioModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Configurações…") {
            openWindow(id: "main")
            studio.settingsOpen = true
        }
        .keyboardShortcut(",", modifiers: .command)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Fechar a janela não encerra: o atalho global continua valendo.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Menus e atalhos.
struct KuroeCommands: Commands {
    let model: AppModel
    let studio: StudioModel
    @AppStorage("sidebarCollapsed") private var collapsed = false

    var body: some Commands {
        CommandMenu("Ir") {
            Button("Buscar ou agir") { studio.paletteOpen.toggle() }.keyboardShortcut("k", modifiers: .command)
            Divider()
            Button("Início") { model.go(.home) }.keyboardShortcut("1", modifiers: .command)
            Button("Agenda") { model.go(.agenda) }.keyboardShortcut("2", modifiers: .command)
            Button("Tarefas") { model.go(.tasks) }.keyboardShortcut("3", modifiers: .command)
            Button("Mapa Geral") { model.go(.map) }.keyboardShortcut("4", modifiers: .command)
            Button("Changes") { model.go(.changes) }.keyboardShortcut("5", modifiers: .command)
            Button("Grafo") { model.go(.map) }.keyboardShortcut("g", modifiers: [.command, .shift])
            Button("Diário de hoje") { studio.daily(host: model) }.keyboardShortcut("d", modifiers: [.command, .shift])
            Divider()
            Button("Atualizar") { model.refresh() }.keyboardShortcut("r", modifiers: .command)
        }
        CommandMenu("Aparência") {
            Button("Claro ↔ Escuro") { model.toggleScheme() }.keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Temas…") {
                studio.settingsTab = "aparencia"
                studio.settingsOpen = true
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Recolher barra lateral") { collapsed.toggle() }.keyboardShortcut("\\", modifiers: .command)
            Button("Propriedades da nota") { studio.showProperties.toggle() }.keyboardShortcut("p", modifiers: [.command, .shift])
        }
    }
}
