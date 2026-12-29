import SwiftUI
import TasklineCore

/// Captura rápida: uma camada no topo (não é `sheet`).
/// Só existe aberta ou fechada, conforme `model.captureOpen`: não há estado intermediário para travar.
struct CaptureLayer: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            // fechada, não existe nada por cima da tela
            if model.captureOpen {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { model.captureOpen = false }
                    .accessibilityLabel("Fechar captura")
                    .transition(.opacity)
                    .zIndex(1)
                CaptureCard()
                    .padding(.horizontal, 11)
                    .padding(.top, 10)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .accessibilityAddTraits(.isModal)
                    .transition(unfold)
                    .zIndex(2)
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.8),
                   value: model.captureOpen)
        .ignoresSafeArea(.keyboard)
    }

    private var unfold: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.7, anchor: .top).combined(with: .opacity)
    }
}

private struct CaptureCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var text = UserDefaults.standard.string(forKey: "smokeCaptureText") ?? ""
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
            projectSuggestions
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
        // reabrir durante a animação de saída reaproveita o cartão: o foco segue o estado
        .onChange(of: model.captureOpen) { _, open in focused = open }
    }

    @ViewBuilder private var projectSuggestions: some View {
        let list = QuickCapture.suggestions(for: text, projects: model.snapshot.projects)
        if !list.isEmpty {
            FlowLayout {
                ForEach(list) { project in
                    Button {
                        text = QuickCapture.complete(text, with: project)
                    } label: {
                        Label(project.name, systemImage: "folder")
                    }
                    .buttonStyle(PillStyle())
                }
            }
        }
    }

    private var chips: some View {
        let typing = !QuickCapture.suggestions(for: text, projects: model.snapshot.projects).isEmpty
        let list = result.chips.filter { !(typing && $0.kind == .project) }
        return FlowLayout {
            if list.isEmpty {
                ForEach(["hoje 14h", "1h", "!alta", "#"], id: \.self) { hint in
                    Button(hint == "#" ? "#projeto" : hint) {
                        let base = text.isEmpty || text.hasSuffix(" ") ? text : text + " "
                        text = base + (hint == "#" ? hint : hint + " ")
                    }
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
            Button("Salvar") { submit(keepOpen: false) }.buttonStyle(AeliraButtonStyle(.primary))
                .disabled(result.title.isEmpty)
                .opacity(result.title.isEmpty ? 0.45 : 1)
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
