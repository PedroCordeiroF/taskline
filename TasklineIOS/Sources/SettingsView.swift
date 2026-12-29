import SwiftUI
import TasklineCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    page("Aparência & Temas") {
                        AppearanceSettings(studio: studio, host: model)
                        Toggle("Card vivo", isOn: $model.livingCards)
                    }
                } label: { Label("Aparência & Temas", systemImage: "paintpalette") }
                NavigationLink {
                    Form {
                        Section { SyncSettings(studio: studio, host: model) }
                        connection
                        UpdateSection()
                    }
                    .navigationTitle("Sync / GitHub")
                } label: { Label("Sync / GitHub", systemImage: "arrow.triangle.2.circlepath") }
                NavigationLink {
                    page("Agentes & Webhooks") { AgentSettings() }
                } label: { Label("Agentes & Webhooks", systemImage: "sparkles") }
                NavigationLink {
                    Form { calendarList }
                        .navigationTitle("Calendário")
                        .onAppear { model.reloadCalendars() }
                } label: { Label("Calendário", systemImage: "calendar") }
                NavigationLink {
                    page("Atalhos") {
                        Text("Valem no Mac e com teclado externo. No iPhone, a lupa da barra faz o papel do ⌘K.")
                            .font(.footnote).foregroundStyle(TLColor.muted)
                        ShortcutSettings()
                    }
                } label: { Label("Atalhos", systemImage: "keyboard") }
            }
            .navigationTitle("Configurações")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pronto") { dismiss() }
                }
            }
        }
        // tema novo redesenha as páginas sem fechar a folha
        .preferredColorScheme(model.theme.scheme)
    }

    private func page<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content() }
                .padding(16)
        }
        .background(TLColor.bg.id(studio.stamp))
        .navigationTitle(title)
    }

    private var connection: some View {
        Section {
            Text(model.isDemo ? "Modo Demo: dados de exemplo, só neste iPhone." : "Conectado ao seu Supabase.")
                .font(.footnote)
            if model.needsLogin { Text("Entre de novo para sincronizar.").font(.footnote).foregroundStyle(TLColor.red) }
            if model.isDemo || model.needsLogin {
                Button("Entrar") { model.openLogin() }
            }
            if !model.isDemo {
                Button("Sair e voltar ao modo Demo", role: .destructive) { model.useDemo() }
            }
        } header: {
            Text("Sincronização")
        } footer: {
            Text("Use a chave publicável do projeto. A chave secreta é recusada. A senha não é guardada.")
        }
    }

    private var calendarList: some View {
        Section {
            LabeledContent("Permissão", value: model.calendarAccess.title)
            if model.calendarAccess == .notDetermined {
                Button("Permitir acesso") { model.allowCalendar() }
            } else if !model.calendarAccess.canRead {
                Text("Libere o Acesso Completo ao Calendário nos Ajustes do iPhone.").font(.footnote)
                Button("Abrir Ajustes") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            ForEach(model.calendars) { item in
                Toggle(isOn: Binding(get: { !model.hiddenCalendars.contains(item.id) },
                                     set: { model.setCalendar(item.id, visible: $0) })) {
                    VStack(alignment: .leading) {
                        Text(item.name)
                        HStack(spacing: 6) {
                            Text(item.account).font(.caption)
                            Text(item.kind.rawValue)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().stroke(TLColor.muted.opacity(0.4)))
                        }
                        .foregroundStyle(TLColor.muted)
                    }
                }
            }
            Button("Recarregar calendários") { model.reloadCalendars() }
            if let sources = model.calendarSources {
                Text(sources).font(.caption).foregroundStyle(TLColor.muted).textSelection(.enabled)
            }
            Text(CalendarAccess.missingAccountHint).font(.caption).foregroundStyle(TLColor.muted)
        } header: {
            Text("Calendários deste iPhone")
        } footer: {
            Text("Só leitura. Nada do Calendário do iPhone é enviado à nuvem.")
        }
    }
}

/// No iPhone só há aviso: a Apple não permite que o app troque a si mesmo.
private struct UpdateSection: View {
    @State private var release: AppRelease?
    @State private var message: String?
    @State private var busy = false

    private let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"

    var body: some View {
        Section {
            LabeledContent("Versão atual", value: current)
            Button(busy ? "Verificando…" : "Verificar atualizações") { check() }
                .disabled(busy)
            if let message { Text(message).font(.footnote) }
            if let release {
                Text("Versão \(release.version) disponível").font(.footnote.weight(.semibold))
                if !release.notes.isEmpty {
                    Text(release.notes).font(.footnote).foregroundStyle(TLColor.muted)
                }
                Link("Ver novidades no GitHub", destination: release.pageURL)
            }
        } header: {
            Text("Atualizações")
        } footer: {
            Text("No iOS, atualize pelo TestFlight ou Xcode.")
        }
    }

    private func check() {
        busy = true
        message = nil
        Task {
            do {
                release = try await UpdateChecker().check(current: current)
                if release == nil { message = "Você está na versão mais recente." }
            } catch {
                message = error.localizedDescription
            }
            busy = false
        }
    }
}
