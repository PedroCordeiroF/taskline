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
private struct PressArea: NSViewRepresentable {
    var themed = Themed()
    let action: () -> Void
    let enabled: Bool

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ view: Probe, context: Context) {
        view.action = action
        view.enabled = enabled
    }

    static func dismantleNSView(_ view: Probe, coordinator: ()) { Presses.shared.remove(view) }

    /// Só marca o lugar do item: não recebe clique nem atrapalha o arraste.
    final class Probe: NSView {
        var action: () -> Void = {}
        var enabled = true

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { Presses.shared.remove(self) } else { Presses.shared.add(self) }
        }

        /// O clique é na janela deste item, sem folha aberta, e dentro da parte dele que está à vista.
        func takes(_ event: NSEvent) -> Bool {
            guard enabled, let window, event.window === window, window.attachedSheet == nil,
                  !isHiddenOrHasHiddenAncestor else { return false }
            return visibleRect.intersection(bounds).contains(convert(event.locationInWindow, from: nil))
        }
    }
}

/// Um só monitor para todos os itens, e no máximo um item por aperto.
@MainActor
private final class Presses {
    static let shared = Presses()
    private let probes = NSHashTable<PressArea.Probe>.weakObjects()
    private var monitor: Any?

    func add(_ probe: PressArea.Probe) {
        probes.add(probe)
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            MainActor.assumeIsolated { Presses.shared.press(event) }
            return event
        }
    }

    func remove(_ probe: PressArea.Probe) { probes.remove(probe) }

    private func press(_ event: NSEvent) {
        // ⌃-clique abre o menu de contexto
        guard !event.modifierFlags.contains(.control) else { return }
        probes.allObjects.first { $0.takes(event) }?.action()
    }
}

private struct PressToOpen: ViewModifier {
    var themed = Themed()
    let action: () -> Void
    @Environment(\.kCovered) private var covered

    func body(content: Content) -> some View {
        content.background(PressArea(action: action, enabled: !covered))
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
