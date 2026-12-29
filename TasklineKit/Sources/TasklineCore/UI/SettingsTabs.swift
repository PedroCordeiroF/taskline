#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

public enum SettingsPage: String, CaseIterable, Identifiable, Sendable {
    case aparencia, sync, agentes, calendarios, atalhos
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .aparencia: return "Aparência & Temas"
        case .sync: return "Sync / GitHub"
        case .agentes: return "Agentes & Webhooks"
        case .calendarios: return "Calendário"
        case .atalhos: return "Atalhos"
        }
    }
    public var symbol: String {
        switch self {
        case .aparencia: return "paintpalette"
        case .sync: return "arrow.triangle.2.circlepath"
        case .agentes: return "sparkles"
        case .calendarios: return "calendar"
        case .atalhos: return "keyboard"
        }
    }
}

/// Configurações no desenho do app: abas à esquerda no Mac, em faixa no iPhone.
public struct SettingsShell<Page: View>: View {
    @ObservedObject private var studio: StudioModel
    private let close: () -> Void
    private let page: (SettingsPage) -> Page

    public init(studio: StudioModel, close: @escaping () -> Void, @ViewBuilder page: @escaping (SettingsPage) -> Page) {
        self.studio = studio
        self.close = close
        self.page = page
    }

    private var current: SettingsPage { SettingsPage(rawValue: studio.settingsTab) ?? .aparencia }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Configurações").font(.title3.weight(.semibold))
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.callout.weight(.bold)).foregroundStyle(TLColor.muted)
                        .frame(width: 32, height: 32).overlay(Circle().strokeBorder(TLColor.line)).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fechar configurações")
                // Esc desfaz a prévia primeiro; sem prévia, fecha
                .keyboardShortcut(studio.themeBeforePreview == nil ? KeyboardShortcut.cancelAction : nil)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            line
            #if os(macOS)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(SettingsPage.allCases) { tab($0) }
                    Spacer()
                }
                .padding(10)
                .frame(width: 212)
                Rectangle().fill(TLColor.line).frame(width: 1)
                scroller
            }
            #else
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(SettingsPage.allCases) { tab($0).id($0) }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .onAppear { proxy.scrollTo(current) }
            }
            line
            scroller
            #endif
        }
        .foregroundStyle(TLColor.text)
        #if os(macOS)
        .background(TLColor.bg.opacity(0.78))
        .background(.regularMaterial)
        #else
        .background(TLColor.bg)
        #endif
        .onDisappear { studio.revertTheme() }
    }

    private var line: some View { Rectangle().fill(TLColor.line).frame(height: 1) }

    private var scroller: some View {
        ScrollView {
            page(current)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                // redesenha quando o tema muda, sem perder a rolagem
                .id(studio.stamp)
        }
        // volta ao topo ao trocar de aba
        .id(current)
    }

    private func tab(_ item: SettingsPage) -> some View {
        let on = current == item
        return Button {
            studio.revertTheme()
            studio.settingsTab = item.rawValue
        } label: {
            HStack(spacing: 8) {
                Image(systemName: item.symbol).frame(width: 18).foregroundStyle(on ? TLColor.accentText : TLColor.muted)
                Text(item.title).font(.callout.weight(on ? .bold : .medium)).lineLimit(1)
                #if os(macOS)
                Spacer(minLength: 0)
                #endif
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .background(on ? TLColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? TLColor.edge : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Grupo com título discreto e linhas separadas por fios finos.
public struct SettingGroup<Content: View>: View {
    private let title: String
    private let content: Content

    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(TLColor.muted)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TLColor.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(TLColor.line).allowsHitTesting(false))
        }
    }
}

/// Uma linha de configuração: nome, explicação curta e o controle à direita.
public struct SettingRow<Control: View>: View {
    private let title: String
    private let detail: String
    private let divider: Bool
    private let control: Control

    public init(_ title: String, detail: String = "", divider: Bool = true, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.divider = divider
        self.control = control()
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.callout.weight(.semibold))
                    if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(TLColor.muted) }
                }
                Spacer(minLength: 8)
                control
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            if divider { Rectangle().fill(TLColor.line).frame(height: 1).padding(.leading, 12) }
        }
    }
}

/// Aba "Aparência & Temas": modo, superfície, carrossel de temas com prévia ao vivo e ícone Vela.
public struct AppearanceSettings<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    @Environment(\.colorScheme) private var scheme

    public init(studio: StudioModel, host: Host) {
        self.studio = studio
        self.host = host
    }

    private var themes: [AeliraTheme] { ThemeCatalog.all }
    private var index: Int { themes.firstIndex { $0.id == Appearance.themeID } ?? 0 }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingGroup("Modo e superfície") {
                SettingRow("Modo") {
                    PillSegments("Modo", selection: Binding(
                        get: { host.schemeName == "Sistema" ? (scheme == .dark ? "Escuro" : "Claro") : host.schemeName },
                        set: { host.schemeName = $0 }), options: ["Escuro", "Claro"]) { $0 }
                }
                SettingRow("Seguir o sistema") {
                    Toggle("Seguir o sistema", isOn: Binding(
                        get: { host.schemeName == "Sistema" },
                        set: { host.schemeName = $0 ? "Sistema" : (scheme == .dark ? "Escuro" : "Claro") }))
                        .labelsHidden().toggleStyle(.switch)
                }
                SettingRow("Superfície", detail: "Vidro vale na barra lateral e na barra do iPhone", divider: false) {
                    PillSegments("Superfície", selection: Binding(get: { Appearance.surface }, set: { studio.setSurface($0) }),
                                 options: SurfaceStyle.allCases) { $0.title }
                }
            }
            carousel
            SettingGroup("Ícone Vela") {
                HStack(spacing: 10) {
                    ForEach(VelaIcon.allCases) { thumb($0) }
                }
                .padding(12)
            }
        }
    }

    private var carousel: some View {
        SettingGroup("Temas") {
            HStack(spacing: 10) {
                ZStack {
                    ForEach(window, id: \.self) { i in
                        let d = i - index
                        themeRow(themes[i], distance: abs(d))
                            .background(TLColor.card, in: RoundedRectangle(cornerRadius: 10))
                            .scaleEffect(1 - CGFloat(abs(d)) * 0.09)
                            .offset(y: CGFloat(d) * 40)
                            .zIndex(Double(-abs(d)))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 220)
                dots
            }
            .padding(12)
            Rectangle().fill(TLColor.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    // as setas valem no teclado e no leitor de tela, sem ocupar a tela
                    HStack(spacing: 0) {
                        Button("Tema anterior") { step(-1) }.keyboardShortcut(.upArrow, modifiers: [])
                        Button("Próximo tema") { step(1) }.keyboardShortcut(.downArrow, modifiers: [])
                    }
                    .opacity(0.001)
                    .frame(width: 1, height: 1)
                    .clipped()
                    Text("\(index + 1) de \(themes.count)").font(.caption).foregroundStyle(TLColor.muted)
                    Spacer()
                    Button { studio.revertTheme() } label: { Text("Desfazer").lineLimit(1).fixedSize() }
                        .buttonStyle(AeliraButtonStyle())
                        .keyboardShortcut(.cancelAction)
                        .disabled(studio.themeBeforePreview == nil)
                        .opacity(studio.themeBeforePreview == nil ? 0.45 : 1)
                    Button { studio.applyTheme() } label: { Text("Aplicar tema").lineLimit(1).fixedSize() }
                        .buttonStyle(AeliraButtonStyle(filled: true))
                        .keyboardShortcut(.defaultAction)
                }
                #if os(macOS)
                Text("↑↓ navegar · Enter aplica · Esc cancela").font(.caption2).foregroundStyle(TLColor.faint)
                #endif
            }
            .padding(12)
        }
    }

    /// O tema em foco fica no meio, com até dois de cada lado.
    private var window: [Int] {
        themes.indices.filter { abs($0 - index) <= 2 }
    }

    /// Pontos ao lado: onde o foco está na lista.
    private var dots: some View {
        VStack(spacing: 2) {
            ForEach(themes.indices, id: \.self) { i in
                Button { studio.previewTheme(themes[i].id) } label: {
                    Circle().fill(i == index ? TLColor.accent : TLColor.edge)
                        .frame(width: 6, height: 6)
                        .frame(width: 18, height: 12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tema " + themes[i].name)
            }
        }
    }

    private func step(_ by: Int) {
        studio.previewTheme(themes[(index + by + themes.count) % themes.count].id)
    }

    private func themeRow(_ theme: AeliraTheme, distance: Int) -> some View {
        let on = Appearance.themeID == theme.id
        return Button { studio.previewTheme(theme.id) } label: {
            HStack(spacing: 10) {
                HStack(spacing: -4) {
                    ForEach(theme.dots.indices, id: \.self) { i in
                        Circle().fill(TLColor.swatch(theme.dots[i])).frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(TLColor.edge))
                    }
                }
                .frame(width: 56, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(theme.name).font(.callout.weight(.bold)).lineLimit(1)
                    Text(theme.subtitle).font(.caption2).foregroundStyle(TLColor.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(TLColor.accentText) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, on ? 10 : 6)
            .background(on ? TLColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? TLColor.accent : Color.clear))
            .opacity(on ? 1 : distance > 1 ? 0.65 : 0.85)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func thumb(_ icon: VelaIcon) -> some View {
        VelaThumb(icon: icon, selected: studio.icon == icon) { studio.setIcon(icon, host: host) }
    }
}

/// O ícone da família Vela, do tamanho que a tela pedir.
public struct VelaMark: View {
    private let icon: VelaIcon
    private let size: CGFloat

    public init(_ icon: VelaIcon, size: CGFloat) {
        self.icon = icon
        self.size = size
    }

    private var image: Image {
        let text: String
        switch icon {
        case .aurora: text = VelaThumbs.aurora
        case .peach: text = VelaThumbs.peach
        case .waves: text = VelaThumbs.waves
        }
        let data = Data(base64Encoded: text) ?? Data()
        #if os(macOS)
        return Image(nsImage: NSImage(data: data) ?? NSImage())
        #else
        return Image(uiImage: UIImage(data: data) ?? UIImage())
        #endif
    }

    public var body: some View {
        image.resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Opções que quase ninguém precisa, fechadas por padrão (M05).
public struct AdvancedSection<Content: View>: View {
    @State private var open: Bool
    private let content: Content

    public init(open: Bool = false, @ViewBuilder content: () -> Content) {
        _open = State(initialValue: open)
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption.weight(.bold))
                    Text("Avançado").font(.callout.weight(.semibold))
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(TLColor.muted)
            .accessibilityValue(open ? "aberto" : "fechado")
            if open { content }
        }
    }
}

/// Miniatura clicável de um ícone da família Vela.
struct VelaThumb: View {
    let icon: VelaIcon
    let selected: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 6) {
                VelaMark(icon, size: 56)
                Text(icon.title).font(.caption.weight(selected ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(selected ? TLColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? TLColor.accent : TLColor.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ícone \(icon.title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Aba "Sync / GitHub".
public struct SyncSettings<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host

    public init(studio: StudioModel, host: Host) {
        self.studio = studio
        self.host = host
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingGroup("Onde as coisas ficam") {
                SettingRow("Tarefas, projetos e hábitos",
                           detail: host.isDemo ? "Modo Demo: dados de exemplo, só neste aparelho." : host.syncStatus) {
                    EmptyView()
                }
                SettingRow("Arquivos do Estúdio", detail: "Arquivos .md neste aparelho. Cada mudança guarda a versão anterior.") {
                    Button("Copiar caminho") { Clipboard.copy(studio.vault.root.path) }.buttonStyle(AeliraButtonStyle())
                }
                SettingRow("GitHub", detail: host.isDemo ? "O modo Demo nunca envia nada." : "Repositório privado seu.",
                           divider: false) {
                    SyncBadge(sync: host.github) { Task { await host.github.syncNow() } }
                }
            }
            if host.isDemo {
                Button("Usar meus arquivos") { host.useMyFiles() }.buttonStyle(AeliraButtonStyle(filled: true))
            } else {
                GitHubSection(sync: host.github)
                Button("Ver o modo Demo") { host.useDemo() }.buttonStyle(AeliraButtonStyle())
            }
            Button {
                studio.settingsOpen = false
                // espera a folha de Configurações sair antes de abrir a próxima
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    studio.onboardingOpen = true
                }
            } label: { Label("Configurar em 3 passos", systemImage: "wand.and.stars") }
                .buttonStyle(AeliraButtonStyle(filled: true))
        }
    }
}

/// Conectar, ver conflitos e desconectar.
private struct GitHubSection: View {
    @ObservedObject var sync: GitHubSync

    var body: some View {
        SettingGroup("GitHub") {
            VStack(alignment: .leading, spacing: 10) {
                if let repo = sync.repo, !sync.needsToken {
                    Text(repo).font(.headline)
                    if case .failed(let message) = sync.status {
                        Text(message).font(.callout).foregroundStyle(TLColor.warn)
                    }
                    if !sync.conflicts.isEmpty {
                        Text("Os dois lados mudaram. As duas versões foram guardadas:\n" + sync.conflicts.joined(separator: "\n"))
                            .font(.callout).foregroundStyle(TLColor.warn).textSelection(.enabled)
                        Button("Entendi") { sync.clearConflicts() }.buttonStyle(AeliraButtonStyle())
                    }
                    HStack(spacing: 10) {
                        Button("Sincronizar agora") { Task { await sync.syncNow() } }.buttonStyle(AeliraButtonStyle())
                        Button("Desconectar") { sync.disconnect() }.buttonStyle(AeliraButtonStyle())
                    }
                } else {
                    GitHubConnectView(sync: sync)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
    }
}

/// Aba "Agentes & Webhooks".
public struct AgentSettings: View {
    public init() {}
    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingGroup("Agentes") {
                SettingRow("Tudo chega como rascunho", detail: "O que um agente produz espera o seu OK.") {
                    Image(systemName: "hand.raised").foregroundStyle(TLColor.muted)
                }
                SettingRow("Minha área é privada", detail: "Nunca é enviada sem você escolher.", divider: false) {
                    Image(systemName: "lock").foregroundStyle(TLColor.muted)
                }
            }
            SettingGroup("Webhooks") {
                SettingRow("Enviar ao agente", detail: "O pedido fica salvo em .aelira/outbox. Nenhum endereço externo é chamado.",
                           divider: false) {
                    Chip("Simulado", symbol: "clock", color: TLColor.warn)
                }
            }
        }
    }
}

/// Aba "Atalhos": seções, teclas em formato de tecla e o primeiro em destaque.
public struct ShortcutSettings: View {
    private let test: () -> Void

    public init(test: @escaping () -> Void) { self.test = test }

    private static let sections: [(String, [(String, String)])] = [
        ("Global", [("⌘⇧L", "Alternar Claro / Escuro"), ("⌘K", "Buscar ou agir"), ("⌘⇧T", "Temas e aparência"),
                    ("⌘,", "Configurações"), ("⌘\\", "Recolher a barra lateral"), ("⌘1", "Início"), ("⌘2", "Agenda"),
                    ("⌘3", "Tarefas"), ("⌘4", "Mapa Geral"), ("⌘N", "Nova tarefa"), ("N", "Capturar (fora de texto)"),
                    ("1 2 3", "Hoje, Semana, Mês (na Agenda)")]),
        ("Nota .md", [("⌘⇧D", "Diário de hoje"), ("⌘⇧P", "Propriedades da nota"), ("⌘⇧H", "Marca-texto no trecho")]),
        ("Grafo", [("⌘⇧G", "Abrir o grafo")]),
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Self.sections, id: \.0) { title, rows in
                SettingGroup(title) {
                    ForEach(rows.indices, id: \.self) { i in
                        row(rows[i].0, rows[i].1, featured: title == "Global" && i == 0, divider: i < rows.count - 1)
                    }
                }
            }
        }
    }

    private func row(_ keys: String, _ what: String, featured: Bool, divider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(what).font(.callout.weight(featured ? .bold : .regular))
                Spacer(minLength: 8)
                if featured { Button("Testar", action: test).buttonStyle(AeliraButtonStyle(filled: true)) }
                Keycap(keys)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(featured ? TLColor.accentSoft : Color.clear)
            if divider { Rectangle().fill(TLColor.line).frame(height: 1).padding(.leading, 12) }
        }
    }
}

public struct Keycap: View {
    private let text: String
    public init(_ text: String) { self.text = text }
    public var body: some View {
        Text(text)
            .font(.system(.caption, design: .rounded).weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(minWidth: 30)
            .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(TLColor.edge))
    }
}
#endif
