#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension View {
    /// Atalho com a combinação escolhida pela pessoa.
    public func kShortcut(_ action: ShortcutAction, _ map: ShortcutMap) -> some View {
        let combo = map.combo(action)
        var modifiers: EventModifiers = []
        if combo.command { modifiers.insert(.command) }
        if combo.shift { modifiers.insert(.shift) }
        if combo.option { modifiers.insert(.option) }
        if combo.control { modifiers.insert(.control) }
        return keyboardShortcut(KeyEquivalent(Character(combo.key)), modifiers: modifiers)
    }
}

/// Enquanto grava uma tecla, os atalhos do app não podem disparar.
@MainActor
public final class ShortcutRecording: ObservableObject {
    public static let shared = ShortcutRecording()
    @Published public var action: ShortcutAction?
}

/// Ouve a próxima combinação. Devolve nil no Esc.
struct KeyRecorder: View {
    var themed = Themed()
    let done: (KeyCombo?) -> Void

    #if os(macOS)
    @State private var monitor: Any?

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onAppear {
                // o monitor vê a tecla antes dos menus
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    if event.keyCode == 53 {
                        done(nil)
                    } else {
                        let flags = event.modifierFlags
                        done(KeyCombo(event.characters(byApplyingModifiers: []) ?? "",
                                      command: flags.contains(.command), shift: flags.contains(.shift),
                                      option: flags.contains(.option), control: flags.contains(.control),
                                      keyCode: Int(event.keyCode)))
                    }
                    return nil
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
    #else
    var body: some View { Capture(done: done).frame(width: 1, height: 1) }

    private struct Capture: UIViewRepresentable {
        var themed = Themed()
        let done: (KeyCombo?) -> Void

        func makeUIView(context: Context) -> CaptureView {
            let view = CaptureView()
            view.done = done
            DispatchQueue.main.async { view.becomeFirstResponder() }
            return view
        }

        func updateUIView(_ view: CaptureView, context: Context) { view.done = done }
    }

    private final class CaptureView: UIView {
        var done: ((KeyCombo?) -> Void)?
        override var canBecomeFirstResponder: Bool { true }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            for press in presses {
                guard let key = press.key else { continue }
                if key.keyCode == .keyboardEscape {
                    done?(nil)
                    return
                }
                let text = key.charactersIgnoringModifiers
                // só ⌘, ⇧, ⌥ ou ⌃ sozinhos: espera a tecla
                guard text.count == 1 else { continue }
                let flags = key.modifierFlags
                done?(KeyCombo(text, command: flags.contains(.command), shift: flags.contains(.shift),
                               option: flags.contains(.alternate), control: flags.contains(.control)))
                return
            }
            super.pressesBegan(presses, with: event)
        }
    }
    #endif
}
#endif
