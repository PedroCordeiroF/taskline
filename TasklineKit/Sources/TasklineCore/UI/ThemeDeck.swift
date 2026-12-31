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

/// Modo, superfície e o leque de temas. Vale no ⌘K, nas Configurações e no iPhone.
public struct ThemeDeck<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let applied: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
    @State private var wheel = WheelMonitor()
    #endif

    public init(studio: StudioModel, host: Host, applied: @escaping () -> Void = {}) {
        self.studio = studio
        self.host = host
        self.applied = applied
    }

    private var themes: [AeliraTheme] { ThemeCatalog.all }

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
            HStack(spacing: 8) {
                fan
                rail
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

    private struct Slot: Identifiable {
        let theme: AeliraTheme
        /// Posição em relação à frente: -2 e -1 acima, 1 e 2 abaixo.
        let depth: Int
        var id: String { theme.id }
    }

    private var slots: [Slot] {
        let count = themes.count
        return [0, 1, -1, 2, -2].prefix(count).map { Slot(theme: themes[(front + $0 + count) % count], depth: $0) }
    }

    private var fan: some View {
        ZStack {
            ForEach(slots) { slot in
                let distance = abs(slot.depth)
                card(slot.theme, depth: distance)
                    .scaleEffect([1, 0.9, 0.8][distance])
                    .opacity([1, 0.75, 0.45][distance])
                    .offset(y: CGFloat(slot.depth * 46))
                    .zIndex(Double(-distance))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 264)
        .contentShape(Rectangle())
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.72), value: front)
        #if os(macOS)
        // o ponteiro vale mesmo que a tela se redesenhe com o tema novo
        .onHover { WheelMonitor.inside = $0 }
        .onAppear { wheel.start { step($0) } }
        .onDisappear { wheel.stop() }
        #else
        .gesture(DragGesture(minimumDistance: 20).onEnded { step($0.translation.height < 0 ? 1 : -1) })
        #endif
    }

    private func card(_ theme: AeliraTheme, depth: Int) -> some View {
        let palette = scheme == .dark ? theme.dark : theme.light
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            show(theme.id)
            if depth == 0 {
                studio.applyLook()
                applied()
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(theme.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Text(theme.subtitle).font(.system(size: 11)).lineLimit(1)
                        .foregroundStyle(TLColor.swatch(palette.tx2))
                }
                Spacer(minLength: 0)
                ForEach(Array(theme.dots.prefix(4).enumerated()), id: \.offset) { dot in
                    Circle().fill(TLColor.swatch(dot.element)).frame(width: 12, height: 12)
                }
            }
            .foregroundStyle(TLColor.swatch(palette.tx))
            .padding(.horizontal, 16)
            .frame(height: 76)
            // sombra só no fundo da carta da frente, nunca no texto
            .background(shape.fill(TLColor.swatch(palette.bg))
                .shadow(color: Color.black.opacity(depth == 0 ? 0.18 : 0), radius: 10, y: 5))
            .overlay(shape.strokeBorder(depth == 0 ? TLColor.swatch(palette.accText) : TLColor.edge,
                                        lineWidth: depth == 0 ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tema " + theme.name)
        .accessibilityHint(depth == 0 ? "Aplica este tema" : "Traz para a frente")
        .accessibilityAddTraits(Appearance.themeID == theme.id ? .isSelected : [])
    }

    /// Um ponto por tema; o da frente fica alongado.
    private var rail: some View {
        VStack(spacing: 0) {
            ForEach(Array(themes.enumerated()), id: \.element.id) { index, theme in
                Button { show(theme.id) } label: {
                    Capsule().fill(index == front ? TLColor.accent : TLColor.faint.opacity(0.5))
                        .frame(width: 6, height: index == front ? 16 : 6)
                        .frame(width: 20)
                        .padding(.vertical, 2.5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tema " + theme.name)
                .accessibilityAddTraits(index == front ? .isSelected : [])
            }
        }
    }

    private func show(_ id: String) {
        studio.beginLook(host)
        studio.deckFront = id
        studio.previewTheme(id)
    }

    /// Troca na hora, sem confirmar.
    func step(_ by: Int) {
        show(themes[(front + by + themes.count) % themes.count].id)
    }
}

#if os(macOS)
/// A rodinha do mouse passa os temas enquanto o ponteiro está no leque.
@MainActor private final class WheelMonitor {
    static var inside = false
    private var monitor: Any?
    private var travel: CGFloat = 0
    private var last: TimeInterval = 0

    func start(_ step: @escaping @MainActor (Int) -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, WheelMonitor.inside else { return event }
                // o embalo do trackpad não passa temas sozinho
                guard event.momentumPhase.isEmpty else { return nil }
                if event.phase == .began { self.travel = 0 }
                // um tema por gesto: junta 32 pontos e descansa 115 ms
                guard event.timestamp - self.last >= 0.115 else { return nil }
                self.travel += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 32)
                if abs(self.travel) >= 32 {
                    step(self.travel < 0 ? 1 : -1)
                    self.travel = 0
                    self.last = event.timestamp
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

/// O painel "Tema do Kuroe" (botão da barra lateral ou `/` no ⌘K), sem escurecer o app.
public struct ThemeHud<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    #if os(macOS)
    @State private var keys = HudKeys()
    #endif

    public init(studio: StudioModel, host: Host) {
        self.studio = studio
        self.host = host
    }

    private var deck: ThemeDeck<Host> {
        ThemeDeck(studio: studio, host: host) { studio.closeThemeHud(apply: true) }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tema do Kuroe").font(.headline)
                Text("Prévia ao vivo").font(.caption).foregroundStyle(TLColor.muted)
            }
            deck
            #if os(macOS)
            HStack {
                Text("↑↓ navegar · ↩ aplica")
                Spacer()
                Text("esc desfaz")
            }
            .font(.caption2).foregroundStyle(TLColor.muted)
            #endif
        }
        .padding(16)
        .foregroundStyle(TLColor.text)
        #if os(macOS)
        .frame(width: 296)
        // a sombra é do painel: no conjunto, ela borrava a busca e os botões
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(TLColor.bg)
            .shadow(color: Color.black.opacity(0.18), radius: 20, y: 8))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(TLColor.edge).allowsHitTesting(false))
        .onAppear {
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
                Button("Aplicar") { studio.closeThemeHud(apply: true) }.buttonStyle(AeliraButtonStyle(.primary))
            }
            .padding(16)
            .background(TLColor.bg)
        }
        .background(TLColor.bg)
        // teclado físico no iPhone e iPad
        .background {
            HStack {
                Button("Tema anterior") { deck.step(-1) }.keyboardShortcut(.upArrow, modifiers: [])
                Button("Próximo tema") { deck.step(1) }.keyboardShortcut(.downArrow, modifiers: [])
                Button("Cancelar") { studio.closeThemeHud(apply: false) }.keyboardShortcut(.cancelAction)
                Button("Aplicar") { studio.closeThemeHud(apply: true) }.keyboardShortcut(.defaultAction)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
        #endif
    }
}
#endif
