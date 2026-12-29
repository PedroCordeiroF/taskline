import SwiftUI
import TasklineCalendar
import TasklineCore

/// Configurações em janela própria do app, sobre a tela principal.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel

    var body: some View {
        SettingsShell(studio: studio, close: { studio.settingsOpen = false }) { page in
            VStack(alignment: .leading, spacing: 18) {
                switch page {
                case .aparencia:
                    AppearanceSettings(studio: studio, host: model)
                    SettingGroup("Tarefas") {
                        SettingRow("Detalhes da tarefa") {
                            PillSegments("Detalhes da tarefa", selection: $model.detailPresentation,
                                         options: Array(DetailPresentation.allCases)) { $0.title }
                        }
                        SettingRow("Card vivo", detail: "O card muda conforme o andamento", divider: false) {
                            Toggle("Card vivo", isOn: $model.livingCards).labelsHidden().toggleStyle(.switch)
                        }
                    }
                case .sync:
                    SyncSettings(studio: studio, host: model)
                    SettingGroup("Versão") {
                        Form { UpdateSettings() }
                            .formStyle(.grouped)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 200)
                    }
                    AdvancedSection(open: model.needsLogin) {
                        SettingGroup("Sync com Supabase") { ConnectionForm().padding(14) }
                    }
                case .agentes:
                    AgentSettings()
                case .calendarios:
                    CalendarSettings()
                case .atalhos:
                    SettingGroup("Atalho global da captura") {
                        PillSegments("Atalho global da captura", selection: $model.hotKey,
                                     options: Array(HotKeyChoice.allCases), expands: true) { $0.rawValue }
                            .padding(12)
                    }
                    ShortcutSettings { model.toggleScheme() }
                }
            }
        }
    }
}

/// Conexão: o mesmo formulário da tela de login. Endereço e chave ficam só neste Mac (config.json, 0600).
struct ConnectionForm: View {
    @EnvironmentObject private var model: AppModel
    @State private var changing = false

    var body: some View {
            VStack(spacing: 12) {
                if model.isDemo || model.needsLogin || changing {
                    Text(model.needsLogin ? "Entre de novo para sincronizar." : "Entrar no seu Supabase")
                        .font(.headline)
                    LoginForm(draft: model.loginDraft) { url, key, email, password in
                        let error = await model.connect(url: url, key: key, email: email, password: password)
                        if error == nil { changing = false }
                        return error
                    }
                } else {
                    Text("Conectado ao seu Supabase.").font(.headline)
                    if model.emptyAccount {
                        Text(AccountNotice.empty).font(.footnote).foregroundStyle(TLColor.muted)
                    }
                    Button("Trocar conta ou servidor") { changing = true }
                }
                if !model.isDemo {
                    Button("Sair e usar o modo Demo") { model.useDemo() }
                }
            }
            .frame(maxWidth: .infinity)
    }
}

struct CalendarSettings: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingGroup("Permissão") {
                SettingRow("Acesso ao calendário", detail: model.calendarAccess.title, divider: false) {
                    if model.calendarAccess == .notDetermined {
                        Button("Permitir acesso") { model.allowCalendar() }.buttonStyle(AeliraButtonStyle(filled: true))
                    } else if !model.calendarAccess.canRead {
                        Button("Abrir Ajustes") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(AeliraButtonStyle())
                    }
                }
            }
            SettingGroup("Calendários deste Mac") {
                if model.calendars.isEmpty {
                    SettingRow("Nenhum calendário", detail: "Libere o Acesso Completo para listar.") { EmptyView() }
                }
                ForEach(model.calendars) { info in
                    SettingRow(info.name, detail: info.account + " · " + info.kind.rawValue) { picker(info) }
                }
                SettingRow("Atualizar a lista", divider: false) {
                    Button("Recarregar") { model.reloadCalendars() }.buttonStyle(AeliraButtonStyle())
                }
            }
            Text("Só horário e título (ou \"Ocupado\") sobem para a nuvem. Local, link e notas nunca saem do Mac.")
                .font(.caption).foregroundStyle(TLColor.muted)
            if let sources = model.calendarSources {
                Text(sources).font(.caption).foregroundStyle(TLColor.muted).textSelection(.enabled)
            }
            Text(CalendarAccess.missingAccountHint).font(.caption).foregroundStyle(TLColor.muted)
        }
        .onAppear { model.reloadCalendars() }
    }

    private func picker(_ info: CalendarInfo) -> some View {
        let mode = model.snapshot.calendarPrefs.first { $0.calendarKey == info.id }?.mode
        return Menu(title(mode)) {
            ForEach([nil, CalendarMode.busy, CalendarMode.title], id: \.self) { option in
                Button(title(option)) { model.setCalendar(info, mode: option) }
            }
        }
        .menuStyle(.button)
        .buttonStyle(AeliraButtonStyle())
        .fixedSize()
    }

    private func title(_ mode: CalendarMode?) -> String {
        switch mode {
        case .busy: return "Só \"Ocupado\""
        case .title: return "Mostrar título"
        default: return "Não usar"
        }
    }
}
