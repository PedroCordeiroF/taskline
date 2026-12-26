import SwiftUI
import TasklineCore

/// Detalhe em `.sheet`. Salva sozinho, só o que mudou.
struct DetailView: View {
    @EnvironmentObject private var model: AppModel
    let taskID: UUID

    @State private var draft = TaskItem(title: "")
    @State private var base = TaskItem(title: "")
    @State private var loaded = false
    @State private var newItem = ""
    @State private var linkName = ""
    @State private var linkURL = ""

    private var stored: TaskItem? { model.snapshot.task(taskID) }

    var body: some View {
        NavigationStack {
            Form {
                basics
                dates
                placeAndMeeting
                agentTrail
                checklist
                links
                actions
            }
            .navigationTitle("Detalhes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pronto") { model.inspected = nil }
                }
            }
        }
        .environment(\.timeZone, .app)
        .onAppear { load() }
        .onDisappear { save() }
        .onChange(of: stored) { _, _ in
            if draft == base { load() }
        }
        .task(id: draft) {
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !Task.isCancelled { save() }
        }
    }

    private func load() {
        guard let stored else { return }
        draft = stored
        base = stored
        loaded = true
    }

    private func save() {
        // apagada: não regravar nada por cima
        guard loaded, let current = stored, current.deletedAt == nil else { return }
        var clean = draft
        if clean.title.trimmingCharacters(in: .whitespaces).isEmpty { clean.title = base.title }
        if let link = clean.meetingURL, !link.lowercased().hasPrefix("https://") { clean.meetingURL = base.meetingURL }
        if clean.location?.isEmpty == true { clean.location = nil }
        if let location = clean.location { clean.location = String(location.prefix(300)) }
        let fields = clean.changes(from: base)
        if fields.isEmpty { return }
        base = clean
        model.patch(taskID, fields)
    }

    private var basics: some View {
        Section {
            TextField("Título", text: $draft.title, axis: .vertical).font(.headline)
            TextField("Descrição", text: $draft.description, axis: .vertical).lineLimit(3...10)
            Picker("Projeto", selection: $draft.projectID) {
                Text("Sem projeto").tag(UUID?.none)
                ForEach(model.snapshot.projects) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            Picker("Status", selection: $draft.status) {
                Text("A fazer").tag(TaskStatus.todo)
                Text("Em andamento").tag(TaskStatus.doing)
                Text("Feita").tag(TaskStatus.done)
                Text("Cancelada").tag(TaskStatus.canceled)
            }
            Picker("Prioridade", selection: $draft.priority) {
                ForEach(Priority.allCases, id: \.self) { Text(PriorityName.of($0)).tag($0) }
            }
            Toggle("Fixar em Urgentes", isOn: $draft.pinned)
        }
    }

    private var dates: some View {
        Section("Datas") {
            Toggle("Prazo", isOn: Binding(get: { draft.dueDate != nil },
                                          set: { draft.dueDate = $0 ? model.today : nil }))
            if let due = draft.dueDate {
                DatePicker("Dia do prazo",
                           selection: Binding(get: { due.date(minute: 720) }, set: { draft.dueDate = Day(date: $0) }),
                           displayedComponents: .date)
            }
            optionalDate("Horário na agenda", value: $draft.scheduledAt)
            if draft.scheduledAt != nil {
                Stepper("Duração: " + Format.hours(draft.durationMin ?? 30),
                        value: Binding(get: { draft.durationMin ?? 30 }, set: { draft.durationMin = $0 }),
                        in: 15...480, step: 15)
            }
            optionalDate("Lembrar em", value: $draft.remindAt)
        }
    }

    @ViewBuilder private func optionalDate(_ label: String, value: Binding<Date?>) -> some View {
        Toggle(label, isOn: Binding(get: { value.wrappedValue != nil },
                                    set: { value.wrappedValue = $0 ? Date().addingTimeInterval(3600) : nil }))
        if let date = value.wrappedValue {
            DatePicker("Quando", selection: Binding(get: { date }, set: { value.wrappedValue = $0 }))
        }
    }

    private func optionalText(_ value: Binding<String?>) -> Binding<String> {
        Binding(get: { value.wrappedValue ?? "" }, set: { value.wrappedValue = $0.isEmpty ? nil : $0 })
    }

    private var placeAndMeeting: some View {
        Section("Local e reunião") {
            TextField("Local", text: optionalText($draft.location))
            if let place = draft.location, !place.isEmpty {
                Button("Abrir no Mapas") { Links.maps(place) }
            }
            TextField("Link da reunião (https://)", text: optionalText($draft.meetingURL))
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if let link = draft.meetingURL, link.lowercased().hasPrefix("https://") {
                Button("Entrar") { Links.web(link) }
                Button("Copiar link") { Links.copy(link) }
            }
        }
    }

    @ViewBuilder private var agentTrail: some View {
        if let agent = draft.agentName {
            Section("Agente: " + agent) {
                Picker("Trilha", selection: $draft.agentState) {
                    Text("Minha").tag(AgentState?.some(.mine))
                    Text("Com agente").tag(AgentState?.some(.withAgent))
                    Text("Aguardando OK").tag(AgentState?.some(.awaitingOK))
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private var checklist: some View {
        let items = model.snapshot.checklist(of: taskID)
        return Section("Checklist") {
            ForEach(items) { item in
                Toggle(item.title, isOn: Binding(get: { item.done }, set: {
                    model.perform([.patch(.checklist, id: model.key(item.id), ["done": .bool($0)])])
                }))
                .swipeActions {
                    Button("Apagar", role: .destructive) {
                        model.perform([.delete(.checklist, id: model.key(item.id))])
                    }
                }
            }
            TextField("Novo item", text: $newItem).onSubmit { addItem(after: items) }
        }
    }

    private func addItem(after items: [ChecklistItem]) {
        let title = newItem.trimmingCharacters(in: .whitespaces)
        let position = (items.map(\.position).max() ?? 0) + 1
        if !title.isEmpty, let add = Mutation.add(.checklist, ChecklistItem(taskID: taskID, title: title, position: position)) {
            model.perform([add])
        }
        newItem = ""
    }

    private var links: some View {
        Section("Links") {
            ForEach(model.snapshot.links(of: taskID)) { link in
                Button(link.name) { Links.web(link.url) }
                    .swipeActions {
                        Button("Apagar", role: .destructive) {
                            model.perform([.delete(.attachments, id: model.key(link.id))])
                        }
                    }
            }
            TextField("Nome do link", text: $linkName)
            TextField("https://", text: $linkURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { addLink() }
            Button("Adicionar link") { addLink() }
        }
    }

    private func addLink() {
        let url = linkURL.trimmingCharacters(in: .whitespaces)
        guard url.lowercased().hasPrefix("https://") || url.lowercased().hasPrefix("http://") else {
            model.toast = Toast(text: "O link precisa começar com https://")
            return
        }
        let name = linkName.isEmpty ? (URL(string: url)?.host ?? "Link") : String(linkName.prefix(200))
        if let add = Mutation.add(.attachments, TaskAttachment(taskID: taskID, name: name, url: url)) {
            model.perform([add])
        }
        linkName = ""
        linkURL = ""
    }

    @ViewBuilder private var actions: some View {
        if let task = stored {
            Section {
                if task.archivedAt == nil {
                    Button("Arquivar") {
                        save()
                        model.archive(task)
                        model.inspected = nil
                    }
                } else {
                    Button("Desarquivar") { model.patch(taskID, ["archived_at": .null]) }
                }
                Button("Excluir", role: .destructive) { model.delete(task) }
            }
        }
    }
}
