import SwiftUI
import TasklineCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var url = ""
    @State private var key = ""
    @State private var email = ""
    @State private var password = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                appearance
                connection
                calendarList
            }
            .navigationTitle("Configurações")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pronto") { dismiss() }
                }
            }
        }
    }

    private var appearance: some View {
        Section("Aparência") {
            Picker("Tema", selection: $model.theme) {
                ForEach(ThemeChoice.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Card vivo", isOn: $model.livingCards)
        }
    }

    private var connection: some View {
        Section {
            Text(model.isDemo ? "Modo Demo: dados de exemplo, só neste iPhone." : "Conectado ao seu Supabase.")
                .font(.footnote)
            if model.needsLogin { Text("Entre de novo para sincronizar.").font(.footnote).foregroundStyle(TLColor.red) }
            if model.isDemo || model.needsLogin {
                loginFields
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

    @ViewBuilder private var loginFields: some View {
        TextField("Endereço do projeto (https://)", text: $url)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        SecureField("Chave publicável", text: $key)
        TextField("E-mail", text: $email)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        SecureField("Senha", text: $password)
        if let error { Text(error).font(.footnote).foregroundStyle(TLColor.red) }
        Button(busy ? "Conectando…" : "Conectar") { connect() }
            .disabled(busy || url.isEmpty || key.isEmpty || email.isEmpty || password.isEmpty)
    }

    private func connect() {
        busy = true
        Task {
            error = await model.connect(url: url, key: key, email: email, password: password)
            password = ""
            busy = false
        }
    }

    private var calendarList: some View {
        Section {
            if model.calendarDenied {
                Text("Sem acesso ao Calendário. Libere em Ajustes do iPhone.").font(.footnote)
            }
            ForEach(model.calendars) { item in
                Toggle(isOn: Binding(get: { !model.hiddenCalendars.contains(item.id) },
                                     set: { model.setCalendar(item.id, visible: $0) })) {
                    VStack(alignment: .leading) {
                        Text(item.name)
                        Text(item.account).font(.caption).foregroundStyle(TLColor.muted)
                    }
                }
            }
        } header: {
            Text("Calendários deste iPhone")
        } footer: {
            Text("Só leitura. Nada do Calendário do iPhone é enviado à nuvem.")
        }
    }
}
