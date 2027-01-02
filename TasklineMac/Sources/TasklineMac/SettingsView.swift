import SwiftUI
import TasklineCalendar
import TasklineCore

/// Configurações em janela própria do app, sobre a tela principal.
struct SettingsView: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @AppStorage("tasks.autoCheckbox") private var autoTasks = false

    var body: some View {
        SettingsShell(studio: studio, close: { studio.settingsOpen = false }) { page in
            VStack(alignment: .leading, spacing: 24) {
                switch page {
                case .aparencia:
                    AppearanceSettings(studio: studio, host: model)
                    SettingGroup("Tarefas") {
                        SettingRow("Detalhes da tarefa") {
                            PillSegments("Detalhes da tarefa", selection: $model.detailPresentation,
                                         options: Array(DetailPresentation.allCases)) { $0.title }
                        }
                        SettingRow("Toda checkbox vira tarefa", detail: "Vale para linhas novas. As antigas não mudam.") {
                            Toggle("Toda checkbox vira tarefa", isOn: $autoTasks).toggleStyle(.kuroeHidden)
                        }
                        SettingRow("Card vivo", detail: "O card muda conforme o andamento", divider: false) {
                            Toggle("Card vivo", isOn: $model.livingCards).toggleStyle(.kuroeHidden)
                        }
                    }
                case .sync:
                    SyncSettings(studio: studio, host: model)
                    SettingGroup("Atualizações") {
                        UpdateSettings().padding(12)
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

struct CalendarSettings: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingGroup("Permissão") {
                SettingRow("Acesso ao calendário", detail: model.calendarError ?? model.calendarAccess.title, divider: false) {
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
            Text("Os eventos ficam só neste Mac e não vão para o repositório.")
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
        return KDropdown(info.name, selection: Binding(get: { mode }, set: { model.setCalendar(info, mode: $0) }),
                         options: [KOption<CalendarMode?>(nil, title(nil)), KOption<CalendarMode?>(.busy, title(.busy)),
                                   KOption<CalendarMode?>(.title, title(.title))])
    }

    private func title(_ mode: CalendarMode?) -> String {
        switch mode {
        case .busy: return "Só \"Ocupado\""
        case .title: return "Mostrar título"
        default: return "Não usar"
        }
    }
}
