#if canImport(SwiftUI)
import SwiftUI

/// O passo "Onde guardar": cofre existente ou novo, as duas gavetas e o código.
struct SetupPages: View {
    var themed = Themed()
    private enum Page: Equatable {
        case ask, existing, drawers, agents, mine, skipped
    }

    @ObservedObject var sync: GitHubSync
    /// Passa a pasta para os arquivos da pessoa (sai do Demo).
    let useMyFiles: () -> Void
    let done: () -> Void

    @State private var page = Page.ask
    @State private var hasVault = false
    @State private var agentsRepo = ""
    @State private var agentsToken = ""
    @State private var mine = MineConnectView.Draft()
    @State private var draft: MineConnectView.Draft?
    @State private var error: String?
    @State private var busy = false

    private var device: String {
        #if os(iOS)
        return "iPhone"
        #else
        return "Mac"
        #endif
    }

    var body: some View {
        if page == .mine {
            MineConnectView(sync: sync, draft: draft, onboarding: true, done: done, later: { page = .skipped })
        } else if page == .agents, agentsRepoLinked == nil {
            // o "Conectar" fica preso embaixo, como nas outras telas
            GitHubConnectView(sync: sync, onboarding: .init(skip: done, back: { page = .drawers })) {
                draft = nil
                page = .mine
            }
        } else {
            PinnedFooter {
                switch page {
                case .ask: ask
                case .existing: existing
                case .drawers: drawers
                case .agents: agents
                case .skipped: skipped
                case .mine: EmptyView()
                }
            } footer: {
                buttons
            }
            .id(page)
        }
    }

    private func title(_ text: String) -> some View { Text(text).font(.title2.weight(.bold)) }
    private func over(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(TLColor.muted) }
    private func sub(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(TLColor.muted) }

    private func footer(back: Page?, next: String, skip: Bool = true, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            if skip { withoutGitHub }
            Spacer()
            if let back { Button("Voltar") { error = nil; page = back }.buttonStyle(AeliraButtonStyle()) }
            Button(next, action: action)
                .buttonStyle(AeliraButtonStyle(filled: true))
                .keyboardShortcut(.defaultAction)
                .disabled(busy)
        }
    }

    private var withoutGitHub: some View {
        Button("Usar sem GitHub", action: done).buttonStyle(AeliraButtonStyle(.quiet))
    }

    /// Três botões não cabem nesta tela do iPhone.
    private var skipOnDrawers: Bool {
        #if os(iOS)
        return false
        #else
        return true
        #endif
    }

    private var agentsRepoLinked: String? { sync.needsToken ? nil : sync.repo }

    @ViewBuilder private var buttons: some View {
        switch page {
        case .ask:
            footer(back: nil, next: "Continuar") {
                useMyFiles()
                page = hasVault ? .existing : .drawers
            }
        case .existing:
            footer(back: .ask, next: busy ? "Conectando…" : "Conectar") { connectExisting() }
        case .drawers:
            footer(back: .ask, next: "Ligar repositórios", skip: skipOnDrawers) { page = .agents }
        case .agents:
            footer(back: .drawers, next: "Continuar") { draft = nil; page = .mine }
        case .skipped:
            HStack(spacing: 10) {
                Button("Continuar sem ligar", action: done).buttonStyle(AeliraButtonStyle(.quiet))
                Spacer()
                Button("Ligar agora") { draft = nil; page = .mine }
                    .buttonStyle(AeliraButtonStyle(filled: true))
                    .keyboardShortcut(.defaultAction)
            }
        case .mine:
            EmptyView()
        }
    }

    private func connectExisting() {
        busy = true
        error = nil
        Task {
            error = await sync.connect(repo: agentsRepo, token: agentsToken, remember: mine.remember)
            busy = false
            guard error == nil else { return }
            if mine.repo.isEmpty {
                page = .skipped
            } else {
                draft = mine
                page = .mine
            }
        }
    }

    @ViewBuilder private var ask: some View {
        title("Conectar a um cofre que você já tem?")
        sub("Vale para quem já usa o Kuroe em outro aparelho ou já tem os repositórios no GitHub.")
        choice("Sim, já tenho", "Ligo meus repositórios e as notas descem para este \(device).", on: hasVault) { hasVault = true }
        choice("Não, estou começando", "Crio meu cofre agora.", on: !hasVault) { hasVault = false }
    }

    @ViewBuilder private var existing: some View {
        over("Cofre existente")
        title("Ligue os seus repositórios")
        sub("Os mesmos que você usa no outro aparelho, cada um com o seu token.")
        LabeledField(title: "Repositório dos agentes") { TextField("dono/kuroe-agentes", text: $agentsRepo) }
        LabeledField(title: "Token dos agentes") { SecureField("github_pat_…", text: $agentsToken).textContentType(.password) }
        LabeledField(title: "Seu repositório (pode ficar para depois)") { TextField("dono/kuroe-meu", text: $mine.repo) }
        LabeledField(title: "Token só deste repositório") {
            SecureField("github_pat_…", text: $mine.token).textContentType(.password)
        }
        Toggle("Lembrar neste aparelho (Chaveiro)", isOn: $mine.remember).toggleStyle(.kuroe)
        if let error { WarnLabel(error) }
    }

    @ViewBuilder private var drawers: some View {
        title("Um cofre, duas gavetas")
        sub("No Kuroe você vê tudo junto. No GitHub, cada gaveta é um repositório privado seu.")
        SettingGroup("Gavetas") {
            SettingRow("Agentes: projetos, tarefas e hábitos", detail: "Os agentes leem.") {
                Image(systemName: "person.2").foregroundStyle(TLColor.muted)
            }
            SettingRow("Seu: Minha área e notas privadas", detail: "Trancada, só você.", divider: false) {
                Image(systemName: "lock").foregroundStyle(TLColor.muted)
            }
        }
        sub("Dá para ligar notas entre as duas. Se uma nota dos agentes apontar para uma sua, eles veem o nome dela.")
    }

    @ViewBuilder private var agents: some View {
        // sem repositório ligado, quem desenha esta página é o GitHubConnectView
        over("Gaveta 1 de 2 · Agentes")
        title("Onde os agentes trabalham")
        sub("Eles leem tudo o que estiver neste repositório.")
        if let repo = agentsRepoLinked {
            Label("Ligado a \(repo)", systemImage: "checkmark.circle").font(.callout)
        }
    }

    @ViewBuilder private var skipped: some View {
        title("Suas notas ficam só neste \(device)")
        sub("Dá para seguir assim e ligar depois, em Configurações.")
        SettingGroup("Sem a sua gaveta") {
            SettingRow("Não aparecem no outro aparelho", detail: "O que você escrever aqui fica aqui.") { EmptyView() }
            SettingRow("Não há cópia no GitHub", detail: "Se você perder este \(device), elas vão junto.") { EmptyView() }
            SettingRow("O resto sincroniza", detail: "Projetos, tarefas e hábitos seguem normais.", divider: false) { EmptyView() }
        }
    }

    private func choice(_ title: String, _ detail: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(TLColor.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? TLColor.accentText : TLColor.faint)
            }
            .padding(14)
            .background(on ? TLColor.accentSoft : TLColor.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(on ? TLColor.accent : TLColor.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
#endif
