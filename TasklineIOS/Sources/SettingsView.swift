import SwiftUI
import TasklineCore

/// Configurações numa folha no desenho do app, com as abas em faixa.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SettingsShell(studio: studio, close: { dismiss() }) { page in
            VStack(alignment: .leading, spacing: 18) {
                switch page {
                case .aparencia:
                    AppearanceSettings(studio: studio, host: model)
                    SettingGroup("Tarefas") {
                        SettingRow("Card vivo", detail: "O card muda conforme o andamento", divider: false) {
                            Toggle("Card vivo", isOn: $model.livingCards).labelsHidden()
                        }
                    }
                case .sync:
                    SyncSettings(studio: studio, host: model)
                    UpdateSection()
                    AdvancedSection(open: model.needsLogin) { connection }
                case .agentes:
                    AgentSettings()
                case .calendarios:
                    calendarList
                case .atalhos:
                    Text("Valem no Mac e com teclado externo. No iPhone, a lupa da barra faz o papel do ⌘K.")
                        .font(.footnote).foregroundStyle(TLColor.muted)
                    ShortcutSettings { model.toggleScheme() }
                }
            }
        }
        .tint(TLColor.accentText)
        // tema novo redesenha as páginas sem fechar a folha
        .preferredColorScheme(model.theme.scheme)
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingGroup("Sync com Supabase") {
                SettingRow(model.isDemo ? "Modo Demo" : "Conectado ao seu Supabase",
                           detail: model.isDemo ? "Dados de exemplo, só neste iPhone."
                               : model.needsLogin ? "Entre de novo para sincronizar." : "") {
                    if model.isDemo || model.needsLogin {
                        Button("Entrar") { model.openLogin() }.buttonStyle(AeliraButtonStyle(filled: true))
                    }
                }
                if !model.isDemo {
                    Button("Sair e voltar ao modo Demo", role: .destructive) { model.useDemo() }
                        .foregroundStyle(TLColor.red)
                        .padding(12)
                }
            }
            Text("Use a chave publicável do projeto. A chave secreta é recusada. A senha não é guardada.")
                .font(.caption).foregroundStyle(TLColor.muted)
        }
    }

    private var calendarList: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingGroup("Permissão") {
                SettingRow("Acesso ao calendário", detail: model.calendarAccess.title, divider: false) {
                    if model.calendarAccess == .notDetermined {
                        Button("Permitir acesso") { model.allowCalendar() }.buttonStyle(AeliraButtonStyle(filled: true))
                    } else if !model.calendarAccess.canRead {
                        Button("Abrir Ajustes") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .buttonStyle(AeliraButtonStyle())
                    }
                }
            }
            SettingGroup("Calendários deste iPhone") {
                ForEach(model.calendars) { item in
                    SettingRow(item.name, detail: item.account + " · " + item.kind.rawValue) {
                        Toggle(item.name, isOn: Binding(get: { !model.hiddenCalendars.contains(item.id) },
                                                        set: { model.setCalendar(item.id, visible: $0) }))
                            .labelsHidden()
                    }
                }
                SettingRow("Atualizar a lista", divider: false) {
                    Button("Recarregar") { model.reloadCalendars() }.buttonStyle(AeliraButtonStyle())
                }
            }
            if let sources = model.calendarSources {
                Text(sources).font(.caption).foregroundStyle(TLColor.muted).textSelection(.enabled)
            }
            Text(CalendarAccess.missingAccountHint).font(.caption).foregroundStyle(TLColor.muted)
            Text("Só leitura. Nada do Calendário do iPhone é enviado à nuvem.").font(.caption).foregroundStyle(TLColor.muted)
        }
        .onAppear { model.reloadCalendars() }
    }
}

/// No iPhone só há aviso: a Apple não permite que o app troque a si mesmo.
private struct UpdateSection: View {
    @State private var release: AppRelease?
    @State private var message: String?
    @State private var busy = false

    private let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"

    var body: some View {
        SettingGroup("Atualizações") {
            SettingRow("Versão atual", detail: current) {
                Button(busy ? "Verificando…" : "Verificar") { check() }
                    .buttonStyle(AeliraButtonStyle())
                    .disabled(busy)
            }
            VStack(alignment: .leading, spacing: 6) {
                if let message { Text(message).font(.footnote) }
                if let release {
                    Text("Versão \(release.version) disponível").font(.footnote.weight(.semibold))
                    if !release.notes.isEmpty {
                        Text(release.notes).font(.footnote).foregroundStyle(TLColor.muted)
                    }
                    Link("Ver novidades no GitHub", destination: release.pageURL)
                }
                Text("No iOS, atualize pelo TestFlight ou Xcode.").font(.caption).foregroundStyle(TLColor.muted)
            }
            .padding(12)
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
