import SwiftUI
import TasklineCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                appearance
                connection
                calendarList
                UpdateSection()
            }
            .onAppear { model.reloadCalendars() }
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
