#if canImport(SwiftUI)
import SwiftUI

/// O que a tela de Detalhes pede ao app. Igual no Mac e no iPhone.
@MainActor
public struct TaskDetailActions {
    public var patch: @MainActor (JSONObject) -> Void
    public var close: @MainActor () -> Void
    public var setItemDone: @MainActor (ChecklistItem, Bool) -> Void
    public var deleteItem: @MainActor (ChecklistItem) -> Void
    public var addItem: @MainActor (ChecklistItem) -> Void
    public var addLink: @MainActor (TaskAttachment) -> Void
    public var deleteLink: @MainActor (TaskAttachment) -> Void
    public var open: @MainActor (String) -> Void
    public var maps: @MainActor (String) -> Void
    public var copy: @MainActor (String) -> Void
    public var archive: @MainActor (TaskItem) -> Void
    public var delete: @MainActor (TaskItem) -> Void

    public init(patch: @escaping @MainActor (JSONObject) -> Void,
                close: @escaping @MainActor () -> Void,
                setItemDone: @escaping @MainActor (ChecklistItem, Bool) -> Void,
                deleteItem: @escaping @MainActor (ChecklistItem) -> Void,
                addItem: @escaping @MainActor (ChecklistItem) -> Void,
                addLink: @escaping @MainActor (TaskAttachment) -> Void,
                deleteLink: @escaping @MainActor (TaskAttachment) -> Void,
                open: @escaping @MainActor (String) -> Void,
                maps: @escaping @MainActor (String) -> Void,
                copy: @escaping @MainActor (String) -> Void,
                archive: @escaping @MainActor (TaskItem) -> Void,
                delete: @escaping @MainActor (TaskItem) -> Void) {
        self.patch = patch
        self.close = close
        self.setItemDone = setItemDone
        self.deleteItem = deleteItem
        self.addItem = addItem
        self.addLink = addLink
        self.deleteLink = deleteLink
        self.open = open
        self.maps = maps
        self.copy = copy
        self.archive = archive
        self.delete = delete
    }
}

/// Detalhes em cartões e pílulas. Salva sozinho, só o que mudou.
@MainActor
public struct TaskDetailView<Accessory: View>: View {
    private let stored: TaskItem?
    private let projects: [Project]
    private let checklist: [ChecklistItem]
    private let links: [TaskAttachment]
    private let today: Day
    private let trailingSpace: CGFloat
    private let actions: TaskDetailActions
    private let accessory: Accessory

    @State private var draft = TaskItem(title: "")
    @State private var base = TaskItem(title: "")
    @State private var loaded = false
    @State private var newItem = ""
    @State private var linkName = ""
    @State private var linkURL = ""
    @State private var linkError = false

    public init(stored: TaskItem?, projects: [Project], checklist: [ChecklistItem], links: [TaskAttachment],
                today: Day, trailingSpace: CGFloat = 0, actions: TaskDetailActions,
                @ViewBuilder accessory: () -> Accessory) {
        self.stored = stored
        self.projects = projects
        self.checklist = checklist
        self.links = links
        self.today = today
        self.trailingSpace = trailingSpace
        self.actions = actions
        self.accessory = accessory()
    }

    private var project: Project? { projects.first { $0.id == draft.projectID } }
    private var tint: Color { TLColor.project(project?.color) }

    public var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    basics
                    dates
                    placeAndMeeting
                    agentTrail
                    checklistCard
                    linksCard
                    footer
                }
                .padding(16)
                .padding(.trailing, trailingSpace)
            }
        }
        .foregroundStyle(TLColor.text)
        .tint(TLColor.text)
        .background(TLColor.card)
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
        guard loaded, let stored, stored.deletedAt == nil else { return }
        let result = draft.editorChanges(from: base)
        if result.fields.isEmpty { return }
        base = result.clean
        actions.patch(result.fields)
    }

    // MARK: topo

    private var header: some View {
        HStack(spacing: 8) {
            Circle().fill(TLColor.ink).frame(width: 8, height: 8)
            Text(project?.name ?? "Sem projeto").font(.footnote.weight(.bold)).lineLimit(1)
            Spacer()
            accessory
            Button { actions.close() } label: { iconLabel("xmark") }
                .buttonStyle(.plain)
                .help("Salvar e fechar")
                .accessibilityLabel("Salvar e fechar")
        }
        .foregroundStyle(TLColor.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(tint)
    }

    private func iconLabel(_ name: String) -> some View {
        Image(systemName: name)
            .font(.footnote.weight(.bold))
            .frame(width: 30, height: 30)
            .background(Color.white.opacity(0.55), in: Circle())
            .contentShape(Circle())
    }

    // MARK: título, projeto, estado

    private var basics: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Título", text: $draft.title, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.title3.weight(.semibold))
                .onChange(of: draft.title) { old, new in
                    let line = CaptureText.singleLine(old: old, new: new)
                    if line.text != new { draft.title = line.text }
                }
            TextField("Descrição", text: $draft.description, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(3...10)
                .padding(12)
                .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            TLChipFlow {
                projectMenu
                chip("Fixar em Urgentes", icon: draft.pinned ? "pin.fill" : "pin", selected: draft.pinned) {
                    draft.pinned.toggle()
                }
            }
            label("Status")
            TLChipFlow {
                statusChip("A fazer", .todo)
                statusChip("Em andamento", .doing)
                statusChip("Feita", .done)
                statusChip("Cancelada", .canceled)
            }
            label("Prioridade")
            TLChipFlow {
                priorityChip("Baixa", .low)
                priorityChip("Média", .medium)
                priorityChip("Alta", .high)
            }
        }
    }

    private var projectMenu: some View {
        Menu {
            Button("Sem projeto") { draft.projectID = nil }
            ForEach(projects) { item in
                Button(item.name) { draft.projectID = item.id }
            }
        } label: {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 10, height: 10)
                Text(project?.name ?? "Sem projeto").lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .modifier(ChipLook(selected: false))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Projeto")
    }

    private func statusChip(_ title: String, _ value: TaskStatus) -> some View {
        chip(title, selected: draft.status == value) { draft.status = value }
    }

    private func priorityChip(_ title: String, _ value: Priority) -> some View {
        chip(title, selected: draft.priority == value) { draft.priority = value }
    }

    private func chip(_ title: String, icon: String? = nil, selected: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .modifier(ChipLook(selected: selected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.caption.weight(.bold)).foregroundStyle(TLColor.muted)
    }

    private func softCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textFieldStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(TLColor.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func urlField(_ title: String, text: Binding<String>) -> some View {
        field(title, text: text)
            .autocorrectionDisabled()
            #if os(iOS)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            #endif
    }

    // MARK: datas

    private var dates: some View {
        softCard {
            dateRow("Prazo", isSet: draft.dueDate != nil,
                    set: { draft.dueDate = today }, clear: { draft.dueDate = nil }) {
                DatePicker("Prazo", selection: Binding(get: { (draft.dueDate ?? today).date(minute: 720) },
                                                       set: { draft.dueDate = Day(date: $0) }),
                           displayedComponents: .date)
            }
            dateRow("Horário na agenda", isSet: draft.scheduledAt != nil,
                    set: { draft.scheduledAt = Date().addingTimeInterval(3600) }, clear: { draft.scheduledAt = nil }) {
                DatePicker("Horário na agenda", selection: Binding(get: { draft.scheduledAt ?? Date() },
                                                                   set: { draft.scheduledAt = $0 }))
            }
            if draft.scheduledAt != nil { duration }
            dateRow("Lembrar em", isSet: draft.remindAt != nil,
                    set: { draft.remindAt = Date().addingTimeInterval(3600) }, clear: { draft.remindAt = nil }) {
                DatePicker("Lembrar em", selection: Binding(get: { draft.remindAt ?? Date() },
                                                            set: { draft.remindAt = $0 }))
            }
        }
    }

    private func dateRow<Picker: View>(_ title: String, isSet: Bool, set: @escaping () -> Void,
                                       clear: @escaping () -> Void, @ViewBuilder picker: () -> Picker) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            label(title)
            if isSet {
                HStack {
                    picker().labelsHidden()
                    Spacer()
                    Button(action: clear) { Image(systemName: "xmark.circle.fill").foregroundStyle(TLColor.muted) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remover " + title)
                }
            } else {
                chip("Definir", icon: "plus", action: set)
            }
        }
    }

    private var duration: some View {
        let minutes = draft.durationMin ?? AgendaItem.defaultTaskMinutes
        return VStack(alignment: .leading, spacing: 6) {
            label("Duração: " + Self.length(minutes))
            TLChipFlow {
                ForEach([15, 30, 45, 60, 90, 120], id: \.self) { value in
                    chip(Self.length(value), selected: minutes == value) { draft.durationMin = value }
                }
                chip("−15") { draft.durationMin = max(minutes - 15, 15) }
                chip("+15") { draft.durationMin = min(minutes + 15, 480) }
            }
        }
    }

    private static func length(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h\(minutes % 60)"
    }

    // MARK: local e reunião

    private func optionalText(_ value: Binding<String?>) -> Binding<String> {
        Binding(get: { value.wrappedValue ?? "" }, set: { value.wrappedValue = $0.isEmpty ? nil : $0 })
    }

    private var placeAndMeeting: some View {
        softCard {
            label("Local e reunião")
            field("Local", text: optionalText($draft.location))
            if let place = PhysicalPlace.clean(draft.location) {
                chip("Abrir no Mapas", icon: "mappin") { actions.maps(place) }
            }
            urlField("Link da reunião (https://)", text: optionalText($draft.meetingURL))
            if let link = draft.meetingURL, link.lowercased().hasPrefix("https://") {
                TLChipFlow {
                    chip("Entrar", icon: "video") { actions.open(link) }
                    chip("Copiar", icon: "doc.on.doc") { actions.copy(link) }
                }
            }
        }
    }

    @ViewBuilder private var agentTrail: some View {
        if let agent = draft.agentName {
            softCard {
                label("Agente: " + agent)
                TLChipFlow {
                    agentChip("Minha", .mine)
                    agentChip("Com agente", .withAgent)
                    agentChip("Aguardando OK", .awaitingOK)
                }
            }
        }
    }

    private func agentChip(_ title: String, _ value: AgentState) -> some View {
        chip(title, selected: draft.agentState == value) { draft.agentState = value }
    }

    // MARK: checklist e links

    private func trash(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "trash").font(.footnote).foregroundStyle(TLColor.muted) }
            .buttonStyle(.plain)
            .accessibilityLabel("Apagar " + name)
    }

    private var checklistCard: some View {
        softCard {
            label("Checklist · \(checklist.count)")
            ForEach(checklist) { item in
                HStack(spacing: 8) {
                    Button { actions.setItemDone(item, !item.done) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                            Text(item.title)
                                .strikethrough(item.done)
                                .foregroundStyle(item.done ? TLColor.muted : TLColor.text)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(item.done ? "feito" : "a fazer")
                    trash(item.title) { actions.deleteItem(item) }
                }
            }
            field("+ Novo item", text: $newItem).onSubmit { addItem() }
        }
    }

    private func addItem() {
        let title = newItem.trimmingCharacters(in: .whitespaces)
        newItem = ""
        guard let id = stored?.id, !title.isEmpty else { return }
        let position = (checklist.map(\.position).max() ?? 0) + 1
        actions.addItem(ChecklistItem(taskID: id, title: title, position: position))
    }

    private var linksCard: some View {
        softCard {
            label("Links")
            ForEach(links) { link in
                HStack(spacing: 8) {
                    chip(link.name, icon: "link") { actions.open(link.url) }
                    Spacer(minLength: 0)
                    trash(link.name) { actions.deleteLink(link) }
                }
            }
            field("Nome do link (opcional)", text: $linkName)
            HStack(spacing: 8) {
                urlField("https://", text: $linkURL).onSubmit { addLink() }
                chip("Adicionar", icon: "plus") { addLink() }
            }
            if linkError {
                Text("O link precisa começar com https://").font(.caption).foregroundStyle(TLColor.red)
            }
        }
    }

    private func addLink() {
        let url = linkURL.trimmingCharacters(in: .whitespaces)
        linkError = !(url.lowercased().hasPrefix("https://") || url.lowercased().hasPrefix("http://"))
        guard !linkError, let id = stored?.id else { return }
        let name = linkName.isEmpty ? (URL(string: url)?.host ?? "Link") : String(linkName.prefix(200))
        actions.addLink(TaskAttachment(taskID: id, name: name, url: url))
        linkName = ""
        linkURL = ""
    }

    // MARK: rodapé

    @ViewBuilder private var footer: some View {
        if let task = stored {
            HStack {
                if task.archivedAt == nil {
                    chip("Arquivar", icon: "archivebox") {
                        save()
                        actions.archive(task)
                    }
                } else {
                    chip("Desarquivar", icon: "tray.and.arrow.up") { actions.patch(["archived_at": .null]) }
                }
                Spacer()
                Button { actions.delete(task) } label: {
                    Label("Excluir", systemImage: "trash")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .foregroundStyle(Color.white)
                        .background(TLColor.red, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct ChipLook: ViewModifier {
    let selected: Bool

    func body(content: Content) -> some View {
        content
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? TLColor.bg : TLColor.text)
            .background(selected ? TLColor.text : TLColor.card, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Color.clear : TLColor.edge))
            .contentShape(Capsule())
    }
}

/// Pílulas que quebram linha.
private struct TLChipFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, frame) in frames(width: bounds.width, subviews: subviews).enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                                  proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        return subviews.map { subview in
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width + spacing
            row = max(row, size.height)
            return frame
        }
    }
}
#endif
