import SwiftUI
import TasklineCalendar
import TasklineCore

struct SettingsView: View {
    @AppStorage("settingsTab") private var tab = "conexao"

    var body: some View {
        TabView(selection: $tab) {
            ConnectionForm()
                .padding(20)
                .tabItem { Label("Conexão", systemImage: "network") }
                .tag("conexao")
            CalendarSettings()
                .tabItem { Label("Calendários", systemImage: "calendar") }
                .tag("calendarios")
            GeneralSettings()
                .tabItem { Label("Geral", systemImage: "gearshape") }
                .tag("geral")
        }
        .frame(width: 460, height: 420)
    }
}

/// Caixa única de conexão. Endereço e chave ficam só neste Mac (config.json, 0600).
struct ConnectionForm: View {
    @EnvironmentObject private var model: AppModel
    @State private var url = ""
    @State private var key = ""
    @State private var email = ""
    @State private var password = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Conectar ao seu Supabase").font(.headline)
            TextField("Endereço do projeto (https://…)", text: $url)
            TextField("Chave publicável (nunca a secreta)", text: $key)
            TextField("E-mail", text: $email)
            SecureField("Senha", text: $password)
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(TLColor.red) }
            HStack {
                if !model.isDemo { Button("Sair e usar o modo Demo") { model.useDemo() } }
                Spacer()
                if model.needsLogin { Button("Depois") { model.needsLogin = false } }
                Button(busy ? "Conectando…" : "Conectar") { connect() }
                    .disabled(busy || url.isEmpty || key.isEmpty || email.isEmpty || password.isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
            Spacer(minLength: 0)
        }
        .textFieldStyle(.roundedBorder)
    }

    private func connect() {
        busy = true
        Task {
            error = await model.connect(url: url, key: key, email: email, password: password)
            if error == nil { password = "" }
            busy = false
        }
    }
}

struct CalendarSettings: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Text("Só horário e título (ou \"Ocupado\") sobem para a nuvem. Local, link e notas nunca saem do Mac.")
                .font(.system(size: 12))
            if model.calendarDenied {
                Text("Sem acesso. Libere em Ajustes do Sistema > Privacidade e Segurança > Calendários.")
            }
            ForEach(model.calendars) { info in
                Picker(info.name + " · " + info.account, selection: binding(info)) {
                    Text("Não usar").tag(CalendarMode?.none)
                    Text("Só \"Ocupado\"").tag(CalendarMode?.some(.busy))
                    Text("Mostrar título").tag(CalendarMode?.some(.title))
                }
            }
        }
        .formStyle(.grouped)
    }

    private func binding(_ info: CalendarInfo) -> Binding<CalendarMode?> {
        Binding(get: { model.snapshot.calendarPrefs.first { $0.calendarKey == info.id }?.mode },
                set: { model.setCalendar(info, mode: $0) })
    }
}

struct GeneralSettings: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Picker("Atalho global da captura", selection: $model.hotKey) {
                ForEach(HotKeyChoice.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Tema", selection: $model.theme) {
                ForEach(ThemeChoice.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Card vivo", isOn: $model.livingCards)
            UpdateSettings()
        }
        .formStyle(.grouped)
    }
}
