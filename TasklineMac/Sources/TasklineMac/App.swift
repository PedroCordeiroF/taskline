import AppKit
import SwiftUI
import TasklineCore

@main
struct TasklineApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @StateObject private var updater = Updater()

    var body: some Scene {
        Window("taskline", id: "main") {
            RootView()
                .environmentObject(model)
                .environmentObject(updater)
                .frame(minWidth: 900, minHeight: 600)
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
                Button("Nova tarefa") { model.openCapture(.center) }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("Ir") {
                Button("Hoje") { model.go(.today) }.keyboardShortcut("1", modifiers: .command)
                Button("Semana") { model.go(.week) }.keyboardShortcut("2", modifiers: .command)
                Button("Lista") { model.go(.list) }.keyboardShortcut("3", modifiers: .command)
                Button("Métricas") { model.go(.metrics) }.keyboardShortcut("4", modifiers: .command)
                Divider()
                Button("Atualizar") { model.refresh() }.keyboardShortcut("r", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(updater)
                .preferredColorScheme(model.theme.scheme)
        }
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
