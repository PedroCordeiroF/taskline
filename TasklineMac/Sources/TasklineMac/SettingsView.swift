import SwiftUI
import TasklineCalendar
import TasklineCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @AppStorage("settingsTab") private var tab = "aparencia"

    var body: some View {
        TabView(selection: $tab) {
            page {
                AppearanceSettings(studio: studio, host: model)
                Picker("Detalhes da tarefa", selection: $model.detailPresentation) {
                    ForEach(DetailPresentation.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Card vivo", isOn: $model.livingCards)
            }
            .tabItem { Label("Aparência & Temas", systemImage: "paintpalette") }
            .tag("aparencia")
            page {
                SyncSettings(studio: studio, host: model)
                Divider()
                ConnectionForm()
                Form { UpdateSettings() }.formStyle(.grouped).frame(minHeight: 220)
            }
            .tabItem { Label("Sync / GitHub", systemImage: "arrow.triangle.2.circlepath") }
            .tag("sync")
            page { AgentSettings() }
                .tabItem { Label("Agentes & Webhooks", systemImage: "sparkles") }
                .tag("agentes")
            CalendarSettings()
                .tabItem { Label("Calendário", systemImage: "calendar") }
                .tag("calendarios")
            page {
                Picker("Atalho global da captura", selection: $model.hotKey) {
                    ForEach(HotKeyChoice.allCases) { Text($0.rawValue).tag($0) }
                }
                ShortcutSettings()
            }
            .tabItem { Label("Atalhos", systemImage: "keyboard") }
            .tag("atalhos")
        }
        .id(studio.stamp)
        .frame(width: 640, height: 540)
    }

    private func page<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content() }
                .padding(20)
                .padding(.trailing, TLLayout.scrollGutter)
        }
        .background(TLColor.bg)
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
        Form {
            Text("Só horário e título (ou \"Ocupado\") sobem para a nuvem. Local, link e notas nunca saem do Mac.")
                .font(.system(size: 12))
            LabeledContent("Permissão", value: model.calendarAccess.title)
            if model.calendarAccess == .notDetermined {
                Button("Permitir acesso") { model.allowCalendar() }
            } else if !model.calendarAccess.canRead {
                Text("Libere o Acesso Completo em Ajustes do Sistema > Privacidade e Segurança > Calendários.")
                    .font(.system(size: 12))
                Button("Abrir Ajustes") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            ForEach(model.calendars) { info in
                Picker(selection: binding(info)) {
                    Text("Não usar").tag(CalendarMode?.none)
                    Text("Só \"Ocupado\"").tag(CalendarMode?.some(.busy))
                    Text("Mostrar título").tag(CalendarMode?.some(.title))
                } label: {
                    Text(info.name + " · " + info.account)
                    Text(info.kind.rawValue)
                }
            }
            Button("Recarregar calendários") { model.reloadCalendars() }
            if let sources = model.calendarSources {
                Text(sources).font(.system(size: 11)).foregroundStyle(TLColor.muted).textSelection(.enabled)
            }
            Text(CalendarAccess.missingAccountHint).font(.system(size: 11)).foregroundStyle(TLColor.muted)
        }
        .formStyle(.grouped)
        .onAppear { model.reloadCalendars() }
    }

    private func binding(_ info: CalendarInfo) -> Binding<CalendarMode?> {
        Binding(get: { model.snapshot.calendarPrefs.first { $0.calendarKey == info.id }?.mode },
                set: { model.setCalendar(info, mode: $0) })
    }
}
