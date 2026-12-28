import SwiftUI
import TasklineCore

/// Captura rápida: uma camada no topo (não é `sheet`). A gota sai do "+" e se desdobra.
struct CaptureLayer: View {
    private enum Stage { case hidden, drop, pill, open }

    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage: Stage = .hidden

    var body: some View {
        ZStack {
            // fechada, não existe nada por cima da tela; este ponto só mantém a tarefa viva
            Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
            if stage != .hidden { layer }
        }
        .ignoresSafeArea(.keyboard)
        .task(id: model.captureOpen) { await animate(model.captureOpen) }
    }

    private var layer: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Color.black.opacity(stage == .drop ? 0 : 0.35)
                    .ignoresSafeArea()
                    .onTapGesture { model.captureOpen = false }
                    .accessibilityLabel("Fechar captura")
                if stage == .open {
                    CaptureCard()
                        .padding(.horizontal, 11)
                        .padding(.top, 10)
                        .transition(unfold)
                } else if !reduceMotion {
                    proxy(in: geo.size)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .accessibilityAddTraits(.isModal)
    }

    private var unfold: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .top).combined(with: .opacity)
    }

    private func proxy(in size: CGSize) -> some View {
        let pill = stage == .pill
        return Capsule()
            .fill(pill ? TLColor.card : TLColor.butter)
            .frame(width: pill ? size.width * 0.62 : 44, height: pill ? 30 : 52)
            .position(x: size.width / 2, y: pill ? 28 : size.height - 40)
    }

    private func animate(_ open: Bool) async {
        if open {
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.2)) { stage = .open }
                return
            }
            stage = .drop
            try? await Task.sleep(nanoseconds: 16_000_000)
            if Task.isCancelled { return }
            withAnimation(.easeOut(duration: 0.18)) { stage = .pill }
            try? await Task.sleep(nanoseconds: 170_000_000)
            if Task.isCancelled { return }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) { stage = .open }
        } else {
            if stage == .hidden { return }
            if reduceMotion {
                withAnimation(.easeIn(duration: 0.2)) { stage = .hidden }
                return
            }
            withAnimation(.easeIn(duration: 0.12)) { stage = .pill }
            try? await Task.sleep(nanoseconds: 120_000_000)
            if Task.isCancelled { return }
            withAnimation(.easeIn(duration: 0.18)) { stage = .drop }
            try? await Task.sleep(nanoseconds: 180_000_000)
            if !Task.isCancelled { stage = .hidden }
        }
    }
}

private struct CaptureCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var text = ""
    @State private var ignored: Set<String> = []
    @State private var shake: CGFloat = 0
    @FocusState private var focused: Bool

    private var result: QuickCapture.Result {
        QuickCapture.parse(text, today: model.today, projects: model.snapshot.projects, ignoring: ignored)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            TextField("O que precisa fazer?", text: $text, axis: .vertical)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1...4)
                .fixedSize(horizontal: false, vertical: true)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { submit(keepOpen: false) }
                .onChange(of: text) { old, new in
                    // campo de várias linhas: o ⏎ insere quebra, então é aqui que ele envia
                    let line = CaptureText.singleLine(old: old, new: new)
                    guard line.text != new else { return }
                    text = line.text
                    if line.submit { submit(keepOpen: false) }
                }
                .offset(x: shake)
            chips
            footer
            handle
        }
        .foregroundStyle(TLColor.text)
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 4)
        .background(TLColor.card, in: shape)
        .overlay(shape.strokeBorder(TLColor.edge))
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 20).onEnded { value in
            if value.translation.height < -30 { model.captureOpen = false }
        })
        .onAppear { focused = true }
        .onExitFocus(model.captureOpen) { focused = false }
    }

    private var chips: some View {
        let list = result.chips
        return FlowLayout {
            if list.isEmpty {
                ForEach(["hoje 14h", "1h", "!alta"], id: \.self) { hint in
                    Button(hint) { text = text.isEmpty ? hint + " " : text + " " + hint }
                        .buttonStyle(PillStyle())
                }
            }
            ForEach(list) { chip in
                Button { ignored.insert(chip.source) } label: {
                    Label(chip.label, systemImage: "xmark").labelStyle(.titleAndIcon)
                }
                .buttonStyle(PillStyle(filled: true))
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.65), value: list.map(\.id))
    }

    private var destination: String {
        let parsed = result
        if let unknown = parsed.unknownProject { return "#\(unknown) não existe: vai para a Caixa de entrada" }
        let task = parsed.task(today: model.today)
        return "Vai para " + (model.snapshot.project(task.projectID)?.name ?? "Caixa de entrada")
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(destination).font(.caption).foregroundStyle(TLColor.muted).contentTransition(.opacity)
            Spacer(minLength: 4)
            Button("Salvar") { submit(keepOpen: false) }.buttonStyle(PillStyle(filled: true))
            // teclado externo: ⌘⏎ salva e abre outra
            Button("") { submit(keepOpen: true) }
                .keyboardShortcut(.return, modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private var handle: some View {
        Capsule().fill(TLColor.edge)
            .frame(width: 40, height: 4)
            .frame(maxWidth: .infinity, minHeight: 20)
            .accessibilityLabel("Fechar")
            .accessibilityAddTraits(.isButton)
            .onTapGesture { model.captureOpen = false }
    }

    private func submit(keepOpen: Bool) {
        let parsed = result
        guard !parsed.title.isEmpty else {
            trembleField()
            return
        }
        model.create(parsed)
        text = ""
        ignored = []
        if keepOpen { focused = true } else { model.captureOpen = false }
    }

    private func trembleField() {
        focused = true
        if reduceMotion { return }
        shake = 10
        withAnimation(.spring(response: 0.25, dampingFraction: 0.25)) { shake = 0 }
    }
}

private extension View {
    /// Recolhe o teclado assim que a captura começa a fechar.
    func onExitFocus(_ open: Bool, perform action: @escaping () -> Void) -> some View {
        onChange(of: open) { _, value in
            if !value { action() }
        }
    }
}
