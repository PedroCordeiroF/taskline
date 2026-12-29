import SwiftUI
import TasklineCore
import UserNotifications

@main
struct TasklineApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView(studio: model.studio)
                .environmentObject(model)
                .environment(\.timeZone, .app)
                .environment(\.locale, Locale(identifier: "pt_BR"))
                .preferredColorScheme(model.theme.scheme)
                .onAppear { model.start() }
                .onChange(of: phase) { _, value in
                    if value == .active {
                        model.tick()
                        // a permissão pode ter mudado nos Ajustes
                        model.reloadCalendars()
                    }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Mostra o aviso também com o app aberto.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
