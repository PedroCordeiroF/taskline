#if canImport(SwiftUI)
import SwiftUI
#if canImport(CoreSpotlight)
import CoreSpotlight
#endif

/// Pedidos que chegam de fora (Atalhos, Siri) enquanto o app abre.
@MainActor
public enum ExternalRequests {
    public static let linkRequested = Notification.Name("kuroe.link")
    public static let filesChanged = Notification.Name("kuroe.files")
    static var pending: DeepLink?

    public static func open(_ link: DeepLink) {
        pending = link
        NotificationCenter.default.post(name: linkRequested, object: nil)
    }

    public static func changedFiles() { NotificationCenter.default.post(name: filesChanged, object: nil) }
}

/// Um lugar só para `kuroe://`, toque no Spotlight e Atalhos, igual no Mac e no iPhone.
struct ExternalEntry<Host: StudioHost>: ViewModifier {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let host: Host

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                if let link = DeepLink(url) { studio.open(link: link, host: host) }
            }
            #if canImport(CoreSpotlight)
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                if let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String {
                    studio.open(spotlight: id, host: host)
                }
            }
            #endif
            .onAppear { consume() }
            .onReceive(NotificationCenter.default.publisher(for: ExternalRequests.linkRequested)) { _ in consume() }
            .onReceive(NotificationCenter.default.publisher(for: ExternalRequests.filesChanged)) { _ in
                studio.onFilesChanged?()
                studio.reload()
            }
    }

    /// Espera o app terminar de ler os arquivos antes de abrir o que foi pedido.
    private func consume() {
        Task { @MainActor in
            guard let link = ExternalRequests.pending else { return }
            ExternalRequests.pending = nil
            studio.open(link: link, host: host)
        }
    }
}

extension View {
    public func kExternalEntry<Host: StudioHost>(_ studio: StudioModel, host: Host) -> some View {
        modifier(ExternalEntry(studio: studio, host: host))
    }
}
#endif
