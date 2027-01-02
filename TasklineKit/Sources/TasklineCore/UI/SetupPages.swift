#if canImport(SwiftUI)
import SwiftUI

/// O passo "Onde guardar": cofre existente ou novo, as duas gavetas e o código.
struct SetupPages: View {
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
        VStack(alignment: .leading, spacing: 12) {
            switch page {
            case .ask: ask
            case .existing: existing
            case .drawers: drawers
            case .agents: agents
            case .mine:
                over("Gaveta 2 de 2 · Seu")
                title("Agora, a sua gaveta")
                MineConnectView(sync: sync, draft: draft, done: done,
                                later: { page = .skipped })
            case .skipped: skipped
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func title(_ text: String) -> some View { Text(text).font(.title2.weight(.bold)) }
    private func over(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(TLColor.muted) }
    private func sub(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(TLColor.muted) }

    private func footer(back: Page?, next: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Button("Usar sem GitHub", action: done).buttonStyle(.plain).foregroundStyle(TLColor.muted)
            Spacer()
            if let back { Button("Voltar") { error = nil; page = back }.buttonStyle(AeliraButtonStyle()) }
            Button(next, action: action)
                .buttonStyle(AeliraButtonStyle(filled: true))
                .keyboardShortcut(.defaultAction)
                .disabled(busy)
        }
    }

    @ViewBuilder private var ask: some View {
        title("Conectar a um cofre que você já tem?")
        sub("Vale para quem já usa o Kuroe em outro aparelho ou já tem os repositórios no GitHub.")
        choice("Sim, já tenho", "Ligo meus repositórios e as notas descem para este \(device).", on: hasVault) { hasVault = true }
        choice("Não, estou começando", "Crio meu cofre agora.", on: !hasVault) { hasVault = false }
        footer(back: nil, next: "Continuar") {
            useMyFiles()
            page = hasVault ? .existing : .drawers
        }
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
        footer(back: .ask, next: busy ? "Conectando…" : "Conectar") {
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
        footer(back: .ask, next: "Ligar repositórios") { page = .agents }
    }

    @ViewBuilder private var agents: some View {
        over("Gaveta 1 de 2 · Agentes")
        title("Onde os agentes trabalham")
        sub("Eles leem tudo o que estiver neste repositório.")
        if let repo = sync.repo, !sync.needsToken {
            Label("Ligado a \(repo)", systemImage: "checkmark.circle").font(.callout)
            footer(back: .drawers, next: "Continuar") { draft = nil; page = .mine }
        } else {
            GitHubConnectView(sync: sync) { draft = nil; page = .mine }
            HStack {
                Button("Usar sem GitHub", action: done).buttonStyle(.plain).foregroundStyle(TLColor.muted)
                Spacer()
                Button("Voltar") { page = .drawers }.buttonStyle(AeliraButtonStyle())
            }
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
        HStack(spacing: 10) {
            Spacer()
            Button("Ligar agora") { draft = nil; page = .mine }.buttonStyle(AeliraButtonStyle())
            Button("Continuar sem ligar", action: done).buttonStyle(AeliraButtonStyle(filled: true))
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
