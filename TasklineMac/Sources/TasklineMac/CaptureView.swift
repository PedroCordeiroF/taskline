import AppKit
import SwiftUI
import TasklineCore

/// Captura rápida: etiquetas aparecem enquanto se digita.
struct CaptureView: View {
    @EnvironmentObject private var model: AppModel
    var close: () -> Void
    /// Só na janelinha flutuante: avisa a altura para o `NSPanel` acompanhar.
    var onHeight: ((CGFloat) -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var text = UserDefaults.standard.string(forKey: "smokeCaptureText") ?? ""
    @State private var ignored: Set<String> = []
    @FocusState private var focused: Bool

    private var result: QuickCapture.Result {
        QuickCapture.parse(text, today: model.today, projects: model.snapshot.projects, ignoring: ignored)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("O que precisa fazer? Ex.: revisar qua 14h 1h #casa !alta", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1...5)
                .focused($focused)
                .onSubmit { submit(open: false) }
                .onKeyPress(.tab) {
                    guard let first = suggestions.first else { return .ignored }
                    text = QuickCapture.complete(text, with: first)
                    return .handled
                }
                .onChange(of: text) { old, new in
                    // no macOS o ⏎ pode inserir a quebra em vez de enviar
                    let line = CaptureText.singleLine(old: old, new: new)
                    guard line.text != new else { return }
                    text = line.text
                    if line.submit { submit(open: false) }
                }
            projectSuggestions
            chips
            HStack {
                Text("#projeto (Tab) · !alta · ⏎ criar · ⌘⏎ abrir · Esc").font(.system(size: 11)).foregroundStyle(TLColor.muted)
                Spacer()
                Button("Abrir") { submit(open: true) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(PillStyle())
                Button("Criar") { submit(open: false) }.buttonStyle(AeliraButtonStyle(.primary))
                    .disabled(result.title.isEmpty)
                    .opacity(result.title.isEmpty ? 0.45 : 1)
            }
        }
        .foregroundStyle(TLColor.text)
        .padding(20)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .background(TLColor.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(TLColor.edge))
        .onAppear { focused = true }
        .onExitCommand { close() }
        .animation(onHeight != nil || reduceMotion ? nil : .easeOut(duration: 0.12), value: text)
    }

    private var suggestions: [Project] {
        QuickCapture.suggestions(for: text, projects: model.snapshot.projects)
    }

    @ViewBuilder private var projectSuggestions: some View {
        let list = suggestions
        if !list.isEmpty {
            HStack(spacing: 6) {
                ForEach(list) { project in
                    Button {
                        text = QuickCapture.complete(text, with: project)
                        focused = true
                    } label: {
                        Label(project.name, systemImage: "folder").lineLimit(1)
                    }
                    .buttonStyle(PillStyle())
                }
            }
        }
    }

    @ViewBuilder private var chips: some View {
        let typing = !QuickCapture.suggestions(for: text, projects: model.snapshot.projects).isEmpty
        let list = result.chips.filter { !(typing && $0.kind == .project) }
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

/// Conteúdo da janelinha: folga transparente para a sombra e altura medida.
private struct PanelContent: View {
    static let margin: CGFloat = 24
    var close: () -> Void
    var onHeight: (CGFloat) -> Void

    var body: some View {
        CaptureView(close: close, onHeight: onHeight)
            .shadow(color: Color.black.opacity(0.28), radius: 14, y: 6)
            .padding(Self.margin)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
            .frame(maxHeight: .infinity, alignment: .top)
    }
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
        // a sombra do sistema desenha um segundo contorno; a sombra é a do SwiftUI
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = PanelContent(close: { [weak self] in self?.close() },
                                onHeight: { [weak self] height in
                                    DispatchQueue.main.async { self?.resize(height: height) }
                                })
            .environmentObject(model)
            .preferredColorScheme(model.theme.scheme)
            .kuroeFocus()
        // a janelinha não herda a aparência da janela principal: segue o tema escolhido no app
        panel.appearance = model.theme.scheme.flatMap { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua) }
        let host = NSHostingView(rootView: view)
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        // daqui em diante quem manda no tamanho é `resize`
        host.sizingOptions = []
        // a tela onde está o ponteiro: é para onde a pessoa está olhando
        let pointer = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main {
            let frame = screen.visibleFrame
            // o cartão fica a 24 do topo; a janela inclui a folga da sombra
            panel.setFrameTopLeftPoint(NSPoint(x: frame.midX - panel.frame.width / 2,
                                               y: frame.maxY - 24 + PanelContent.margin))
        }
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }

    /// Cresce ou encolhe para baixo, com o topo parado.
    private func resize(height: CGFloat) {
        guard let panel, height > 0, abs(panel.frame.height - height) > 0.5 else { return }
        var frame = panel.frame
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        panel.setFrame(frame, display: true)
    }

    func close() {
        panel?.close()
        panel = nil
    }
}
