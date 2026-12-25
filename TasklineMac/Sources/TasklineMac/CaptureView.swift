import AppKit
import SwiftUI
import TasklineCore

/// Captura rápida: etiquetas aparecem enquanto se digita.
struct CaptureView: View {
    @EnvironmentObject private var model: AppModel
    var close: () -> Void

    @State private var text = ""
    @State private var ignored: Set<String> = []
    @FocusState private var focused: Bool

    private var result: QuickCapture.Result {
        QuickCapture.parse(text, today: model.today, projects: model.snapshot.projects, ignoring: ignored)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("O que precisa fazer? Ex.: revisar qua 14h 1h #casa !alta", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 16, weight: .semibold))
                .focused($focused)
                .onSubmit { submit(open: false) }
            chips
            HStack {
                Text("⏎ criar · ⌘⏎ criar e abrir · Esc fechar").font(.system(size: 11)).foregroundStyle(TLColor.muted)
                Spacer()
                Button("Abrir") { submit(open: true) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(PillStyle())
                Button("Criar") { submit(open: false) }.buttonStyle(PillStyle(filled: true))
            }
        }
        .foregroundStyle(TLColor.text)
        .padding(20)
        .frame(width: 460)
        .background(TLColor.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(TLColor.edge))
        .onAppear { focused = true }
        .onExitCommand { close() }
    }

    @ViewBuilder private var chips: some View {
        let list = result.chips
        if !list.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(list) { chip in
                        Button { ignored.insert(chip.source) } label: {
                            Label(chip.label, systemImage: "xmark").labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(PillStyle())
                    }
                }
            }
        }
    }

    private func submit(open: Bool) {
        let parsed = result
        guard !parsed.title.isEmpty else { return }
        model.create(parsed, open: open)
        close()
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Janelinha no topo da tela para o atalho global, mesmo com o app em segundo plano.
@MainActor
final class CapturePanelController {
    private var panel: NSPanel?
    nonisolated init() {}

    func show(model: AppModel) {
        close()
        let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 160),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = CaptureView(close: { [weak self] in self?.close() })
            .environmentObject(model)
            .preferredColorScheme(model.theme.scheme)
        let host = NSHostingView(rootView: view)
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameTopLeftPoint(NSPoint(x: frame.midX - 230, y: frame.maxY - 24))
        }
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }

    func close() {
        panel?.close()
        panel = nil
    }
}
