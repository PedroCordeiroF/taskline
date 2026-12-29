#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Aparência antes da prévia, para o Esc devolver tudo como estava.
public struct ThemeLook {
    let theme: String
    let surface: SurfaceStyle
    let restoreScheme: @MainActor () -> Void
}

extension StudioModel {
    /// Guarda a aparência atual uma vez só; quem vier depois não sobrescreve.
    public func beginLook<H: StudioHost>(_ host: H) {
        guard lookBefore == nil else { return }
        let scheme = host.schemeName
        lookBefore = ThemeLook(theme: Appearance.themeID, surface: Appearance.surface,
                               restoreScheme: { host.schemeName = scheme })
    }

    /// A escolha fica; é ela que volta ao abrir o app.
    public func applyLook() {
        lookBefore = nil
        deckFront = nil
        #if os(macOS)
        WheelMonitor.inside = false
        #endif
        applyTheme()
    }

    public func cancelLook() {
        guard let look = lookBefore else { return }
        lookBefore = nil
        deckFront = nil
        #if os(macOS)
        WheelMonitor.inside = false
        #endif
        setSurface(look.surface)
        setTheme(look.theme)
        look.restoreScheme()
    }

    public func openThemeHud<H: StudioHost>(_ query: String, host: H) {
        paletteOpen = false
        beginLook(host)
        themeQuery = query
        // a frente fica fixa: passar o ponteiro mostra outro tema sem girar o leque
        deckFront = Appearance.themeID
        themeHudOpen = true
        focusDeck(filtered: query)
    }

    /// Leva a frente do leque ao primeiro tema que bate com a busca.
    func focusDeck(filtered query: String) {
        guard !query.isEmpty,
              let first = ThemeCatalog.all.first(where: { $0.name.localizedStandardContains(query) }) else { return }
        deckFront = first.id
        previewTheme(first.id)
    }

    public func closeThemeHud(apply: Bool) {
        if apply { applyLook() } else { cancelLook() }
        themeHudOpen = false
    }
}

/// Modo, superfície e um leque de três temas. Vale no ⌘K, nas Configurações e no iPhone.
public struct ThemeDeck<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let query: String
    private let applied: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
    @State private var wheel = WheelMonitor()
    #endif

    public init(studio: StudioModel, host: Host, query: String = "", applied: @escaping () -> Void = {}) {
        self.studio = studio
        self.host = host
        self.query = query
        self.applied = applied
    }

    private var themes: [AeliraTheme] {
        query.isEmpty ? ThemeCatalog.all : ThemeCatalog.all.filter { $0.name.localizedStandardContains(query) }
    }

    private var front: Int {
        let id = studio.deckFront ?? Appearance.themeID
        return themes.firstIndex { $0.id == id } ?? 0
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("Modo") {
                PillSegments("Modo", selection: Binding(
                    get: { host.schemeName == "Sistema" ? (scheme == .dark ? "Escuro" : "Claro") : host.schemeName },
                    set: { studio.beginLook(host); host.schemeName = $0 }), options: ["Escuro", "Claro"]) { $0 }
                    .id(studio.stamp)
            }
            row("Superfície") {
                PillSegments("Superfície", selection: Binding(
                    get: { Appearance.surface },
                    set: { studio.beginLook(host); studio.setSurface($0) }),
                    options: SurfaceStyle.allCases) { $0.title }
                    .id(studio.stamp)
            }
            if themes.isEmpty {
                Text("Nenhum tema com esse nome.").font(.callout).foregroundStyle(TLColor.muted)
                    .frame(maxWidth: .infinity, minHeight: fanHeight)
            } else {
                fan
                HStack {
                    Text("\(front + 1) de \(themes.count)").font(.caption).foregroundStyle(TLColor.muted)
                    Spacer()
                    arrow("chevron.up", "Tema anterior", -1)
                    arrow("chevron.down", "Próximo tema", 1)
                }
            }
        }
    }

    private func row<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(TLColor.muted).accessibilityHidden(true)
            Spacer(minLength: 8)
            control()
        }
    }

    #if os(macOS)
    private var cardHeight: CGFloat { 150 }
    #else
    private var cardHeight: CGFloat { 128 }
    #endif

    /// A terceira carta termina em 92 + 80% da altura.
    private var fanHeight: CGFloat { 92 + cardHeight * 0.8 }

    private var fan: some View {
        let themes = themes
        let count = min(themes.count, 3)
        return ZStack(alignment: .top) {
            ForEach(0..<count, id: \.self) { depth in
                let theme = themes[(front + depth) % themes.count]
                card(theme, depth: depth)
                    .scaleEffect([1, 0.9, 0.8][depth], anchor: .top)
                    .offset(y: [0, 46, 92][depth])
                    .opacity([1, 0.72, 0.36][depth])
                    .blur(radius: [0, 0.6, 1.4][depth])
                    .zIndex(Double(-depth))
            }
        }
        .frame(maxWidth: .infinity, minHeight: fanHeight, alignment: .top)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: front)
        #if os(macOS)
        // o ponteiro vale mesmo que a tela se redesenhe com o tema novo
        .onHover { inside in
            WheelMonitor.inside = inside
            // saiu do leque: volta o tema da carta da frente
            if !inside, studio.lookBefore != nil, themes.indices.contains(front) { studio.previewTheme(themes[front].id) }
        }
        .onAppear { wheel.start { step($0) } }
        .onDisappear { wheel.stop() }
        #else
        .gesture(DragGesture(minimumDistance: 20).onEnded { step($0.translation.height < 0 ? 1 : -1) })
        #endif
    }

    /// Cada carta é uma miniatura do tema, com o nome embaixo: é o pedaço que aparece nas de trás.
    private func card(_ theme: AeliraTheme, depth: Int) -> some View {
        let on = Appearance.themeID == theme.id
        let palette = scheme == .dark ? theme.dark : theme.light
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button {
            if depth == 0 {
                show(theme.id)
                studio.applyLook()
                applied()
            } else {
                show(theme.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Capsule().fill(TLColor.swatch(palette.tx3)).frame(width: 120, height: 7)
                    Spacer(minLength: 8)
                    HStack(spacing: 6) {
                        Capsule().fill(TLColor.swatch(palette.acc)).frame(width: 72, height: 18)
                        Spacer(minLength: 0)
                        ForEach(theme.dots.indices, id: \.self) { i in
                            Circle().fill(TLColor.swatch(theme.dots[i])).frame(width: 12, height: 12)
                        }
                    }
                }
                .padding(10)
                .background(TLColor.swatch(palette.s1), in: RoundedRectangle(cornerRadius: 8))
                HStack(spacing: 6) {
                    Text(theme.name).font(.callout.weight(.bold)).lineLimit(1).layoutPriority(1)
                    Text(theme.subtitle).font(.caption2).lineLimit(1)
                        .foregroundStyle(TLColor.swatch(palette.tx2))
                    Spacer(minLength: 0)
                    if on {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(TLColor.swatch(palette.accText))
                    }
                }
                .frame(height: 18)
            }
            .foregroundStyle(TLColor.swatch(palette.tx))
            .padding([.horizontal, .top], 12)
            .padding(.bottom, 8)
            .frame(height: cardHeight)
            // sombra só no fundo da carta da frente, nunca no texto
            .background(shape.fill(TLColor.swatch(palette.bg))
                .shadow(color: Color.black.opacity(depth == 0 ? 0.12 : 0), radius: 8, y: 4))
            .overlay(shape.strokeBorder(on ? TLColor.accent : TLColor.edge))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            // só a entrada: a saída é tratada no leque, para a tela redesenhada não piscar
            guard inside, studio.lookBefore != nil else { return }
            if studio.deckFront == nil { studio.deckFront = themes[front].id }
            studio.previewTheme(theme.id)
        }
        .accessibilityLabel("Tema " + theme.name)
        .accessibilityHint(depth == 0 ? "Aplica este tema" : "Traz para a frente")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func arrow(_ symbol: String, _ label: String, _ by: Int) -> some View {
        Button { step(by) } label: {
            Image(systemName: symbol).frame(width: KMetrics.control, height: KMetrics.control)
                .background(TLColor.card2, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func show(_ id: String) {
        studio.beginLook(host)
        studio.deckFront = id
        studio.previewTheme(id)
    }

    /// Troca na hora, sem confirmar.
    func step(_ by: Int) {
        guard !themes.isEmpty else { return }
        show(themes[(front + by + themes.count) % themes.count].id)
    }
}

#if os(macOS)
/// A rodinha do mouse passa os temas enquanto o ponteiro está no leque.
@MainActor private final class WheelMonitor {
    static var inside = false
    private var monitor: Any?
    private var travel: CGFloat = 0

    func start(_ step: @escaping @MainActor (Int) -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, WheelMonitor.inside else { return event }
                // o embalo do trackpad não passa temas sozinho
                guard event.momentumPhase.isEmpty else { return nil }
                if event.phase == .began { self.travel = 0 }
                self.travel += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 40)
                if abs(self.travel) >= 40 {
                    step(self.travel < 0 ? 1 : -1)
                    self.travel = 0
                }
                return nil
            }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
#endif

#if os(macOS)
/// ↑↓, Enter e Esc valem com o foco na busca ou fora dela: o campo de texto engole as setas.
@MainActor private final class HudKeys {
    private var monitor: Any?

    func start(_ handle: @escaping @MainActor (UInt16) -> Bool) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                if let editor = event.window?.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
                guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
                return handle(event.keyCode) ? nil : event
            }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
#endif

/// O painel "Tema do Kuroe" que o ⌘K abre com `/`: na borda direita, sem escurecer o app.
public struct ThemeHud<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    @FocusState private var focused: Bool
    #if os(macOS)
    @State private var keys = HudKeys()
    #endif

    public init(studio: StudioModel, host: Host) {
        self.studio = studio
        self.host = host
    }

    private var deck: ThemeDeck<Host> {
        ThemeDeck(studio: studio, host: host, query: studio.themeQuery) { studio.closeThemeHud(apply: true) }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tema do Kuroe").font(.headline)
                Text("Prévia ao vivo").font(.caption).foregroundStyle(TLColor.muted)
            }
            TextField("Filtrar tema…", text: $studio.themeQuery)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(.horizontal, 10)
                .frame(height: KMetrics.control)
                .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 8))
                .onChange(of: studio.themeQuery) { _, query in studio.focusDeck(filtered: query) }
                #if os(iOS)
                .onKeyPress(.upArrow) { deck.step(-1); return .handled }
                .onKeyPress(.downArrow) { deck.step(1); return .handled }
                .onKeyPress(.escape) { studio.closeThemeHud(apply: false); return .handled }
                .onSubmit { studio.closeThemeHud(apply: true) }
                #endif
            deck
            #if os(macOS)
            Text("↑↓ troca · Enter aplica · Esc cancela").font(.caption2).foregroundStyle(TLColor.faint)
            #endif
        }
        .padding(16)
        .foregroundStyle(TLColor.text)
        #if os(macOS)
        .frame(width: 316)
        // a sombra é do painel: no conjunto, ela borrava a busca e os botões
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(TLColor.bg)
            .shadow(color: Color.black.opacity(0.18), radius: 20, y: 8))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(TLColor.edge).allowsHitTesting(false))
        .onAppear {
            // o campo do ⌘K ainda está saindo da tela neste instante
            Task { @MainActor in focused = true }
            keys.start { code in
                switch code {
                case 126: deck.step(-1)
                case 125: deck.step(1)
                case 36, 76: studio.closeThemeHud(apply: true)
                case 53: studio.closeThemeHud(apply: false)
                default: return false
                }
                return true
            }
        }
        .onDisappear { keys.stop() }
        #else
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        // os botões ficam presos no rodapé, mesmo na folha de meia altura
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Button("Cancelar") { studio.closeThemeHud(apply: false) }.buttonStyle(AeliraButtonStyle())
                Spacer()
                Button("Aplicar tema") { studio.closeThemeHud(apply: true) }.buttonStyle(AeliraButtonStyle(.primary))
            }
            .padding(16)
            .background(TLColor.bg)
        }
        .background(TLColor.bg)
        #endif
    }
}
#endif
