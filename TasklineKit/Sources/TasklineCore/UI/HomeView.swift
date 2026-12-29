#if canImport(SwiftUI)
import SwiftUI

/// Início: o que pede atenção, o dia, notas recentes e projetos.
public struct HomeView<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let trailing: CGFloat

    public init(studio: StudioModel, host: Host, trailing: CGFloat = 0) {
        self.studio = studio
        self.host = host
        self.trailing = trailing
    }

    private var tasks: [TaskItem] { host.snapshot.liveTasks.filter(\.isOpen) }
    private var waiting: [TaskItem] { tasks.filter { $0.agentState == .awaitingOK } }
    private var blocked: [TaskItem] { tasks.filter { $0.blocker != nil } }
    private var drafts: [StudioDoc] { studio.docs.filter { $0.folder == .outputs } }

    @State private var width: CGFloat = 0
    @State private var showIdle = false

    private var wide: Bool { width >= 720 }

    public var body: some View {
        let attention = attentionItems
        ScrollView {
            VStack(alignment: .leading, spacing: gap) {
                title(attention.count).padding(.bottom, wide ? 16 : 4)
                actions
                // Bento: blocos lado a lado no Mac, empilhados no iPhone
                row { attentionCard(attention); habits }
                row { day; recent }
                projects
                favorites
                briefing
            }
            .frame(maxWidth: 960)
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear { width = geo.size.width }
                    .onChange(of: geo.size.width) { _, new in width = new }
            })
            .padding(.horizontal, wide ? 24 : 16)
            .padding(.top, wide ? 40 : 16)
            .padding(.bottom, 24)
            .padding(.trailing, trailing)
            .frame(maxWidth: .infinity)
        }
    }

    private var gap: CGFloat { wide ? 16 : 12 }

    /// Dois blocos da mesma altura no Mac; um embaixo do outro no iPhone.
    @ViewBuilder private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if wide {
            HStack(alignment: .top, spacing: gap) { content() }
                .fixedSize(horizontal: false, vertical: true)
        } else {
            content()
        }
    }

    // MARK: ações rápidas

    @ViewBuilder private var actions: some View {
        if wide {
            HStack(spacing: 8) {
                newNote
                newTask
                diary
                map
                search
            }
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 8) { newNote; newTask }
                HStack(spacing: 8) { diary; map; search }
            }
        }
    }

    private var newNote: some View { action("Nova nota", "doc.text", .primary) { studio.newNote(today: host.today) } }
    private var newTask: some View { action("Nova tarefa", "plus") { host.startNewTask() } }
    private var diary: some View { action("Diário", "sun.max") { studio.daily(host: host) } }
    private var map: some View { action("Mapa", "point.3.connected.trianglepath.dotted") { studio.section = .map } }
    private var search: some View { action("Buscar", "magnifyingglass") { studio.paletteOpen = true } }

    private func action(_ title: String, _ symbol: String, _ kind: KButtonKind = .secondary,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: symbol).lineLimit(1).frame(maxWidth: .infinity)
        }
        .buttonStyle(AeliraButtonStyle(kind))
    }

    // MARK: cabeçalho

    private func title(_ attention: Int) -> some View {
        let today = todayTasks.count
        let summary = "\(today) \(today == 1 ? "tarefa" : "tarefas") hoje · "
            + (attention == 0 ? "nada esperando você" : "\(attention) esperando você")
        return VStack(alignment: .leading, spacing: 4) {
            Text(longDate).serifTitle().lineLimit(2).minimumScaleFactor(0.7).reportsTitleOffset()
            Text(summary).font(.callout).foregroundStyle(TLColor.muted)
        }
        .foregroundStyle(TLColor.text)
    }

    private var longDate: String {
        format(host.now, "EEEEdMMMM").capitalizedFirst
    }

    private func format(_ date: Date, _ template: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = .app
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: date)
    }

    /// O bloco aparece sempre, mesmo sem hábito marcado para hoje.
    @ViewBuilder private var habits: some View {
        let seeAll = { studio.section = .agenda; studio.agendaTab = .habits }
        if let data = host.habitData, !data.todays(host.today).isEmpty {
            HabitStrip(host: host, seeAll: seeAll)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: wide ? .infinity : nil, alignment: .topLeading)
                .glass()
        } else {
            Card("Hábitos de hoje", spacing: 0, fill: wide) {
                HStack(spacing: 8) {
                    Text("Nenhum hábito para hoje.").font(.callout).foregroundStyle(TLColor.muted)
                    Spacer(minLength: 8)
                    Button("Ver todos", action: seeAll).buttonStyle(AeliraButtonStyle(.quiet))
                }
                .frame(minHeight: 40)
            }
        }
    }

    // MARK: hoje

    private var agenda: [AgendaItem] { host.display.agenda(on: host.today) }

    /// Abertas com prazo vencido ou de hoje, ou com hora marcada hoje.
    private var todayTasks: [TaskItem] {
        let start = host.today.date(), end = host.today.adding(days: 1).date()
        return tasks.filter { task in
            if let due = task.dueDate, due <= host.today { return true }
            if let at = task.scheduledAt { return at >= start && at < end }
            return false
        }
    }

    private var day: some View {
        let items = agenda.sorted { $0.start < $1.start }
        let timed = Set(items.map(\.id))
        let loose = todayTasks.filter { !timed.contains("task:" + $0.id.uuidString) }
        let byID = Dictionary(host.snapshot.liveTasks.map { ("task:" + $0.id.uuidString, $0) }, uniquingKeysWith: { a, _ in a })
        return Card("Hoje", spacing: 0, fill: wide) {
            if items.isEmpty, loose.isEmpty {
                Text("Nada marcado para hoje.").font(.callout).foregroundStyle(TLColor.muted).frame(minHeight: 40)
            }
            ForEach(items) { item in
                dayRow(byID[item.id], title: item.title, time: host.habitTime(item.start), past: item.end <= host.now)
                Hairline()
            }
            ForEach(loose) { task in
                dayRow(task, title: task.title, time: task.dueDate.map { $0 < host.today ? "atrasada" : "" } ?? "", past: false)
                Hairline()
            }
            if let text = host.snapshot.briefing(host.today)?.payload.summary {
                Text(text).font(.callout).foregroundStyle(TLColor.muted).padding(.vertical, 8)
                Hairline()
            }
            HStack {
                Spacer(minLength: 0)
                Button("Ver agenda") { studio.section = .agenda }.buttonStyle(AeliraButtonStyle(.quiet))
            }
            .frame(minHeight: 40)
        }
    }

    private func dayRow(_ task: TaskItem?, title: String, time: String, past: Bool) -> some View {
        let done = task?.status == .done
        return HStack(spacing: 8) {
            if let task {
                Button { host.toggleDone(task) } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(done ? TLColor.ok : TLColor.muted)
                        .frame(width: 24, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel((done ? "Reabrir " : "Concluir ") + title)
            } else {
                Image(systemName: "calendar").foregroundStyle(TLColor.faint).frame(width: 24)
            }
            Button {
                if let task { host.showTask(task.id) } else { studio.section = .agenda }
            } label: {
                HStack(spacing: 8) {
                    Text(title).font(.callout.weight(.semibold)).lineLimit(1).strikethrough(done)
                        .foregroundStyle(past || done ? TLColor.muted : TLColor.text)
                    Spacer(minLength: 8)
                    Text(time).font(.caption.monospacedDigit()).foregroundStyle(TLColor.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(minHeight: 40)
    }

    // MARK: atenção

    private var attentionItems: [AttentionItem] {
        var out: [AttentionItem] = []
        for proposal in studio.proposals {
            out.append(AttentionItem(id: "change:" + proposal.id.uuidString, title: "Revisar mudança de \(proposal.author)", detail: proposal.reason,
                                     symbol: "plus.forwardslash.minus", color: TLColor.ai, chip: "Mudança") { studio.open(proposal.target) })
        }
        for doc in drafts {
            out.append(AttentionItem(id: "draft:" + doc.id, title: doc.title, detail: "Rascunho de \(doc.author)",
                                     symbol: "sparkles", color: TLColor.ai, chip: "Rascunho") { studio.open(doc.id) })
        }
        for proposal in host.snapshot.pendingProposals {
            out.append(AttentionItem(id: "proposal:" + proposal.id.uuidString, title: proposalTitle(proposal), detail: proposal.reason,
                                     symbol: "lightbulb", color: TLColor.ai, chip: "Sugestão", proposal: proposal) {
                if let id = proposal.taskID, host.snapshot.task(id) != nil { host.showTask(id) }
            })
        }
        for task in waiting {
            out.append(AttentionItem(id: "waiting:" + task.id.uuidString, title: task.title, detail: task.agentName ?? "Agente",
                                     symbol: "hand.raised", color: TLColor.warn, chip: "Aguardando OK") { host.showTask(task.id) })
        }
        for task in blocked {
            out.append(AttentionItem(id: "blocked:" + task.id.uuidString, title: task.title, detail: task.blocker ?? "",
                                     symbol: "exclamationmark.octagon", color: TLColor.bad, chip: "Bloqueado") { host.showTask(task.id) })
        }
        return out
    }

    private func attentionCard(_ items: [AttentionItem]) -> some View {
        Card("Atenção agora", count: items.isEmpty ? nil : items.count, spacing: 0, fill: wide) {
            if items.isEmpty {
                Text("Nada esperando você.").font(.callout).foregroundStyle(TLColor.muted).frame(minHeight: 40)
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Hairline() }
                AttentionRow(item: item, decide: decide)
            }
        }
    }

    private func proposalTitle(_ proposal: AgentProposal) -> String {
        let title = host.snapshot.task(proposal.taskID)?.title ?? proposal.payload["title"]?.stringValue ?? "Nova tarefa"
        return "\(proposal.agent) sugere: \(title)"
    }

    private func decide(_ proposal: AgentProposal, _ accept: Bool) {
        host.perform([.decideProposal(id: proposal.id, accept: accept, edit: nil, localTaskID: UUID())])
        host.habitToast(accept ? "Proposta aceita" : "Proposta descartada", undo: [.undoProposal(id: proposal.id)])
    }

    // MARK: projetos

    private var projects: some View {
        // os mesmos da pasta Projetos da barra lateral, menos os concluídos
        let list = studio.projects.filter { $0.status != .done }
        let pulses = ProjectPulse.all(projects: list, tasks: host.snapshot.tasks, docs: studio.docs, proposals: studio.proposals)
        let active = pulses.filter { !$0.isIdle }
        let idle = pulses.filter(\.isIdle)
        let colors = Dictionary(list.map { ($0.name, $0.color) }, uniquingKeysWith: { a, _ in a })
        return Card("Projetos ativos", count: active.count, spacing: 0) {
            ForEach(Array(active.enumerated()), id: \.element.id) { index, pulse in
                if index > 0 { Hairline() }
                projectRow(pulse, color: colors[pulse.name])
            }
            if !idle.isEmpty {
                if !active.isEmpty { Hairline() }
                Button { showIdle.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: showIdle ? "chevron.down" : "chevron.right").font(.caption).frame(width: 9)
                        Text("Sem atividade (\(idle.count))").font(.callout)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(TLColor.muted)
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showIdle {
                    ForEach(idle) { pulse in projectRow(pulse, color: colors[pulse.name]) }
                }
            }
        }
    }

    private func projectRow(_ pulse: ProjectPulse, color: String?) -> some View {
        let notes = "\(pulse.documents) \(pulse.documents == 1 ? "nota" : "notas")"
        let state = Text(pulse.mood).font(.caption.weight(.semibold))
            .foregroundStyle(pulse.waiting > 0 ? TLColor.warn : pulse.blocked > 0 ? TLColor.bad
                             : pulse.open > 0 ? TLColor.muted : pulse.done > 0 ? TLColor.ok : TLColor.faint)
        let dot = Circle().fill(TLColor.project(color ?? "slate")).frame(width: 9, height: 9)
        return Button { studio.run(.project(pulse.name), host: host) } label: {
            Group {
                if wide {
                    HStack(spacing: 12) {
                        dot
                        Text(pulse.name).font(.callout.weight(.semibold)).lineLimit(1)
                        Spacer(minLength: 8)
                        progress(pulse).frame(width: 200, alignment: .leading)
                        Text(notes).font(.caption).foregroundStyle(TLColor.muted).frame(width: 70, alignment: .trailing)
                        state.frame(width: 120, alignment: .trailing)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            dot
                            Text(pulse.name).font(.callout.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 8)
                            state
                        }
                        HStack(spacing: 8) {
                            progress(pulse)
                            Spacer(minLength: 8)
                            Text(notes).font(.caption).foregroundStyle(TLColor.muted)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .foregroundStyle(TLColor.text)
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// A barra nunca aparece sem o número; sem tarefas, não há barra.
    @ViewBuilder private func progress(_ pulse: ProjectPulse) -> some View {
        let total = pulse.done + pulse.open
        if total == 0 {
            Text(pulse.mood == "Sem tarefas" ? "" : "Sem tarefas").font(.caption).foregroundStyle(TLColor.faint)
        } else {
            HStack(spacing: 8) {
                Capsule().fill(TLColor.line)
                    .frame(width: 110, height: 4)
                    .overlay(alignment: .leading) {
                        Capsule().fill(TLColor.accent).frame(width: 110 * CGFloat(pulse.done) / CGFloat(total))
                    }
                    .accessibilityHidden(true)
                Text(wide ? "\(pulse.done) de \(total)" : "\(pulse.done) de \(total) feitas")
                    .font(.caption.monospacedDigit()).foregroundStyle(TLColor.muted).lineLimit(1)
            }
        }
    }

    // MARK: notas

    /// Notas fixadas pelo menu "Fixar no Início".
    @ViewBuilder private var favorites: some View {
        let notes = studio.docs.filter { studio.favorites.contains($0.id) }
        if !notes.isEmpty {
            Card("Fixados", count: notes.count, spacing: 0) {
                ForEach(Array(notes.enumerated()), id: \.element.id) { index, doc in
                    if index > 0 { Hairline() }
                    noteRow(doc, symbol: "pin")
                        .contextMenu { Button("Tirar do Início") { studio.toggleFavorite(doc.id) } }
                }
            }
        }
    }

    private var recent: some View {
        let notes = studio.docs.filter { $0.folder == .mine || $0.folder == .projects }
            .sorted { stamp($0) > stamp($1) }
            .prefix(5)
        return Card("Notas recentes", spacing: 0, fill: wide) {
            if notes.isEmpty {
                Text("Nenhuma nota ainda.").font(.callout).foregroundStyle(TLColor.muted).frame(minHeight: 40)
            }
            ForEach(Array(notes.enumerated()), id: \.element.id) { index, doc in
                if index > 0 { Hairline() }
                noteRow(doc, symbol: doc.kind.symbol)
            }
        }
    }

    private func stamp(_ doc: StudioDoc) -> String {
        doc.meta.text("updated") ?? doc.meta.text("created") ?? ""
    }

    private func noteRow(_ doc: StudioDoc, symbol: String) -> some View {
        Button { studio.open(doc.id) } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(TLColor.accentText).frame(width: 24)
                Text(doc.title).font(.callout.weight(.semibold)).foregroundStyle(TLColor.text).lineLimit(1)
                Spacer(minLength: 8)
                Text(ago(stamp(doc))).font(.caption).foregroundStyle(TLColor.muted)
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// "hoje", "ontem", "dom" ou "12 de dez.": as notas guardam só o dia.
    private func ago(_ value: String) -> String {
        let day = String(value.prefix(10))
        if day.isEmpty { return "" }
        if day == host.today.value { return "hoje" }
        if day == host.today.adding(days: -1).value { return "ontem" }
        for back in 2...6 where day == host.today.adding(days: -back).value {
            return format(host.today.adding(days: -back).date(minute: 720), "EEE")
        }
        let parts = day.split(separator: "-")
        return parts.count == 3 ? "\(parts[2])/\(parts[1])" : day
    }

    // MARK: briefing

    /// Pendências e notícias do briefing da manhã.
    @ViewBuilder private var briefing: some View {
        if let briefing = host.snapshot.briefing(host.today) {
            let pending = briefing.payload.agentPending ?? []
            let news = Array((briefing.payload.news ?? []).prefix(5))
            if !pending.isEmpty || !news.isEmpty {
                Card("Briefing de hoje") {
                    ForEach(pending, id: \.ref) { item in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.title).font(.callout.weight(.semibold))
                                Text([item.agent, item.status].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(TLColor.muted)
                            }
                            Spacer()
                            if host.snapshot.briefingTask(ref: item.ref) == nil {
                                Button("Virar tarefa") { turnIntoTask(item.ref) }.buttonStyle(AeliraButtonStyle())
                            }
                        }
                    }
                    ForEach(news.indices, id: \.self) { index in
                        if let url = URL(string: news[index].url), url.scheme == "https" {
                            Link(news[index].title, destination: url).font(.callout).tint(TLColor.accentText)
                        }
                    }
                }
            }
        }
    }

    private func turnIntoTask(_ ref: String) {
        let local = UUID()
        host.perform([.taskFromBriefing(date: host.today, ref: ref, projectID: nil, localTaskID: local),
                      .patch(.tasks, id: local.uuidString.lowercased(), ["pinned": .bool(true)])])
    }
}

/// Uma pendência do Início.
private struct AttentionItem: Identifiable {
    var id: String
    var title: String
    var detail: String
    var symbol: String
    var color: Color
    var chip: String
    var proposal: AgentProposal?
    var open: () -> Void

    init(id: String, title: String, detail: String, symbol: String, color: Color, chip: String,
         proposal: AgentProposal? = nil, open: @escaping () -> Void) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.color = color
        self.chip = chip
        self.proposal = proposal
        self.open = open
    }
}

/// Uma linha por item, com selo de estado. Sugestões se aceitam ou descartam ali mesmo.
private struct AttentionRow: View {
    let item: AttentionItem
    let decide: (AgentProposal, Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: item.open) {
                HStack(spacing: 10) {
                    Image(systemName: item.symbol).foregroundStyle(item.color).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.callout.weight(.semibold)).foregroundStyle(TLColor.text).lineLimit(1)
                        if !item.detail.isEmpty { Text(item.detail).font(.caption).foregroundStyle(TLColor.muted).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let proposal = item.proposal {
                icon("checkmark", "Aceitar", TLColor.ok) { decide(proposal, true) }
                icon("xmark", "Descartar", TLColor.muted) { decide(proposal, false) }
            } else {
                Chip(item.chip, color: item.color).fixedSize()
            }
        }
        .padding(.vertical, 4)
        .frame(minHeight: TLShape.row)
    }

    private func icon(_ symbol: String, _ title: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.callout.weight(.semibold)).foregroundStyle(color)
                .frame(width: 28, height: 24)
                .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Lista de tarefas com filtros; arquivo incluso.
public struct TasksView<Host: StudioHost>: View {
    enum Filter: String, CaseIterable { case open = "Abertas", blocked = "Bloqueadas", agent = "Com agente", archive = "Arquivo" }

    @ObservedObject private var host: Host
    private let trailing: CGFloat
    @State private var filter = Filter.open
    @State private var project: UUID?

    public init(host: Host, trailing: CGFloat = 0) {
        self.host = host
        self.trailing = trailing
    }

    private var tasks: [TaskItem] {
        host.snapshot.liveTasks.filter { task in
            if let project, task.projectID != project { return false }
            switch filter {
            case .open: return task.isOpen
            case .blocked: return task.isOpen && task.blocker != nil
            case .agent: return task.isOpen && task.agentName != nil
            case .archive: return !task.isOpen
            }
        }
        .sorted { ($0.dueDate?.value ?? "9999", $0.title) < ($1.dueDate?.value ?? "9999", $1.title) }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tarefas").screenTitle().foregroundStyle(TLColor.text)
                    Spacer()
                    Button("Nova tarefa") { host.startNewTask() }.buttonStyle(AeliraButtonStyle(filled: true))
                }
                PillSegments("Filtro", selection: $filter, options: Filter.allCases, expands: true) { $0.rawValue }
                ProjectPill(projects: host.snapshot.projects, selection: $project)
                if tasks.isEmpty {
                    Text("Nenhuma tarefa aqui.").foregroundStyle(TLColor.muted).padding(.vertical, 20)
                }
                if !tasks.isEmpty {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                            if index > 0 { Hairline() }
                            row(task)
                        }
                    }
                    .glass()
                }
            }
            .frame(maxWidth: 860)
            .padding(20)
            .padding(.trailing, trailing)
            .frame(maxWidth: .infinity)
        }
    }

    private func row(_ task: TaskItem) -> some View {
        let owner = host.snapshot.project(task.projectID)
        return HStack(spacing: 10) {
            Button { host.toggleDone(task) } label: {
                Image(systemName: task.status == .done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(task.status == .done ? TLColor.ok : TLColor.muted)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.status == .done ? "Reabrir" : "Concluir")
            Button { host.showTask(task.id) } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(task.title).font(.callout.weight(.semibold)).strikethrough(task.status == .done)
                        HStack(spacing: 6) {
                            if let owner {
                                Circle().fill(TLColor.project(owner.color)).frame(width: 8, height: 8)
                                Text(owner.name)
                            }
                            if let due = task.dueDate { Text("prazo " + String(due.value.suffix(5).split(separator: "-").reversed().joined(separator: "/"))) }
                        }
                        .font(.caption)
                        .foregroundStyle(TLColor.muted)
                    }
                    Spacer(minLength: 0)
                    if task.priority == .high { Chip("Alta", color: TLColor.bad) }
                    if task.blocker != nil { Chip("Bloqueada", color: TLColor.bad) }
                    if task.agentState == .awaitingOK {
                        Chip("Aguardando OK", color: TLColor.warn)
                    } else if let agent = task.agentName {
                        Chip(agent, symbol: "sparkles", color: TLColor.ai)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if filter == .archive {
                Button("Restaurar") { restore(task) }.buttonStyle(AeliraButtonStyle())
            }
        }
        .foregroundStyle(TLColor.text)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minHeight: TLShape.row)
        .background(task.color.map { TLColor.project($0).opacity(0.24) } ?? .clear)
        .overlay(alignment: .leading) {
            if let color = task.color { Rectangle().fill(TLColor.project(color)).frame(width: 4) }
        }
    }

    private func restore(_ task: TaskItem) {
        var fields: JSONObject = ["archived_at": .null]
        if task.status == .done || task.status == .canceled { fields["status"] = .string("todo") }
        host.perform([.patch(.tasks, id: task.id.uuidString.lowercased(), fields)])
    }
}
private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
#endif
