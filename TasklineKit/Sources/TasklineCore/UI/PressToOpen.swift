#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#endif

private struct CoveredKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Há algo por cima da janela (busca, ajustes, tarefa em pop-up): o clique não é dos itens de baixo.
    public var kCovered: Bool {
        get { self[CoveredKey.self] }
        set { self[CoveredKey.self] = newValue }
    }
}

#if os(macOS)
/// Abre ao apertar o botão do mouse, sem esperar o SwiftUI decidir se é toque ou arraste (TL-54).
/// O evento segue adiante: arraste e menu de contexto continuam iguais.
private struct PressToOpen: ViewModifier {
    let action: () -> Void
    @Environment(\.kCovered) private var covered
    @State private var monitor: Any?
    @State private var pressed = Date.distantPast

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                stop()
                guard inside, !covered else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
                    MainActor.assumeIsolated {
                        // folha e popover são outra janela; ⌃-clique abre o menu
                        guard event.window?.canBecomeMain == true, !event.modifierFlags.contains(.control) else { return }
                        pressed = Date()
                        action()
                    }
                    return event
                }
            }
            // reserva para quando o ponteiro já estava em cima; não repete o que o aperto já abriu
            .onTapGesture { if Date().timeIntervalSince(pressed) > 3 { action() } }
            .onChange(of: covered) { _, now in if now { stop() } }
            .onDisappear { stop() }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
#endif

extension View {
    /// No Mac abre já no aperto do mouse; no iPhone, no toque.
    @ViewBuilder func kOpensOnPress(_ action: @escaping () -> Void) -> some View {
        #if os(macOS)
        modifier(PressToOpen(action: action))
        #else
        onTapGesture(perform: action)
        #endif
    }
}
#endif
