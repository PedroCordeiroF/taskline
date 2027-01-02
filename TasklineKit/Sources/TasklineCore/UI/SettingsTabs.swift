#if canImport(SwiftUI)
import SwiftUI
import UniformTypeIdentifiers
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
        case .aparencia: return "Aparência"
        case .sync: return "Sync / GitHub"
        case .agentes: return "Agentes e Webhooks"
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
    var themed = Themed()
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
        frame
            .foregroundStyle(TLColor.text)
            #if os(macOS)
            .background(TLColor.bg.opacity(0.82))
            .background(.regularMaterial)
            #else
            .background(TLColor.bg)
            #endif
            .onDisappear { studio.applyLook() }
    }

    /// No Mac o fechar mora num cabeçalho fixo da coluna da direita, fora da rolagem dos cartões.
    @ViewBuilder private var frame: some View {
        #if os(macOS)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                title.padding(.horizontal, 10).padding(.bottom, 12)
                ForEach(SettingsPage.allCases) { tab($0) }
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    KuroeMark(size: 18)
                    Text(versionLine).font(.caption).foregroundStyle(TLColor.muted)
                }
                .padding(.horizontal, 10)
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 24)
            .frame(width: 208)
            Rectangle().fill(TLColor.line).frame(width: 1)
            VStack(spacing: 0) {
                HStack {
                    Text(current.title).font(.system(size: 17, weight: .bold)).lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    closeButton
                }
                .padding(.leading, 32)
                .padding(.trailing, 16)
                .frame(height: 64)
                Rectangle().fill(TLColor.line).frame(height: 1)
                scroller
            }
        }
        #else
        VStack(spacing: 0) {
            HStack {
                title
                Spacer()
                closeButton
            }
            .padding(.horizontal, 18)
            .padding(.top, 22)
            // em linhas, para nenhuma aba ficar cortada
            TLChipFlow {
                ForEach(SettingsPage.allCases) { tab($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            scroller
        }
        #endif
    }

    private var title: some View {
        Text("Configurações")
            .font(.system(.title, design: .serif, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityAddTraits(.isHeader)
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark").font(.callout.weight(.semibold))
                .frame(width: closeSize, height: closeSize)
                .background(TLColor.card, in: Circle())
                .overlay(Circle().strokeBorder(TLColor.line))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Fechar configurações")
        // Esc desfaz a prévia primeiro; sem prévia, fecha
        .keyboardShortcut(studio.lookBefore == nil ? KeyboardShortcut.cancelAction : nil)
    }

    private var versionLine: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return version.map { "Kuroe " + $0 } ?? "Kuroe"
    }

    private var scroller: some View {
        ScrollView {
            page(current)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, verticalMargin)
                .padding(.horizontal, pageMargin)
        }
        #if os(macOS)
        // a barra do sistema é uma faixa clara no tema escuro
        .scrollIndicators(.never)
        #endif
        // volta ao topo ao trocar de aba
        .id(current)
    }

    #if os(macOS)
    private var pageMargin: CGFloat { 32 }
    private var verticalMargin: CGFloat { 20 }
    private var closeSize: CGFloat { 32 }
    #else
    private var pageMargin: CGFloat { 18 }
    private var verticalMargin: CGFloat { 18 }
    private var closeSize: CGFloat { 44 }
    #endif

    private func tab(_ item: SettingsPage) -> some View {
        let on = current == item
        #if os(macOS)
        let shape = AnyShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        #else
        let shape = AnyShape(Capsule())
        #endif
        return Button {
            studio.applyLook()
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
            .frame(minHeight: tabHeight)
            .background(on ? TLColor.accentSoft : Color.clear, in: shape)
            .overlay(shape.stroke(on ? TLColor.edge : Color.clear, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    #if os(macOS)
    private var tabHeight: CGFloat { 36 }
    #else
    private var tabHeight: CGFloat { 44 }
    #endif
}

/// Grupo com título discreto e linhas separadas por fios finos.
public struct SettingGroup<Content: View>: View {
    var themed = Themed()
    private let title: String
    private let content: Content

    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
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
    var themed = Themed()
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
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            if divider { Rectangle().fill(TLColor.line).frame(height: 1).padding(.leading, 12) }
        }
    }
}

/// Aba "Aparência & Temas": modo, superfície e a grade de temas na ordem das cores.
public struct AppearanceSettings<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    @Environment(\.colorScheme) private var scheme

    public init(studio: StudioModel, host: Host) {
        self.studio = studio
        self.host = host
    }

    #if os(macOS)
    private let columns = 5
    #else
    private let columns = 3
    #endif

    public var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 16) {
                #if os(macOS)
                HStack(spacing: 12) {
                    mode
                    surface
                    Spacer(minLength: 8)
                    follow
                }
                #else
                mode
                surface
                follow
                #endif
                grid
            }
            FontSettings(studio: studio)
            #if os(macOS)
            VimSettings()
            #endif
        }
    }

    private var mode: some View {
        PillSegments("Modo", selection: Binding(
            get: { host.schemeName == "Sistema" ? (scheme == .dark ? "Escuro" : "Claro") : host.schemeName },
            set: { host.schemeName = $0 }), options: ["Escuro", "Claro"]) { $0 }
    }

    private var surface: some View {
        PillSegments("Superfície", selection: Binding(get: { Appearance.surface }, set: { studio.setSurface($0) }),
                     options: SurfaceStyle.allCases) { $0.title }
    }

    private var follow: some View {
        HStack(spacing: 8) {
            Text("Seguir o sistema").font(.callout)
            Toggle("Seguir o sistema", isOn: Binding(
                get: { host.schemeName == "Sistema" },
                set: { host.schemeName = $0 ? "Sistema" : (scheme == .dark ? "Escuro" : "Claro") }))
                .toggleStyle(.kuroeHidden)
        }
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 12) {
            ForEach(ThemeCatalog.all) { theme in
                ThemeThumb(theme: theme, dark: scheme == .dark, selected: Appearance.themeID == theme.id) {
                    studio.setTheme(theme.id)
                }
            }
        }
    }
}

/// Miniatura do tema: fundo, barra lateral, linhas, cartão e destaque nas cores dele.
private struct ThemeThumb: View {
    var themed = Themed()
    let theme: AeliraTheme
    let dark: Bool
    let selected: Bool
    let pick: () -> Void

    var body: some View {
        let palette = dark ? theme.dark : theme.light
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 5) {
                preview(palette)
                HStack(spacing: 3) {
                    Text(theme.name).font(.caption.weight(selected ? .bold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(TLColor.accentText) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tema " + theme.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func line(_ color: UInt32, width: CGFloat, height: CGFloat = 3) -> some View {
        Capsule().fill(TLColor.swatch(color)).frame(width: width, height: height)
    }

    private func preview(_ palette: ThemePalette) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                line(palette.acc, width: 13)
                line(palette.tx3, width: 13)
                line(palette.tx3, width: 13)
                Spacer(minLength: 0)
            }
            .padding(6)
            .frame(maxHeight: .infinity)
            .background(TLColor.swatch(palette.side))
            VStack(alignment: .leading, spacing: 4) {
                line(palette.tx, width: 32, height: 4)
                line(palette.tx3, width: 48)
                line(palette.acc, width: 22)
                HStack(spacing: 4) {
                    Circle().strokeBorder(TLColor.swatch(palette.acc), lineWidth: 1.5).frame(width: 6, height: 6)
                    line(palette.tx3, width: 30)
                }
                .padding(4)
                .background(TLColor.swatch(palette.s1), in: RoundedRectangle(cornerRadius: 4))
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(height: 68)
        .background(TLColor.swatch(palette.bg))
        .clipShape(shape)
        .overlay(shape.strokeBorder(selected ? TLColor.accent : TLColor.edge, lineWidth: selected ? 2 : 1))
    }
}

/// Fonte das notas: título e texto do editor. O resto do app continua com a fonte do sistema.
private struct FontSettings: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    @AppStorage(KuroeFonts.key) private var font = "system"
    @State private var importing = false

    var body: some View {
        let choices = KuroeFonts.choices
        let current = choices.first { $0.id == font } ?? choices[0]
        SettingGroup("Fonte das notas") {
            sample(current.id)
            Rectangle().fill(TLColor.line).frame(height: 1)
            SettingRow("Fonte", detail: "Título e texto do editor") {
                KMenu("Fonte das notas", items: {
                    choices.map { choice in
                        KItem(choice.title, id: choice.id, checked: choice.id == current.id,
                              font: preview(choice.id, size: 14)) { font = choice.id }
                    }
                }) {
                    KCapsule(current.title)
                }
                .fixedSize()
                .accessibilityValue(current.title)
            }
            VStack(alignment: .leading, spacing: 6) {
                Button { importing = true } label: { Label("Adicionar fonte…", systemImage: "plus") }
                    .buttonStyle(AeliraButtonStyle())
                Text(".ttf ou .otf, só neste aparelho.").font(.caption).foregroundStyle(TLColor.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.font]) { result in
            guard case .success(let url) = result else { return }
            if let id = KuroeFonts.install(url) { font = id } else {
                studio.message = "Este arquivo não é uma fonte .ttf ou .otf válida."
            }
        }
    }

    private func preview(_ id: String, size: CGFloat, weight: KuroeFont.Weight = .regular) -> Font {
        Font(KuroeFonts.font(id, size: size, weight: weight) as CTFont)
    }

    /// Amostra grande: mostra o título, os acentos e os sinais das notas.
    private func sample(_ id: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Aa").font(preview(id, size: 64, weight: .bold))
            Text("Ideias boas merecem ser lidas.").font(preview(id, size: 20, weight: .bold))
            Text("çã õé 0123456789 · [[ligação]] · - [ ] tarefa")
                .font(preview(id, size: 14)).foregroundStyle(TLColor.muted)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [TLColor.accentSoft, Color.clear], startPoint: .topLeading, endPoint: .bottomTrailing))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Amostra da fonte")
    }
}

#if os(macOS)
private struct VimSettings: View {
    var themed = Themed()
    @AppStorage(VimState.key) private var vim = false

    var body: some View {
        SettingGroup("Editor") {
            SettingRow("Modo Vim", detail: "Opcional. Normal e Insert: h j k l, i a o, x dd yy p u, :w.", divider: false) {
                Toggle("Modo Vim", isOn: $vim)
                    .toggleStyle(.kuroeHidden)
                    .onChange(of: vim) { _, on in if on { VimState.shared.engine = VimEngine() } }
            }
        }
    }
}
#endif

/// Opções que quase ninguém precisa, fechadas por padrão (M05).
public struct AdvancedSection<Content: View>: View {
    var themed = Themed()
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

/// Aba "Sync / GitHub".
public struct SyncSettings<Host: StudioHost>: View {
    var themed = Themed()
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
                SettingRow("GitHub", detail: host.isDemo ? "O modo Demo nunca envia nada." : "Repositórios privados seus.",
                           divider: false) {
                    SyncBadge(sync: host.github) { Task { await host.github.syncNow() } }
                }
            }
            if host.isDemo {
                Button("Usar meus arquivos") { host.useMyFiles() }.buttonStyle(AeliraButtonStyle(filled: true))
            } else {
                GitHubSection(sync: host.github) {
                    studio.settingsOpen = false
                    studio.section = .changes
                }
            }
            SyncActions(sync: host.github, demo: host.isDemo, useDemo: { host.useDemo() }, openChanges: {
                studio.settingsOpen = false
                studio.section = .changes
            }, setUp: {
                studio.settingsOpen = false
                // espera a folha de Configurações sair antes de abrir a próxima
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    studio.onboardingOpen = true
                }
            })
        }
    }
}

/// As ações fora do card, numa linha só; no iPhone quebram em duas.
private struct SyncActions: View {
    var themed = Themed()
    @ObservedObject var sync: GitHubSync
    let demo: Bool
    let useDemo: () -> Void
    let openChanges: () -> Void
    let setUp: () -> Void

    var body: some View {
        TLChipFlow(spacing: 6) {
            // vale para os dois repositórios
            if !demo, (sync.repo != nil && !sync.needsToken) || (sync.mine != nil && !sync.mineNeedsToken) {
                Button("Sincronizar agora") { Task { await sync.syncNow() } }.buttonStyle(AeliraButtonStyle(compact: true))
            }
            Button("Abrir Alterações", action: openChanges).buttonStyle(AeliraButtonStyle(compact: true))
            if !demo { Button("Ver o modo Demo", action: useDemo).buttonStyle(AeliraButtonStyle(compact: true)) }
            Button("Configurar em 3 passos", action: setUp).buttonStyle(AeliraButtonStyle(compact: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Os dois repositórios, o código, os avisos e os conflitos.
private struct GitHubSection: View {
    var themed = Themed()
    @ObservedObject var sync: GitHubSync
    let openChanges: () -> Void
    @State private var changing: Drawer?
    @AppStorage(LinkWarning.key) private var warnLinks = true

    private enum Drawer { case agents, mine }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingGroup("Repositórios") {
                VStack(alignment: .leading, spacing: 10) {
                    if let warning = sync.keyWarning {
                        Text(warning).font(.callout).foregroundStyle(TLColor.warn).textSelection(.enabled)
                    }
                    agents
                    Divider()
                    mine
                    if sync.mine != nil || sync.needsCode {
                        Divider()
                        if sync.needsCode {
                            CodeEntryView(open: { await sync.enterCode($0) }, keyOnlyHere: sync.keyOnlyHere)
                        } else {
                            ShowCodeRow(sync: sync)
                        }
                    }
                    problems
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
            SettingGroup("Avisos") {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Avisar antes de expor um nome", isOn: $warnLinks).toggleStyle(.kuroe)
                    Text("Ao ligar uma nota dos agentes a uma nota sua." + (warnLinks ? "" : " Desligado por você."))
                        .font(.caption).foregroundStyle(TLColor.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
        }
    }

    /// Nome do repositório com as ações na mesma linha; no iPhone, embaixo.
    @ViewBuilder private func row<Actions: View>(_ title: String, _ detail: String,
                                                 @ViewBuilder actions: () -> Actions) -> some View {
        let text = VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(TLColor.muted).textSelection(.enabled)
        }
        #if os(iOS)
        VStack(alignment: .leading, spacing: 8) {
            text
            HStack(spacing: 10) { actions() }
        }
        #else
        HStack(spacing: 10) {
            text
            Spacer(minLength: 8)
            actions()
        }
        #endif
    }

    @ViewBuilder private var agents: some View {
        if let repo = sync.repo, !sync.needsToken, changing != .agents {
            row("Agentes", repo + " · " + sync.status.title.lowercased()) {
                Button("Trocar") { changing = .agents }.buttonStyle(AeliraButtonStyle())
                Button("Desconectar") { sync.disconnect() }.buttonStyle(AeliraButtonStyle())
                    .accessibilityLabel("Desconectar agentes")
            }
            Toggle("Revisar antes de enviar (envio só por Alterações)",
                   isOn: Binding(get: { sync.reviewBeforeSending }, set: { sync.reviewBeforeSending = $0 }))
                .toggleStyle(.kuroe)
        } else {
            Text("Agentes").font(.callout.weight(.semibold))
            GitHubConnectView(sync: sync) { changing = nil }
            if changing == .agents { Button("Cancelar") { changing = nil }.buttonStyle(AeliraButtonStyle(.quiet)) }
        }
    }

    @ViewBuilder private var mine: some View {
        if let repo = sync.mine, !sync.mineNeedsToken, changing != .mine {
            row("Seu", repo + " · trancado") {
                Button("Trocar") { changing = .mine }.buttonStyle(AeliraButtonStyle())
                Button("Desconectar") { sync.disconnectMine() }.buttonStyle(AeliraButtonStyle())
                    .accessibilityLabel("Desconectar o seu")
            }
            if sync.mineShared {
                WarnLabel("O token dos agentes também abre este repositório. Eles não leem o que está trancado, mas podem apagar ou trocar arquivos.")
            }
        } else if changing == .mine || sync.mineNeedsToken {
            Text("Seu").font(.callout.weight(.semibold))
            MineConnectView(sync: sync, done: { changing = nil }, later: { changing = nil })
        } else {
            row("Seu", "Suas notas privadas ficam só neste aparelho.") {
                Button("Ligar") { changing = .mine }.buttonStyle(AeliraButtonStyle())
            }
        }
    }

    @ViewBuilder private var problems: some View {
        if case .failed(let message) = sync.status {
            Text(message).font(.callout).foregroundStyle(TLColor.warn)
        }
        if !sync.exposed.isEmpty {
            WarnLabel((sync.exposed.count == 1 ? "1 arquivo privado antigo" : "\(sync.exposed.count) arquivos privados antigos")
                      + " no repositório. Atualize Mac e iPhone antes de remover.")
            Button("Ver em Alterações", action: openChanges).buttonStyle(AeliraButtonStyle())
        }
        if let old = sync.leftBehind {
            let warning = WarnLabel("O repositório \(old) ainda guarda arquivos privados antigos. Atualize Mac e iPhone e apague-os no GitHub.")
            let done = Button("Já apaguei no GitHub") { sync.forgetLeftBehind() }.buttonStyle(AeliraButtonStyle())
            #if os(iOS)
            warning
            done
            #else
            HStack(spacing: 10) {
                warning
                Spacer(minLength: 8)
                done.fixedSize()
            }
            #endif
        }
        if !sync.held.isEmpty {
            Text("Não enviados, porque parecem ter uma chave ou senha. Revise em Alterações:\n" + sync.held.joined(separator: "\n"))
                .font(.callout).foregroundStyle(TLColor.warn).textSelection(.enabled)
        }
        if !sync.conflicts.isEmpty {
            Text("Mudaram aqui e no GitHub. Ficou a versão mais recente; a outra está em Alterações › Substituídas recentemente:\n" + sync.conflicts.joined(separator: "\n"))
                .font(.callout).foregroundStyle(TLColor.warn).textSelection(.enabled)
            Button("Entendi") { sync.clearConflicts() }.buttonStyle(AeliraButtonStyle())
        }
    }
}

/// Aba "Agentes & Webhooks".
public struct AgentSettings: View {
    var themed = Themed()
    public init() {}
    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingGroup("Agentes") {
                SettingRow("Tudo chega como rascunho", detail: "O que um agente produz espera o seu OK.") {
                    Image(systemName: "hand.raised").foregroundStyle(TLColor.muted)
                }
                SettingRow("Minha área é privada", detail: "Os agentes não recebem. Vai só trancada, para o seu repositório.", divider: false) {
                    Image(systemName: "lock").foregroundStyle(TLColor.muted)
                }
            }
            SettingGroup("Webhooks") {
                SettingRow("Enviar ao agente", detail: "O pedido fica salvo neste aparelho. Nenhum endereço externo é chamado.",
                           divider: false) {
                    Chip("Simulado", symbol: "clock", color: TLColor.warn)
                }
            }
        }
    }
}

/// Aba "Atalhos": seções, teclas em formato de tecla e o primeiro em destaque.
public struct ShortcutSettings: View {
    var themed = Themed()
    private let test: () -> Void

    @AppStorage(ShortcutMap.key) private var stored = ""
    @ObservedObject private var recording = ShortcutRecording.shared
    @State private var warning: (action: ShortcutAction, text: String)?

    public init(test: @escaping () -> Void) { self.test = test }

    /// Fixos: não se remapeiam.
    private static var fixed: [(String, [(String, String)])] {
        var out = [
            ("Fixos", [("N", "Capturar (fora de texto)"), ("1 2 3", "Hoje, Semana, Mês (na Agenda)"),
                       ("⌘⇧H", "Marca-texto no trecho")]),
        ]
        #if os(macOS)
        out.append(("Modo Vim (opcional)", [("Esc", "Volta ao Normal"), ("i a o", "Começar a escrever"),
                                            ("h j k l", "Mover"), ("x dd yy p", "Apagar, copiar e colar"),
                                            ("u", "Desfazer"), (":w", "Salvar")]))
        #endif
        return out
    }

    private static let groups: [(String, [ShortcutAction])] = [
        ("Global", [.toggleScheme, .palette, .toggleSidebar, .newTask, .newNote, .themes, .settings, .refresh]),
        ("Ir para", [.home, .agenda, .tasks, .map, .changes, .graph, .daily]),
        ("Notas e abas", [.properties, .closeTab, .nextTab, .previousTab, .moveTabLeft, .moveTabRight]),
    ]

    public var body: some View {
        let map = ShortcutMap(stored: stored)
        VStack(alignment: .leading, spacing: 16) {
            #if os(iOS)
            Text("Valem com teclado físico (iPad ou iPhone).").font(.caption).foregroundStyle(TLColor.muted)
            #else
            Text("Clique numa combinação para trocar. Esc cancela.").font(.caption).foregroundStyle(TLColor.muted)
            #endif
            ForEach(Self.groups, id: \.0) { title, actions in
                let rows = actions.filter { Self.available($0) }
                SettingGroup(title) {
                    ForEach(rows) { action in
                        editable(action, map, divider: action != rows.last)
                    }
                }
            }
            if !map.isStandard {
                Button("Restaurar padrão") {
                    stored = ""
                    warning = nil
                    recording.action = nil
                }
                .buttonStyle(AeliraButtonStyle())
            }
            ForEach(Self.fixed, id: \.0) { title, rows in
                SettingGroup(title) {
                    ForEach(rows.indices, id: \.self) { i in
                        VStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Text(rows[i].1).font(.callout)
                                Spacer(minLength: 8)
                                Keycap(rows[i].0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            if i < rows.count - 1 { Rectangle().fill(TLColor.line).frame(height: 1).padding(.leading, 12) }
                        }
                    }
                }
            }
        }
        .onDisappear { recording.action = nil }
    }

    private static func available(_ action: ShortcutAction) -> Bool {
        #if os(macOS)
        return true
        #else
        return action.onPhone
        #endif
    }

    private func editable(_ action: ShortcutAction, _ map: ShortcutMap, divider: Bool) -> some View {
        let featured = action == .toggleScheme
        let listening = recording.action == action
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(action.title).font(.callout.weight(featured ? .bold : .regular))
                    if let warning, warning.action == action {
                        Text(warning.text).font(.caption).foregroundStyle(TLColor.warn)
                    }
                }
                Spacer(minLength: 8)
                if featured { Button("Testar", action: test).buttonStyle(AeliraButtonStyle(filled: true)) }
                if map.isCustom(action) {
                    Button {
                        var changed = map
                        warning = changed.reset(action).map { (action, $0.message) }
                        stored = changed.stored
                    } label: {
                        Image(systemName: "arrow.uturn.backward").foregroundStyle(TLColor.muted)
                            .frame(width: 28, height: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Restaurar padrão de \(action.title)")
                }
                Button {
                    warning = nil
                    recording.action = listening ? nil : action
                } label: {
                    Keycap(listening ? "Tecle…" : map.combo(action).display)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Atalho de \(action.title): \(map.combo(action).display). Tocar para trocar.")
                if listening {
                    KeyRecorder { combo in
                        recording.action = nil
                        guard let combo else { return }
                        var changed = map
                        warning = changed.set(combo, for: action).map { (action, $0.message) }
                        stored = changed.stored
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(featured ? TLColor.accentSoft : Color.clear)
            if divider { Rectangle().fill(TLColor.line).frame(height: 1).padding(.leading, 12) }
        }
    }
}

public struct Keycap: View {
    var themed = Themed()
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
