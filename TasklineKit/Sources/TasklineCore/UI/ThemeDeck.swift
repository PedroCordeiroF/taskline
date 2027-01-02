#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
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
        guard !query.isEmpty, let first = ThemeCatalog.search(query).first else { return }
        deckFront = first.id
        previewTheme(first.id)
    }

    /// Digitar no leque: leva a frente ao tema e mostra a prévia.
    public func typeTheme<H: StudioHost>(_ query: String, host: H) {
        beginLook(host)
        themeQuery = query
        focusDeck(filtered: query)
    }

    /// ← → no leque: troca claro e escuro.
    public func flipLookScheme<H: StudioHost>(_ host: H) {
        beginLook(host)
        #if os(macOS)
        let system = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        #else
        let system = UITraitCollection.current.userInterfaceStyle == .dark
        #endif
        let dark = host.schemeName == "Sistema" ? system : host.schemeName == "Escuro"
        host.schemeName = dark ? "Claro" : "Escuro"
    }

    /// Tab no leque: troca vidro e sólido.
    public func flipLookSurface<H: StudioHost>(_ host: H) {
        beginLook(host)
        setSurface(Appearance.surface == .glass ? .solid : .glass)
    }

    public func closeThemeHud(apply: Bool) {
        if apply { applyLook() } else { cancelLook() }
        themeHudOpen = false
    }
}

/// Modo, superfície e o leque de temas, no painel "Tema do Kuroe".
public struct ThemeDeck<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let applied: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
    @State private var wheel = WheelMonitor()
    #endif
    @State private var dragging = false
    private let railStep: CGFloat = 13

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
            row("Modo", key: "← →") {
                PillSegments("Modo", selection: Binding(
                    get: { host.schemeName == "Sistema" ? (scheme == .dark ? "Escuro" : "Claro") : host.schemeName },
                    set: { studio.beginLook(host); host.schemeName = $0 }), options: ["Escuro", "Claro"]) { $0 }
            }
            row("Superfície", key: "⇥") {
                PillSegments("Superfície", selection: Binding(
                    get: { Appearance.surface },
                    set: { studio.beginLook(host); studio.setSurface($0) }),
                    options: SurfaceStyle.allCases) { $0.title }
            }
            HStack(spacing: 8) {
                fan
                rail
            }
        }
    }

    private func row<Control: View>(_ label: String, key: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(TLColor.muted).accessibilityHidden(true)
            #if os(macOS)
            Keycap(key).accessibilityHidden(true)
            #endif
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
                    // o passo cresce para o nome do cartão de trás não ficar cortado
                    .offset(y: CGFloat([0, 60, 108][distance] * slot.depth.signum()))
                    .zIndex(Double(-distance))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 280)
        .overlay {
            if !studio.themeQuery.isEmpty {
                Text(studio.themeQuery + "|")
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(TLColor.text, in: Capsule())
                    .foregroundStyle(TLColor.bg)
                    .offset(y: -46)
                    .allowsHitTesting(false)
                    .accessibilityLabel("Buscando " + studio.themeQuery)
            }
        }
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
            // apaga só o conteúdo dos cartões de trás: o fundo opaco não deixa o vizinho vazar
            .opacity([1, 0.75, 0.45][depth])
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

    /// Um ponto por tema, na cor dele; o da frente fica alongado. No iPhone dá para arrastar.
    private var rail: some View {
        VStack(spacing: 0) {
            ForEach(Array(themes.enumerated()), id: \.element.id) { index, theme in
                Button { show(theme.id) } label: {
                    Capsule().fill(TLColor.swatch(scheme == .dark ? theme.dark.acc : theme.light.acc))
                        .opacity(index == front ? 1 : 0.75)
                        .frame(width: index == front ? 8 : 6, height: index == front ? 18 : 6)
                        .frame(width: 20, height: railStep)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tema " + theme.name)
                .accessibilityAddTraits(index == front ? .isSelected : [])
            }
        }
        #if os(iOS)
        .frame(width: 32)
        .contentShape(Rectangle())
        .highPriorityGesture(DragGesture(minimumDistance: 4)
            .onChanged { value in
                dragging = true
                let index = min(max(Int(value.location.y / railStep), 0), themes.count - 1)
                if index != front { show(themes[index].id) }
            }
            .onEnded { _ in dragging = false })
        .overlay(alignment: .topTrailing) {
            if dragging {
                Text(themes[front].name)
                    .font(.system(size: 13, weight: .bold))
                    .fixedSize()
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(TLColor.text, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(TLColor.bg)
                    .offset(x: -32, y: CGFloat(front) * railStep - 10)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        #endif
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
/// As teclas do leque valem com o foco na busca ou fora dela: o campo de texto engoliria tudo.
@MainActor private final class HudKeys {
    private var monitor: Any?

    func start(_ handle: @escaping @MainActor (UInt16, String) -> Bool) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                if let editor = event.window?.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
                guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
                return handle(event.keyCode, event.characters ?? "") ? nil : event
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
    var themed = Themed()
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
                Text("digite · ↑↓ · ↩ aplica")
                Spacer()
                Text(studio.themeQuery.isEmpty ? "esc desfaz" : "esc limpa")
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
            keys.start { code, typed in
                switch code {
                case 126: deck.step(-1)
                case 125: deck.step(1)
                case 123, 124: studio.flipLookScheme(host)
                case 48: studio.flipLookSurface(host)
                case 36, 76: studio.closeThemeHud(apply: true)
                // o primeiro Esc limpa a busca; o segundo desfaz e fecha
                case 53:
                    if studio.themeQuery.isEmpty { studio.closeThemeHud(apply: false) } else { studio.themeQuery = "" }
                case 51:
                    if !studio.themeQuery.isEmpty { studio.typeTheme(String(studio.themeQuery.dropLast()), host: host) }
                default:
                    let plain = typed.allSatisfy { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "&" || $0 == " " }
                    guard !typed.isEmpty, plain, !(studio.themeQuery.isEmpty && typed == " ") else { return false }
                    studio.typeTheme(studio.themeQuery + typed, host: host)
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
                Button("Escuro") { studio.flipLookScheme(host) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("Claro") { studio.flipLookScheme(host) }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("Superfície") { studio.flipLookSurface(host) }.keyboardShortcut(.tab, modifiers: [])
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
