#if canImport(SwiftUI)
import SwiftUI

/// Início: o dia, o que pede atenção, projetos vivos e notas recentes.
struct SmokeScroll<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView { content }
            .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "smokeScroll") ? .bottom : .top)
    }
}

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
    private var attention: Int {
        waiting.count + blocked.count + drafts.count + studio.proposals.count + host.snapshot.pendingProposals.count
    }

    @State private var width: CGFloat = 0
    @State private var deciding: AgentProposal?

    public var body: some View {
        SmokeScroll {
            VStack(alignment: .leading, spacing: 12) {
                header
                if width >= 720 {
                    habits
                    actions
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 12) { attentionCard; projects; briefing }
                            .frame(maxWidth: .infinity)
                        VStack(spacing: 12) { day; favorites; recent }
                            .frame(width: min(360, width * 0.4))
                    }
                } else {
                    // no iPhone o que pede atenção vem antes do resto (I07)
                    attentionCard
                    habits
                    actions
                    day
                    favorites
                    projects
                    recent
                    briefing
                }
            }
            .frame(maxWidth: 980)
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear { width = geo.size.width }
                    .onChange(of: geo.size.width) { _, new in width = new }
            })
            .padding(20)
            .padding(.trailing, trailing)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog(deciding.map(proposalTitle) ?? "", isPresented: Binding(get: { deciding != nil }, set: { if !$0 { deciding = nil } }),
                            titleVisibility: .visible, presenting: deciding) { proposal in
            Button("Aceitar") { decide(proposal, true) }
            Button("Descartar", role: .destructive) { decide(proposal, false) }
            Button("Cancelar", role: .cancel) {}
        } message: { proposal in
            Text(proposal.reason)
        }
    }

    @ViewBuilder private var habits: some View {
        if host.habitData != nil {
            HabitStrip(host: host) { studio.section = .agenda; studio.agendaTab = .habits }
        }
    }

    private var agenda: [AgendaItem] { host.display.agenda(on: host.today) }

    private var freeText: String {
        let free = IntervalUnion.minutes(IntervalUnion.free(agenda, in: Planner.workday(host.today)))
        return "\(free / 60)h\(String(format: "%02d", free % 60)) livres"
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(longDate).serifTitle().lineLimit(2).minimumScaleFactor(0.7).reportsTitleOffset()
                Text("\(attention == 1 ? "1 item pede" : "\(attention) itens pedem") você · \(freeText) · \(tasks.count) \(tasks.count == 1 ? "tarefa aberta" : "tarefas abertas")")
                    .font(.callout).foregroundStyle(TLColor.muted)
            }
            Spacer(minLength: 0)
            // um só botão de destaque na tela (M09)
            if width >= 720, let first = attentionItems.first {
                Button("Revisar o primeiro") { first.open() }.buttonStyle(AeliraButtonStyle(filled: true))
            }
        }
        .foregroundStyle(TLColor.text)
    }

    private var longDate: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = .app
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        let text = f.string(from: host.now)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private var actions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                action("Nova nota", "doc.text") { studio.newNote(today: host.today) }
                action("Nova tarefa", "plus") { host.startNewTask() }
                action("Diário de hoje", "sun.max") { studio.daily(host: host) }
                action("Mapa Geral", "point.3.connected.trianglepath.dotted") { studio.section = .map }
                action("Buscar", "magnifyingglass") { studio.paletteOpen = true }
            }
            .padding(.vertical, 4)
            .padding(.trailing, 36)
        }
        // o que passa da borda esmaece, em vez de parecer cortado
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.9),
                                     .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
    }

    private func action(_ title: String, _ symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: symbol).font(.callout.weight(.medium)).foregroundStyle(TLColor.text)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Notas fixadas pelo menu "Fixar no Início".
    @ViewBuilder private var favorites: some View {
        let notes = studio.docs.filter { studio.favorites.contains($0.id) }
        if !notes.isEmpty {
            Card("Fixados", count: notes.count, spacing: 0) {
                ForEach(Array(notes.enumerated()), id: \.element.id) { index, doc in
                    if index > 0 { Hairline() }
                    row(doc.title, doc.folder.title, symbol: "pin", color: TLColor.accentText) { studio.open(doc.id) }
                        .contextMenu { Button("Tirar do Início") { studio.toggleFavorite(doc.id) } }
                }
            }
        }
    }

    private var day: some View {
        let items = agenda.sorted { $0.start < $1.start }
        return Card("Hoje") {
            if items.isEmpty { Text("Nada marcado para hoje.").foregroundStyle(TLColor.muted) }
            ForEach(items.indices, id: \.self) { i in
                let past = items[i].end <= host.now
                HStack(spacing: 10) {
                    Text(host.habitTime(items[i].start)).font(.caption.monospacedDigit()).foregroundStyle(TLColor.muted)
                    Capsule().fill(TLColor.accent).frame(width: 3, height: 18)
                    Text(items[i].title).font(.callout.weight(.semibold)).lineLimit(1).strikethrough(past)
                        .foregroundStyle(past ? TLColor.muted : TLColor.text)
                    Spacer(minLength: 0)
                }
            }
            if let text = host.snapshot.briefing(host.today)?.payload.summary {
                Text(text).font(.callout).foregroundStyle(TLColor.muted)
            }
            Button("Abrir agenda") { studio.section = .agenda }.buttonStyle(AeliraButtonStyle())
        }
    }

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
                                     symbol: "lightbulb", color: TLColor.ai, chip: "Sugestão", proposal: proposal) { deciding = proposal })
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

    private var attentionCard: some View {
        let items = attentionItems
        return Card("Atenção agora", count: attention, spacing: 0) {
            if items.isEmpty { Text("Nada esperando você.").foregroundStyle(TLColor.muted).frame(minHeight: TLShape.row) }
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

    private func row(_ title: String, _ detail: String, symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(color).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.callout.weight(.semibold)).foregroundStyle(TLColor.text)
                    Text(detail).font(.caption).foregroundStyle(TLColor.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(TLColor.faint)
            }
            .frame(minHeight: TLShape.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var projects: some View {
        // os mesmos da pasta Projetos da barra lateral, menos os concluídos
        let pulses = ProjectPulse.all(projects: studio.projects.filter { $0.status != .done }, tasks: host.snapshot.tasks,
                                      docs: studio.docs, proposals: studio.proposals)
        return Card("Projetos ativos", count: pulses.count) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), alignment: .top)], spacing: 8) {
                ForEach(pulses) { pulse in
                    Button { studio.run(.project(pulse.name), host: host) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(pulse.name).font(.callout.weight(.bold)).lineLimit(1)
                            Text("\(pulse.open) \(pulse.open == 1 ? "aberta" : "abertas") · \(pulse.documents) \(pulse.documents == 1 ? "nota" : "notas")").font(.caption).foregroundStyle(TLColor.muted)
                            progress(done: pulse.done, open: pulse.open)
                            Text(pulse.mood).font(.caption.weight(.semibold))
                                .foregroundStyle(pulse.waiting > 0 ? TLColor.warn : pulse.blocked > 0 ? TLColor.bad : TLColor.ok)
                        }
                        .foregroundStyle(TLColor.text)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var recent: some View {
        let notes = studio.docs.filter { $0.folder == .mine || $0.folder == .projects }
            .sorted { ($0.meta.text("updated") ?? $0.meta.text("created") ?? "") > ($1.meta.text("updated") ?? $1.meta.text("created") ?? "") }
            .prefix(5)
        return Card("Notas recentes", spacing: 0) {
            ForEach(Array(notes.enumerated()), id: \.element.id) { index, doc in
                if index > 0 { Hairline() }
                row(doc.title, doc.folder.title, symbol: doc.kind.symbol, color: TLColor.accentText) { studio.open(doc.id) }
            }
        }
    }

    /// Quanto do projeto já foi feito (M10).
    private func progress(done: Int, open: Int) -> some View {
        let total = done + open
        let fraction = total == 0 ? 0 : CGFloat(done) / CGFloat(total)
        return Capsule().fill(TLColor.line)
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { geo in Capsule().fill(TLColor.accent).frame(width: geo.size.width * fraction) }
            }
            .accessibilityElement()
            .accessibilityLabel("\(done) de \(total) feitas")
    }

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

/// Uma linha por item, com selo de estado. No Mac, aceitar e descartar aparecem ao passar o mouse.
private struct AttentionRow: View {
    let item: AttentionItem
    let decide: (AgentProposal, Bool) -> Void
    @State private var hover = false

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
            if hover, let proposal = item.proposal {
                icon("checkmark", "Aceitar", TLColor.ok) { decide(proposal, true) }
                icon("xmark", "Descartar", TLColor.muted) { decide(proposal, false) }
            } else {
                Chip(item.chip, color: item.color).fixedSize()
            }
        }
        .padding(.vertical, 4)
        .frame(minHeight: TLShape.row)
        .onHover { hover = $0 }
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
    }

    private func restore(_ task: TaskItem) {
        var fields: JSONObject = ["archived_at": .null]
        if task.status == .done || task.status == .canceled { fields["status"] = .string("todo") }
        host.perform([.patch(.tasks, id: task.id.uuidString.lowercased(), fields)])
    }
}
#endif
