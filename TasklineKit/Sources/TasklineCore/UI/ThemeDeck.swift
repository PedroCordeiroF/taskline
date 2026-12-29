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
        setSurface(look.surface)
        setTheme(look.theme)
        look.restoreScheme()
    }

    public func openThemeHud<H: StudioHost>(_ query: String, host: H) {
        paletteOpen = false
        beginLook(host)
        themeQuery = query
        deckFront = nil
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
            PillSegments("Modo", selection: Binding(
                get: { host.schemeName == "Sistema" ? (scheme == .dark ? "Escuro" : "Claro") : host.schemeName },
                set: { studio.beginLook(host); host.schemeName = $0 }), options: ["Escuro", "Claro"], expands: true) { $0 }
                .id(studio.stamp)
            PillSegments("Superfície", selection: Binding(
                get: { Appearance.surface },
                set: { studio.beginLook(host); studio.setSurface($0) }),
                options: SurfaceStyle.allCases, expands: true) { $0.title }
                .id(studio.stamp)
            if themes.isEmpty {
                Text("Nenhum tema com esse nome.").font(.callout).foregroundStyle(TLColor.muted)
                    .frame(maxWidth: .infinity, minHeight: 176)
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
        .frame(maxWidth: .infinity, minHeight: 176, alignment: .top)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: front)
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
        let on = Appearance.themeID == theme.id
        return Button {
            if depth == 0 {
                show(theme.id)
                studio.applyLook()
                applied()
            } else {
                show(theme.id)
            }
        } label: {
            HStack(spacing: 10) {
                HStack(spacing: -4) {
                    ForEach(theme.dots.indices, id: \.self) { i in
                        Circle().fill(TLColor.swatch(theme.dots[i])).frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(TLColor.edge))
                    }
                }
                .frame(width: 62, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.name).font(.callout.weight(.bold)).lineLimit(1)
                    Text(theme.subtitle).font(.caption2).foregroundStyle(TLColor.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(TLColor.accentText) }
            }
            .foregroundStyle(TLColor.text)
            // os cartões de trás não mostram texto, para o da frente não cortar o nome
            .opacity(depth == 0 ? 1 : 0)
            .padding(.horizontal, 14)
            .frame(height: 76)
            .background(TLColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? TLColor.accent : TLColor.edge))
            .shadow(color: Color.black.opacity(0.2), radius: 10, y: 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            // passar o ponteiro mostra o tema sem girar o leque
            guard studio.lookBefore != nil else { return }
            if inside { studio.previewTheme(theme.id) } else if themes.indices.contains(front) { studio.previewTheme(themes[front].id) }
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
                self.travel += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 24)
                if abs(self.travel) >= 24 {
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

/// O painel "Tema do Kuroe" que o ⌘K abre com `/`: na borda direita, sem escurecer o app.
public struct ThemeHud<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    @FocusState private var focused: Bool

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
                .onKeyPress(.upArrow) { deck.step(-1); return .handled }
                .onKeyPress(.downArrow) { deck.step(1); return .handled }
                .onKeyPress(.escape) { studio.closeThemeHud(apply: false); return .handled }
                .onSubmit { studio.closeThemeHud(apply: true) }
            deck
            #if os(macOS)
            Text("↑↓ troca · Enter aplica · Esc cancela").font(.caption2).foregroundStyle(TLColor.faint)
            #endif
        }
        .padding(16)
        .foregroundStyle(TLColor.text)
        #if os(macOS)
        .frame(width: 316)
        .background(TLColor.bg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(TLColor.edge).allowsHitTesting(false))
        .shadow(color: Color.black.opacity(0.3), radius: 28, y: 12)
        .onAppear { focused = true }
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
