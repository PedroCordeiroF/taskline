import SwiftUI
import TasklineCore

/// Painel acoplado à direita. Salva sozinho, só o que mudou.
struct InspectorView: View {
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                basics
                dates
                placeAndMeeting
                agentTrail
                checklist
                links
                actions
            }
            .padding(16)
            .padding(.trailing, TLLayout.scrollGutter)
            .environment(\.timeZone, .app)
        }
        .frame(width: TLLayout.inspectorWidth)
        .background(TLColor.card)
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
        guard loaded, stored != nil else { return }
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

    private var header: some View {
        HStack {
            Text("Detalhes").font(.headline)
            Spacer()
            Button { model.inspected = nil } label: { Image(systemName: "xmark") }.buttonStyle(PillStyle())
        }
    }

    private var basics: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Título", text: $draft.title, axis: .vertical).font(.system(size: 16, weight: .bold))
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
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Prazo", isOn: Binding(get: { draft.dueDate != nil },
                                          set: { draft.dueDate = $0 ? model.today : nil }))
            if let due = draft.dueDate {
                DatePicker("", selection: Binding(get: { due.date(minute: 720) }, set: { draft.dueDate = Day(date: $0) }),
                           displayedComponents: .date)
                    .labelsHidden()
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
            DatePicker("", selection: Binding(get: { date }, set: { value.wrappedValue = $0 }))
                .labelsHidden()
        }
    }

    private func optionalText(_ value: Binding<String?>) -> Binding<String> {
        Binding(get: { value.wrappedValue ?? "" }, set: { value.wrappedValue = $0.isEmpty ? nil : $0 })
    }

    private var placeAndMeeting: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Local", text: optionalText($draft.location))
            TextField("Link da reunião (https://)", text: optionalText($draft.meetingURL))
        }
    }

    private var agentTrail: some View {
        VStack(alignment: .leading, spacing: 8) {
            if draft.agentName != nil {
                Text("Agente: " + (draft.agentName ?? "")).font(.system(size: 12)).foregroundStyle(TLColor.muted)
                Picker("", selection: $draft.agentState) {
                    Text("Minha").tag(AgentState?.some(.mine))
                    Text("Com agente").tag(AgentState?.some(.withAgent))
                    Text("Aguardando OK").tag(AgentState?.some(.awaitingOK))
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    private var checklist: some View {
        let items = model.snapshot.checklist(of: taskID)
        return VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "Checklist", count: items.count)
            ForEach(items) { item in
                HStack {
                    Toggle(item.title, isOn: Binding(get: { item.done }, set: {
                        model.perform([.patch(.checklist, id: model.key(item.id), ["done": .bool($0)])])
                    }))
                    Spacer()
                    Button { model.perform([.delete(.checklist, id: model.key(item.id))]) } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain)
                }
            }
            TextField("Novo item", text: $newItem).onSubmit {
                let title = newItem.trimmingCharacters(in: .whitespaces)
                let position = (items.map(\.position).max() ?? 0) + 1
                if !title.isEmpty, let add = Mutation.add(.checklist, ChecklistItem(taskID: taskID, title: title, position: position)) {
                    model.perform([add])
                }
                newItem = ""
            }
        }
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "Links")
            ForEach(model.snapshot.links(of: taskID)) { link in
                HStack {
                    Button(link.name) { Open.web(link.url) }.buttonStyle(.link)
                    Spacer()
                    Button { model.perform([.delete(.attachments, id: model.key(link.id))]) } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain)
                }
            }
            TextField("Nome do link", text: $linkName)
            TextField("https://", text: $linkURL).onSubmit { addLink() }
            Button("Adicionar link") { addLink() }.buttonStyle(PillStyle())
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

    private var actions: some View {
        HStack {
            if let task = stored {
                if task.archivedAt == nil {
                    Button("Arquivar") { model.archive(task) }.buttonStyle(PillStyle())
                } else {
                    Button("Desarquivar") { model.patch(taskID, ["archived_at": .null]) }.buttonStyle(PillStyle())
                }
                Button("Excluir") { model.delete(task) }.buttonStyle(PillStyle())
            }
        }
    }
}
