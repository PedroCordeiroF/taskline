#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Está navegando pelo teclado? Tab liga, clique desliga.
@MainActor final class KeyboardNavigation: ObservableObject {
    static let shared = KeyboardNavigation()
    @Published private(set) var active = false

    private init() {
        #if os(macOS)
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            let click = event.type != .keyDown
            let tab = !click && event.keyCode == 48
            if click || tab {
                MainActor.assumeIsolated { if self?.active != tab { self?.active = tab } }
            }
            return event
        }
        #endif
    }
}

/// Anel fino no formato do próprio botão, só para quem navega pelo teclado.
@MainActor private struct KFocusRing<S: InsettableShape>: ViewModifier {
    var themed = Themed()
    let shape: S
    let focused: Bool?
    @Environment(\.isFocused) private var inherited
    @ObservedObject private var keyboard = KeyboardNavigation.shared

    func body(content: Content) -> some View {
        #if os(macOS)
        content.overlay(shape.strokeBorder(TLColor.accent, lineWidth: 2)
            .opacity((focused ?? inherited) && keyboard.active ? 1 : 0)
            .allowsHitTesting(false))
        #else
        content
        #endif
    }
}

extension View {
    public func kFocusRing<S: InsettableShape>(_ shape: S, focused: Bool? = nil) -> some View {
        modifier(KFocusRing(shape: shape, focused: focused))
    }

    /// Tira o retângulo azul do macOS, que ficava preso em volta dos botões arredondados.
    public func kuroeFocus() -> some View {
        #if os(macOS)
        return focusEffectDisabled()
        #else
        return self
        #endif
    }
}
#endif
