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

/// As notas do Estúdio que a tela de Detalhes mostra e liga.
public struct TaskNoteLinks {
    public var docs: [StudioDoc]
    /// O que o arquivo da tarefa cita com `[[…]]` fora da descrição.
    public var refs: [String]
    /// Notas que citam a tarefa.
    public var citedBy: [StudioDoc]
    /// Para o "Enviar ao agente".
    public var studio: StudioModel?
    public var open: @MainActor (String) -> Void

    public init(docs: [StudioDoc], refs: [String], citedBy: [StudioDoc] = [], studio: StudioModel? = nil,
                open: @escaping @MainActor (String) -> Void) {
        self.docs = docs
        self.refs = refs
        self.citedBy = citedBy
        self.studio = studio
        self.open = open
    }
}

/// Detalhes em cartões e pílulas. Salva sozinho, só o que mudou.
@MainActor
public struct TaskDetailView<Accessory: View>: View {
    var themed = Themed()
    private let stored: TaskItem?
    private let projects: [Project]
    private let checklist: [ChecklistItem]
    private let links: [TaskAttachment]
    private let today: Day
    private let trailingSpace: CGFloat
    private let actions: TaskDetailActions
    private let notes: TaskNoteLinks?
    /// Quem já aparece em outras tarefas, para escolher no Responsável.
    private let people: [String]
    private let accessory: Accessory
    /// Com valor, é a página inteira: este é o destino do "‹".
    private let back: String?
    /// "Abrir como página", quando o app oferece.
    private let expand: (() -> Void)?

    #if os(iOS)
    /// Cresce com o tamanho de texto do sistema, para o rótulo não quebrar no meio.
    @ScaledMetric(relativeTo: .callout) private var scaledLabelWidth: CGFloat = 128
    #endif
    @State private var draft = TaskItem(title: "")
    @State private var base = TaskItem(title: "")
    @State private var loaded = false
    @State private var newItem = ""
    @State private var linkName = ""
    @State private var linkURL = ""
    @State private var linkError = false

    public init(stored: TaskItem?, projects: [Project], checklist: [ChecklistItem], links: [TaskAttachment],
                today: Day, trailingSpace: CGFloat = 0, notes: TaskNoteLinks? = nil, people: [String] = [],
                actions: TaskDetailActions, back: String? = nil, expand: (() -> Void)? = nil,
                @ViewBuilder accessory: () -> Accessory) {
        self.stored = stored
        self.projects = projects
        self.checklist = checklist
        self.links = links
        self.today = today
        self.trailingSpace = trailingSpace
        self.notes = notes
        self.people = people
        self.actions = actions
        self.back = back
        self.expand = expand
        self.accessory = accessory()
    }

    @State private var sending = false
    private var project: Project? { projects.first { $0.id == draft.projectID } }
    private var tint: Color { TLColor.project(draft.color ?? project?.color) }

    public var body: some View {
        VStack(spacing: 0) {
            if let back { pageHeader(back) } else { header }
            ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if back != nil { projectPill }
                    basics
                    properties
                    placeAndMeeting
                    checklistCard
                    if let notes, !notes.docs.isEmpty { connectionsCard(notes).id("ligacoes") }
                    linksCard
                    footer
                }
                .padding(16)
                .frame(maxWidth: back == nil ? .infinity : 720)
                .frame(maxWidth: .infinity)
                .padding(.trailing, trailingSpace)
            }
            .task {
                // captura de tela: a lista de ligações fica no fim da tarefa
                guard SmokeHarness.bool("smokeScroll") else { return }
                try? await Task.sleep(for: .seconds(1))
                scroll.scrollTo("ligacoes", anchor: .center)
            }
            }
        }
        .foregroundStyle(TLColor.text)
        .tint(TLColor.text)
        .background(back == nil ? TLColor.card : TLColor.bg)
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
            pinButton
            accessory
            if let expand {
                Button {
                    save()
                    expand()
                } label: { iconLabel("arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(.plain)
                    .help("Abrir como página")
                    .accessibilityLabel("Abrir como página")
            }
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

    private var pinButton: some View {
        Button { draft.pinned.toggle() } label: { iconLabel(draft.pinned ? "pin.fill" : "pin") }
            .buttonStyle(.plain)
            .help(draft.pinned ? "Tirar de Urgentes" : "Fixar em Urgentes")
            .accessibilityLabel("Fixar em Urgentes")
            .accessibilityAddTraits(draft.pinned ? .isSelected : [])
    }

    private func pageHeader(_ title: String) -> some View {
        HStack(spacing: 8) {
            Button {
                save()
                actions.close()
            } label: {
                Label(title, systemImage: "chevron.left")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .overlay(Capsule().strokeBorder(TLColor.line))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Voltar para \(title)")
            Spacer()
            pinButton
            accessory
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var projectPill: some View {
        HStack(spacing: 6) {
            Circle().fill(TLColor.ink).frame(width: 7, height: 7)
            Text(project?.name ?? "Sem projeto").font(.footnote.weight(.bold)).lineLimit(1)
        }
        .foregroundStyle(TLColor.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(tint, in: Capsule())
    }

    private func iconLabel(_ name: String) -> some View {
        Image(systemName: name)
            .font(.footnote.weight(.bold))
            .frame(width: 30, height: 30)
            // na página não há cor de projeto atrás: só contorno, como o botão de voltar
            .background(back == nil ? Color.white.opacity(0.55) : .clear, in: Circle())
            .overlay(Circle().strokeBorder(back == nil ? .clear : TLColor.line))
            .contentShape(Circle())
    }

    // MARK: título e descrição

    private var basics: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Título", text: $draft.title, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 21, weight: .bold))
                .onChange(of: draft.title) { old, new in
                    let line = CaptureText.singleLine(old: old, new: new)
                    if line.text != new { draft.title = line.text }
                }
            TextField("Descrição", text: $draft.description, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(3...)
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 80, alignment: .topLeading)
                .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: propriedades

    /// Uma coluna só: rótulo à esquerda, o mesmo dropdown à direita.
    private var properties: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("Projeto", "folder") {
                KDropdown("Projeto", selection: $draft.projectID, options: projectOptions, shrinks: true, style: .inline)
            }
            row("Status", "circle.lefthalf.filled") {
                KDropdown("Status", selection: $draft.status,
                          options: TaskStatus.allCases.map { KOption($0, $0.title) },
                          style: .inline)
            }
            row("Prioridade", "line.3.horizontal.decrease") {
                KDropdown("Prioridade", selection: $draft.priority,
                          options: [KOption(.low, "Baixa"), KOption(.medium, "Média"), KOption(.high, "Alta")],
                          style: .inline)
            }
            row("Responsável", "person") {
                KDropdown("Responsável", selection: $draft.assignee, options: assigneeOptions,
                          shrinks: true, style: .inline,
                          create: KCreate("Usar") { if let name = Assignee.stored($0) { draft.assignee = name } })
            }
            if let agent = draft.agentName {
                row("Agente", "sparkles") {
                    Text(agent).font(.callout).lineLimit(1)
                    KDropdown("Situação do agente", selection: $draft.agentState,
                              options: [KOption(.mine, "Minha"), KOption(.withAgent, "Com agente"),
                                        KOption(.awaitingOK, "Aguardando OK")],
                              style: .inline)
                }
            }
            row("Cor", "paintpalette") { KColorDropdown("Cor", selection: $draft.color, style: .inline) }
            row("Prazo", "calendar") {
                KDateDropdown("Prazo",
                              date: Binding(get: { draft.dueDate?.date(minute: 720) },
                                            set: { draft.dueDate = $0.map { Day(date: $0) } }),
                              fallback: today.date(minute: 720), clear: "Sem prazo", style: .inline)
            }
            row("Na agenda", "clock") {
                KDateDropdown("Horário na agenda", date: $draft.scheduledAt, time: true, fallback: nextHour,
                              clear: "Sem horário", style: .inline)
            }
            if draft.scheduledAt != nil { row("Duração", "timer") { duration } }
            row("Lembrar em", "bell") {
                KDateDropdown("Lembrar em", date: $draft.remindAt, time: true, fallback: nextHour,
                              clear: "Sem lembrete", style: .inline)
            }
        }
    }

    private var projectOptions: [KOption<UUID?>] {
        var out: [KOption<UUID?>] = [KOption(nil, "Sem projeto", unset: true)]
        for item in projects { out.append(KOption(item.id, item.name, dot: TLColor.project(item.color))) }
        return out
    }

    private var assigneeOptions: [KOption<String?>] {
        var out: [KOption<String?>] = [KOption(Assignee.me, "Eu")]
        for name in others { out.append(KOption(name, name)) }
        out.append(KOption(nil, Assignee.none, unset: true))
        return out
    }

    private var nextHour: Date {
        let now = Date().timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (now / 3600).rounded(.down) * 3600 + 3600)
    }

    #if os(iOS)
    private static var rowHeight: CGFloat { 46 }
    private var labelWidth: CGFloat { min(scaledLabelWidth, 170) }
    #else
    private static var rowHeight: CGFloat { 40 }
    private var labelWidth: CGFloat { 144 }
    #endif

    private func row<Value: View>(_ title: String, _ symbol: String, @ViewBuilder value: () -> Value) -> some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 15)).frame(width: 18)
                Text(title).font(.callout).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(TLColor.muted)
            .frame(width: labelWidth, alignment: .leading)
            .accessibilityHidden(true)
            value()
            Spacer(minLength: 0)
        }
        .frame(minHeight: Self.rowHeight)
    }

    /// Quem está nesta e em outras tarefas, além de "Eu".
    private var others: [String] {
        var out: [String] = []
        for name in [draft.assignee, draft.agentName].compactMap({ $0 }) + people
        where name.lowercased() != Assignee.me && !out.contains(where: { $0.lowercased() == name.lowercased() }) {
            out.append(name)
        }
        return out
    }

    /// O que a tarefa cita e quem cita a tarefa, no lugar do mapa.
    private func connectionsCard(_ notes: TaskNoteLinks) -> some View {
        let linked = Wikilink.notes(of: draft, refs: notes.refs, docs: notes.docs)
        let ids = Set(linked.map(\.id))
        let choices = notes.docs.filter { !ids.contains($0.id) && $0.folder != .templates }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        let row: (StudioDoc) -> ConnectionRow = { doc in
            let kind = doc.kind == .skill ? "Skill" : doc.kind == .knowledge ? "Conhecimento" : "Nota"
            return ConnectionRow(id: doc.id, title: doc.title, detail: [kind, doc.project].compactMap { $0 }.joined(separator: " · "),
                                 symbol: doc.isPrivate ? "lock" : "doc.text") {
                save()
                notes.open(doc.id)
            }
        }
        return softCard {
            label("Ligações")
            ConnectionRows(title: "Cita", rows: linked.map(row))
            ConnectionRows(title: "Citada por", rows: notes.citedBy.map(row))
            HStack(spacing: 8) {
                KMenu("Ligar nota") {
                    choices.map { doc in
                        // títulos repetidos em pastas diferentes: o caminho diz qual é qual
                        let name = Wikilink.isAmbiguous(doc.title, docs: notes.docs) ? "\(doc.title) — \(doc.id)" : doc.title
                        return KItem(doc.isPrivate ? "\(name) (privada)" : name, id: doc.id,
                                     symbol: doc.isPrivate ? "lock" : "doc.text") {
                            // o vínculo é o próprio `[[…]]` na descrição, legível fora do app
                            let link = Wikilink.link(to: doc, docs: notes.docs)
                            draft.description += (draft.description.isEmpty ? "" : "\n") + link
                            save()
                        }
                    }
                } label: {
                    KCapsule("Ligar nota", empty: linked.isEmpty, style: .inline, chevron: true)
                }
                .fixedSize()
                Spacer(minLength: 0)
                if let studio = notes.studio {
                    Button {
                        save()
                        sending = true
                    } label: { Label("Enviar ao agente", systemImage: "sparkles") }
                        .buttonStyle(AeliraButtonStyle())
                        .sheet(isPresented: $sending) {
                            SendSheet(studio: studio, subject: StudioGraph.taskID(draft.id), title: draft.title,
                                      project: project?.name, linked: (linked + notes.citedBy).map(\.title))
                        }
                }
            }
        }
    }

    private var duration: some View {
        let minutes = draft.durationMin ?? AgendaItem.defaultTaskMinutes
        let values = Set([15, 30, 45, 60, 75, 90, 105, 120, 150, 180, 240, 300, 360, 420, 480, minutes]).sorted()
        return KDropdown("Duração", selection: Binding(get: { minutes }, set: { draft.durationMin = $0 }),
                         options: values.map { KOption($0, Self.length($0)) }, style: .inline)
    }

    private static func length(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h\(minutes % 60)"
    }

    private func chip(_ title: String, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .modifier(ChipLook(selected: false))
        }
        .buttonStyle(.plain)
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
    var themed = Themed()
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
#endif
