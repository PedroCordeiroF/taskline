#if canImport(SwiftUI)
import SwiftUI

/// Início: o que pede atenção, o dia, notas recentes e projetos.
public struct HomeView<Host: StudioHost>: View {
    var themed = Themed()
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
    @State private var allAttention = false
    @State private var allProjects = false

    private var wide: Bool { width >= 720 }

    /// O iPhone não é o bento do Mac empilhado: lista editorial, um cartão só.
    private var phone: Bool {
        #if os(iOS)
        return !wide
        #else
        return false
        #endif
    }

    public var body: some View {
        let attention = attentionItems
        ScrollView {
            VStack(alignment: .leading, spacing: phone ? 20 : gap) {
                if phone {
                    phoneHome(attention)
                } else {
                    if width >= 900 {
                        // a data não quebra ao meio: sem espaço ao lado, as ações descem
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .bottom, spacing: gap) {
                                title(attention.count).fixedSize()
                                Spacer(minLength: 0)
                                actions
                            }
                            VStack(alignment: .leading, spacing: gap) {
                                title(attention.count)
                                actions
                            }
                        }
                    } else {
                        title(attention.count)
                        actions
                    }
                    HabitPillRow(host: host, seeAll: seeHabits)
                    row { attentionCard(attention) } right: { day }
                    row { projects } right: { recent }
                    favorites
                    briefing
                }
            }
            .frame(maxWidth: 1088)
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear { width = geo.size.width }
                    .onChange(of: geo.size.width) { _, new in width = new }
            })
            .padding(.horizontal, wide ? 24 : phone ? 20 : 16)
            .padding(.top, wide ? 40 : 16)
            .padding(.bottom, 24)
            .padding(.trailing, trailing)
            .frame(maxWidth: .infinity)
        }
    }

    private var gap: CGFloat { wide ? 16 : 12 }

    /// Janela larga: 7 + 5 colunas, mesma altura. Estreita: um embaixo do outro.
    @ViewBuilder private func row<L: View, R: View>(@ViewBuilder _ left: () -> L, @ViewBuilder right: () -> R) -> some View {
        if wide {
            HStack(alignment: .top, spacing: gap) {
                left().frame(width: (width - gap) * 7 / 12)
                right().frame(maxWidth: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            left()
            right()
        }
    }

    // MARK: iPhone

    /// No iPhone não há mapa: "versão antiga" vira aviso aqui, só quando houver.
    @ViewBuilder private var staleNotice: some View {
        let stale = studio.stale
        if !stale.isEmpty {
            VStack(spacing: 0) {
                ForEach(stale.indices.prefix(3), id: \.self) { i in
                    if i > 0 { Hairline() }
                    Button { studio.open(stale[i].doc.id) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(TLColor.warn)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(stale[i].doc.title).font(.callout.weight(.semibold)).foregroundStyle(TLColor.text)
                                Text("Usa versão antiga de \(stale[i].source.title)").font(.caption).foregroundStyle(TLColor.muted)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(TLColor.faint)
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if stale.count > 3 {
                    Text("e mais \(stale.count - 3)").font(.caption).foregroundStyle(TLColor.muted).padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .glass()
        }
    }

    @ViewBuilder private func phoneHome(_ attention: [AttentionItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(longDate).font(.footnote).foregroundStyle(TLColor.muted)
            Text(headline(attention.count)).serifTitle().foregroundStyle(TLColor.text)
                .fixedSize(horizontal: false, vertical: true).reportsTitleOffset()
        }
        HabitPillRow(host: host, seeAll: seeHabits)
        if !attention.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(attention.prefix(allAttention ? attention.count : 3).enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Hairline() }
                    AttentionRow(item: item, compact: true, decide: decide)
                        .frame(minHeight: 52)
                }
                if attention.count > 3 { moreAttention(attention.count) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .glass()
        }
        staleNotice
        section("Hoje", link: "Diário", action: { studio.daily(host: host) }) {
            let entries = dayEntries
            if entries.isEmpty {
                Text("Nada marcado para hoje.").font(.callout).foregroundStyle(TLColor.muted).frame(minHeight: 40)
            }
            ForEach(entries.prefix(3)) { entry in
                dayRow(entry.task, title: entry.title, time: entry.time, past: entry.past)
                Hairline()
            }
            if entries.count > 3 {
                Button("Ver agenda (\(entries.count))") { studio.section = .agenda }
                    .buttonStyle(AeliraButtonStyle(.quiet))
            }
        }
        phoneProjects
        section("Notas recentes") {
            noteList(recentNotes, empty: "Nenhuma nota ainda.")
        }
        favorites
        briefing
    }

    private func headline(_ count: Int) -> String {
        switch count {
        case 0: return "Nada esperando você."
        case 1: return "1 coisa pede você hoje."
        default: return "\(count) coisas pedem você hoje."
        }
    }

    private func section<Content: View>(_ title: String, link: String? = nil, action: (() -> Void)? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.headline).foregroundStyle(TLColor.text)
                Spacer()
                if let link, let action {
                    Button(action: action) {
                        Text(link + " ›").font(.footnote).foregroundStyle(TLColor.muted)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(minHeight: 32)
            content()
        }
    }

    private var phoneProjects: some View {
        let list = studio.projects.filter { $0.status != .done }
        let pulses = ProjectPulse.all(projects: list, tasks: host.snapshot.tasks, docs: studio.docs, proposals: studio.proposals)
        let active = pulses.filter { !$0.isIdle }
        let shown = allProjects ? pulses : Array(active.prefix(3))
        let colors = Dictionary(list.map { ($0.name, $0.color) }, uniquingKeysWith: { a, _ in a })
        return section("Projetos ativos",
                       link: pulses.count > 3 || active.count < pulses.count
                           ? (allProjects ? "Ver menos" : "Ver todos (\(pulses.count))") : nil,
                       action: { allProjects.toggle() }) {
            ForEach(shown) { pulse in
                Button { studio.run(.project(pulse.name), host: host) } label: {
                    HStack(spacing: 10) {
                        Circle().fill(TLColor.project(colors[pulse.name] ?? "slate")).frame(width: 9, height: 9)
                        Text(pulse.name).font(.callout).foregroundStyle(TLColor.text).lineLimit(1)
                        Spacer(minLength: 8)
                        if pulse.done + pulse.open > 0 {
                            Text("\(pulse.done) de \(pulse.done + pulse.open)")
                                .font(.caption.monospacedDigit()).foregroundStyle(TLColor.muted)
                        }
                        moodText(pulse)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Hairline()
            }
        }
    }

    private func moodText(_ pulse: ProjectPulse) -> some View {
        Text(pulse.mood).font(.caption.weight(.semibold))
            .foregroundStyle(pulse.waiting > 0 ? TLColor.warn : pulse.blocked > 0 ? TLColor.bad
                             : pulse.open > 0 ? TLColor.muted : pulse.done > 0 ? TLColor.ok : TLColor.faint)
    }

    private func moreAttention(_ count: Int) -> some View {
        Button(allAttention ? "Ver menos" : "Ver todas (\(count))") { allAttention.toggle() }
            .buttonStyle(AeliraButtonStyle(.quiet))
            .frame(maxWidth: .infinity, minHeight: 40)
    }

    // MARK: ações rápidas

    @ViewBuilder private var actions: some View {
        #if os(macOS)
        // cada botão no seu tamanho: numa linha só, ou em duas quando a janela é estreita
        ViewThatFits(in: .horizontal) {
            oneRow
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) { newNote; newTask }
                HStack(spacing: 6) { diary; map; search }
            }
        }
        .padding(.bottom, 4)
        #else
        if width >= 900 {
            oneRow
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 8) { newNote; newTask }
                HStack(spacing: 8) {
                    diary
                    if StudioModel.hasMap { map }
                    search
                }
            }
        }
        #endif
    }

    private var oneRow: some View {
        HStack(spacing: 6) {
            search
            if StudioModel.hasMap { map }
            diary
            newTask
            newNote
        }
        .fixedSize()
    }

    private var newNote: some View { action("Nova nota", "doc.text", .primary) { studio.newNote(today: host.today) } }
    private var newTask: some View { action("Nova tarefa", "plus") { host.startNewTask() } }
    private var diary: some View { action("Diário de hoje", "sun.max", .quiet) { studio.daily(host: host) } }
    private var map: some View { action("Mapa Geral", "point.3.connected.trianglepath.dotted", .quiet) { studio.section = .map } }
    private var search: some View { action("Buscar", "magnifyingglass", .quiet) { studio.paletteOpen = true } }

    private var stretched: Bool {
        #if os(macOS)
        return false
        #else
        return width < 900
        #endif
    }

    private func action(_ title: String, _ symbol: String, _ kind: KButtonKind = .secondary,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: symbol).lineLimit(1).frame(maxWidth: stretched ? .infinity : nil)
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

    private func seeHabits() { studio.showHabits() }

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

    private var dayEntries: [DayEntry] {
        let items = agenda.sorted { $0.start < $1.start }
        let timed = Set(items.map(\.id))
        let loose = todayTasks.filter { !timed.contains("task:" + $0.id.uuidString) }
        let byID = Dictionary(host.snapshot.liveTasks.map { ("task:" + $0.id.uuidString, $0) }, uniquingKeysWith: { a, _ in a })
        return items.map { item in
            DayEntry(id: item.id, task: byID[item.id], title: item.title,
                     time: host.habitTime(item.start), past: item.end <= host.now)
        } + loose.map { task in
            DayEntry(id: "loose:" + task.id.uuidString, task: task, title: task.title,
                     time: task.dueDate.map { $0 < host.today ? "atrasada" : "" } ?? "", past: false)
        }
    }

    private var day: some View {
        let entries = dayEntries
        // o que vem a seguir primeiro; três linhas deixam os cartões acima da dobra
        let shown = Array((entries.filter { !$0.past } + entries.filter(\.past)).prefix(3))
        return Card("Hoje", spacing: 0, fill: wide) {
            if entries.isEmpty {
                Text("Nada marcado para hoje.").font(.callout).foregroundStyle(TLColor.muted).frame(minHeight: 40)
            }
            ForEach(shown) { entry in
                dayRow(entry.task, title: entry.title, time: entry.time, past: entry.past)
                Hairline()
            }
            if let text = host.snapshot.briefing(host.today)?.payload.summary {
                Text(text).font(.callout).foregroundStyle(TLColor.muted).padding(.vertical, 8)
                Hairline()
            }
            HStack {
                Spacer(minLength: 0)
                Button(entries.count > shown.count ? "Ver agenda (\(entries.count))" : "Ver agenda") { studio.section = .agenda }.buttonStyle(AeliraButtonStyle(.quiet))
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
            out.append(AttentionItem(id: "change:" + proposal.id.uuidString, title: "Revisar mudança de \(proposal.author.capitalizedFirst)", detail: proposal.reason,
                                     symbol: "plus.forwardslash.minus", color: TLColor.ai, chip: "Mudança",
                                     action: "Ver diff") { studio.open(proposal.target) })
        }
        for doc in drafts {
            out.append(AttentionItem(id: "draft:" + doc.id, title: doc.title, detail: "Rascunho de \(doc.author.capitalizedFirst)",
                                     symbol: "sparkles", color: TLColor.ai, chip: "Rascunho",
                                     action: "Abrir") { studio.open(doc.id) })
        }
        for proposal in host.snapshot.pendingProposals {
            out.append(AttentionItem(id: "proposal:" + proposal.id.uuidString, title: proposalTitle(proposal), detail: proposal.reason,
                                     symbol: "lightbulb", color: TLColor.ai, chip: "Sugestão", proposal: proposal) {
                if let id = proposal.taskID, host.snapshot.task(id) != nil { host.showTask(id) }
            })
        }
        for task in waiting {
            out.append(AttentionItem(id: "waiting:" + task.id.uuidString, title: task.title, detail: task.agentName ?? "Agente",
                                     symbol: "hand.raised", color: TLColor.warn, chip: "Aguardando OK",
                                     action: "Concluir", task: task, complete: { host.toggleDone(task) }) { host.showTask(task.id) })
        }
        for task in blocked {
            out.append(AttentionItem(id: "blocked:" + task.id.uuidString, title: task.title, detail: task.blocker ?? "",
                                     symbol: "exclamationmark.octagon", color: TLColor.bad, chip: "Bloqueado",
                                     action: "Concluir", task: task, complete: { host.toggleDone(task) }) { host.showTask(task.id) })
        }
        return out
    }

    private func attentionCard(_ items: [AttentionItem]) -> some View {
        Card("Atenção agora", count: items.isEmpty ? nil : items.count, spacing: 0, fill: wide) {
            if items.isEmpty {
                Text("Nada esperando você.").font(.callout).foregroundStyle(TLColor.muted).frame(minHeight: 40)
            }
            ForEach(Array(items.prefix(allAttention ? items.count : 3).enumerated()), id: \.element.id) { index, item in
                if index > 0 { Hairline() }
                AttentionRow(item: item, compact: false, decide: decide)
            }
            if items.count > 3 { moreAttention(items.count) }
        }
    }

    private func proposalTitle(_ proposal: AgentProposal) -> String {
        let title = host.snapshot.task(proposal.taskID)?.title ?? proposal.payload["title"]?.stringValue ?? "Nova tarefa"
        return "\(proposal.agent.capitalizedFirst) sugere: \(title)"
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
        return Card("Projetos ativos", count: active.count, spacing: 0, fill: wide) {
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
        let state = moodText(pulse)
        let dot = Circle().fill(TLColor.project(color ?? "slate")).frame(width: 9, height: 9)
        return Button { studio.run(.project(pulse.name), host: host) } label: {
            Group {
                if width >= 900 {
                    HStack(spacing: 10) {
                        dot
                        Text(pulse.name).font(.callout.weight(.semibold)).lineLimit(1)
                        Spacer(minLength: 8)
                        progress(pulse).frame(width: 170, alignment: .leading)
                        Text(notes).font(.caption).foregroundStyle(TLColor.muted).frame(width: 56, alignment: .trailing)
                        state.frame(width: 105, alignment: .trailing)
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
                Text(width >= 900 ? "\(pulse.done) de \(total)" : "\(pulse.done) de \(total) feitas")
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

    private var recentNotes: [StudioDoc] {
        Array(studio.docs.filter { $0.folder == .mine || $0.folder == .projects }
            .sorted { stamp($0) > stamp($1) }
            .prefix(5))
    }

    private var recent: some View {
        Card("Notas recentes", spacing: 0, fill: wide) {
            noteList(recentNotes, empty: "Nenhuma nota ainda.")
        }
    }

    @ViewBuilder private func noteList(_ notes: [StudioDoc], empty: String) -> some View {
        if notes.isEmpty {
            Text(empty).font(.callout).foregroundStyle(TLColor.muted).frame(minHeight: 40)
        }
        ForEach(Array(notes.enumerated()), id: \.element.id) { index, doc in
            if index > 0 { Hairline() }
            noteRow(doc, symbol: doc.kind.symbol)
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

private struct DayEntry: Identifiable {
    var id: String
    var task: TaskItem?
    var title: String
    var time: String
    var past: Bool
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
    var action: String?
    var task: TaskItem?
    var complete: (() -> Void)?
    var open: () -> Void

    init(id: String, title: String, detail: String, symbol: String, color: Color, chip: String,
         proposal: AgentProposal? = nil, action: String? = nil, task: TaskItem? = nil,
         complete: (() -> Void)? = nil, open: @escaping () -> Void) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.color = color
        self.chip = chip
        self.proposal = proposal
        self.action = action
        self.task = task
        self.complete = complete
        self.open = open
    }
}

/// Uma linha por item. No Mac a ação fica na linha; no iPhone o círculo conclui e a linha abre.
private struct AttentionRow: View {
    var themed = Themed()
    let item: AttentionItem
    let compact: Bool
    let decide: (AgentProposal, Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            if compact, let complete = item.complete {
                Button(action: complete) {
                    Image(systemName: "circle").font(.title3).foregroundStyle(TLColor.muted)
                        .frame(width: 28, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Concluir " + item.title)
            }
            Button(action: item.open) {
                HStack(spacing: 10) {
                    if !compact || item.complete == nil {
                        Image(systemName: item.symbol).foregroundStyle(item.color).frame(width: compact ? 28 : 22)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.callout.weight(.semibold)).foregroundStyle(TLColor.text).lineLimit(compact ? 3 : 2)
                            .multilineTextAlignment(.leading)
                        if !item.detail.isEmpty { Text(item.detail).font(.caption).foregroundStyle(TLColor.muted).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    if compact, item.proposal == nil {
                        Text(item.complete == nil ? (item.action ?? item.chip) + " ›" : item.chip)
                            .font(.caption).foregroundStyle(item.color).fixedSize()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let proposal = item.proposal {
                if compact {
                    icon("checkmark", "Aceitar", TLColor.ok) { decide(proposal, true) }
                    icon("xmark", "Descartar", TLColor.muted) { decide(proposal, false) }
                } else {
                    Button("Aceitar") { decide(proposal, true) }.buttonStyle(AeliraButtonStyle(.quiet)).fixedSize()
                    Button("Descartar") { decide(proposal, false) }.buttonStyle(AeliraButtonStyle(.quiet)).fixedSize()
                }
            } else if !compact {
                // o selo só diz o estado; quando ele repetiria o botão, fica de fora
                if item.chip != "Rascunho", item.chip != "Mudança" { Chip(item.chip, color: item.color).fixedSize() }
                if let title = item.action {
                    Button(title, action: item.complete ?? item.open)
                        .buttonStyle(AeliraButtonStyle(.quiet))
                        .fixedSize()
                }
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

/// Onde os filtros da lista ficam guardados: a mesma escolha vale na lista e na coluna do Mac.
public enum TaskListPrefs {
    public static let filterKey = "taskline.filter.tasks"
    public static let hideAgentsKey = "taskline.filter.tasks.hideAgents"

    @MainActor static func facts<Host: StudioHost>(_ task: TaskItem, _ host: Host) -> ItemFacts {
        ItemFacts(task, project: host.snapshot.project(task.projectID)?.name, today: host.today)
    }

    /// As tarefas abertas sem hora, já com o filtro escolhido.
    @MainActor public static func unscheduled<Host: StudioHost>(_ host: Host) -> [TaskItem] {
        let data = UserDefaults.standard.data(forKey: filterKey) ?? Data()
        let chosen = (try? JSONDecoder().decode(PropertyFilter.self, from: data)) ?? PropertyFilter()
        let hide = UserDefaults.standard.bool(forKey: hideAgentsKey)
        return TaskList.sorted(host.snapshot.liveTasks.filter { task in
            task.isOpen && task.scheduledAt == nil && chosen.matches(facts(task, host)) && (!hide || task.holder == nil)
        })
    }
}

private struct ListHeading: View {
    var themed = Themed()
    let text: String
    let count: Int

    var body: some View {
        Text("\(text) · \(count)")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(TLColor.muted)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Coluna "Sem hora" da Agenda no Mac: arraste para um horário; solte de volta para tirar a hora.
public struct TaskColumn<Host: StudioHost, Card: View>: View {
    var themed = Themed()
    @ObservedObject private var host: Host
    private let trailing: CGFloat
    private let unschedule: ([String]) -> Bool
    private let card: (TaskItem) -> Card
    @AppStorage(TaskListPrefs.filterKey) private var savedFilter = Data()
    @AppStorage(TaskListPrefs.hideAgentsKey) private var hideAgents = false

    public init(host: Host, trailing: CGFloat = 0, unschedule: @escaping ([String]) -> Bool,
                @ViewBuilder card: @escaping (TaskItem) -> Card) {
        self.host = host
        self.trailing = trailing
        self.unschedule = unschedule
        self.card = card
    }

    private var criteria: Binding<PropertyFilter> {
        Binding(get: { (try? JSONDecoder().decode(PropertyFilter.self, from: savedFilter)) ?? PropertyFilter() },
                set: { savedFilter = (try? JSONEncoder().encode($0)) ?? Data() })
    }

    private var all: [TaskItem] { host.snapshot.liveTasks.filter { $0.isOpen && $0.scheduledAt == nil } }

    public var body: some View {
        let shown = TaskListPrefs.unscheduled(host)
        let setup = FilterSetup(filter: criteria, facts: all.map { TaskListPrefs.facts($0, host) },
                                hideAgents: $hideAgents, shown: shown.count)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ListHeading(text: "Sem hora", count: shown.count).fixedSize()
                Spacer(minLength: 0)
                FilterButton(setup: setup)
            }
            FilterChips(setup: setup)
            ScrollView {
                LazyVStack(spacing: 8) {
                    if shown.isEmpty {
                        if setup.isOn, !all.isEmpty {
                            FilterEmpty { setup.clear() }
                        } else {
                            Text("Inbox zerada.").font(.footnote).foregroundStyle(TLColor.muted).padding(.vertical, 12)
                        }
                    }
                    ForEach(shown) { card($0) }
                }
                .padding(.trailing, trailing)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in unschedule(items) }
    }
}

/// Lista de tarefas por quando vencem, com filtros; arquivo incluso. Fica dentro da Agenda.
public struct TasksView<Host: StudioHost>: View {
    var themed = Themed()
    typealias Filter = TaskList.Mode

    @ObservedObject private var host: Host
    private let trailing: CGFloat
    @State private var filter = Filter.open
    @AppStorage("taskline.assignee.tasks") private var oldAssignee = ""
    @AppStorage(TaskListPrefs.filterKey) private var savedFilter = Data()
    @AppStorage(TaskListPrefs.hideAgentsKey) private var hideAgents = false

    public init(host: Host, trailing: CGFloat = 0) {
        self.host = host
        self.trailing = trailing
    }

    private var criteria: Binding<PropertyFilter> {
        Binding(get: { (try? JSONDecoder().decode(PropertyFilter.self, from: savedFilter)) ?? PropertyFilter() },
                set: { savedFilter = (try? JSONEncoder().encode($0)) ?? Data() })
    }

    /// O que a aba mostra, antes dos filtros.
    private var inTab: [TaskItem] {
        host.snapshot.liveTasks.filter { TaskList.includes($0, filter) }
    }

    private func facts(_ task: TaskItem) -> ItemFacts { TaskListPrefs.facts(task, host) }

    /// Em "Com agente", ocultar as de agentes deixaria a lista sempre vazia.
    private var hidingAgents: Bool { hideAgents && filter != .agent }

    private var matching: [TaskItem] {
        let chosen = criteria.wrappedValue
        return inTab.filter { chosen.matches(facts($0)) }
    }

    private var tasks: [TaskItem] {
        TaskList.sorted(matching.filter { !hidingAgents || $0.holder == nil })
    }

    private var setup: FilterSetup {
        FilterSetup(filter: criteria, facts: inTab.map(facts),
                    hideAgents: filter == .agent ? nil : $hideAgents, shown: tasks.count)
    }

    /// O antigo seletor de responsável vira filtro, uma vez.
    private func migrateAssignee() {
        guard !oldAssignee.isEmpty else { return }
        switch AssigneeScope(stored: oldAssignee, fallback: .all) {
        case .all: break
        case .mine: hideAgents = true
        case .agent(let name):
            var chosen = criteria.wrappedValue
            chosen.toggle("assignee", name)
            criteria.wrappedValue = chosen
        }
        oldAssignee = ""
    }

    public var body: some View {
        let shown = tasks
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                controls
                FilterChips(setup: setup)
                let hidden = matching.count - shown.count
                if hidden > 0 {
                    Text(hidden == 1 ? "1 tarefa de agente oculta" : "\(hidden) tarefas de agentes ocultas")
                        .font(.footnote).foregroundStyle(TLColor.muted)
                }
                if shown.isEmpty {
                    if setup.isOn, !inTab.isEmpty {
                        FilterEmpty { setup.clear() }
                    } else {
                        Text("Nenhuma tarefa aqui.").foregroundStyle(TLColor.muted).padding(.vertical, 20)
                    }
                } else if filter == .archive {
                    card(shown)
                } else {
                    ForEach(TaskList.groups(shown, today: host.today)) { group in
                        ListHeading(text: group.bucket.rawValue, count: group.tasks.count)
                            .padding(.top, 4)
                        card(group.tasks)
                    }
                }
            }
            .frame(maxWidth: 860)
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 20)
            .padding(.trailing, trailing)
            .frame(maxWidth: .infinity)
        }
        .onAppear { migrateAssignee() }
    }

    @ViewBuilder private var controls: some View {
        #if os(iOS)
        HStack(spacing: 6) {
            ForEach([Filter.open, .blocked, .agent]) { mode in modeChip(mode) }
            if filter == .archive { modeChip(.archive) }
            Spacer(minLength: 0)
            FilterButton(setup: setup, compact: true)
            KMenu("Mais opções") {
                [KItem("Arquivo", symbol: "archivebox", checked: filter == .archive) {
                    filter = filter == .archive ? .open : .archive
                }]
            } label: {
                Image(systemName: "ellipsis")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(TLColor.text)
                    .frame(width: 40, height: 36)
                    .background(TLColor.card2, in: Capsule())
                    .overlay(Capsule().strokeBorder(TLColor.line))
            }
        }
        #else
        HStack(spacing: 8) {
            PillSegments("Filtro", selection: $filter, options: Filter.allCases, expands: false) { $0.rawValue }
            Spacer(minLength: 0)
            FilterButton(setup: setup)
        }
        #endif
    }

    private func modeChip(_ mode: Filter) -> some View {
        let selected = filter == mode
        return Button { filter = mode } label: {
            Text(mode.rawValue)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(TLColor.text)
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(selected ? TLColor.accentSoft : TLColor.card2, in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? TLColor.edge : TLColor.line))
                .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func card(_ list: [TaskItem]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { index, task in
                if index > 0 { Hairline() }
                row(task)
            }
        }
        // a cor da tarefa não pode vazar dos cantos do cartão
        .clipShape(RoundedRectangle(cornerRadius: TLShape.card, style: .continuous))
        .glass()
    }

    /// "10:15" quando é hoje; senão o prazo, ou o dia marcado.
    private func when(_ task: TaskItem) -> String? {
        let scheduled = task.scheduledAt.map { Day(date: $0) }
        if let start = task.scheduledAt, scheduled == host.today { return MonthText.time(start) }
        if let due = task.dueDate { return "prazo " + Self.dayMonth(due) }
        return scheduled.map { "marcada " + Self.dayMonth($0) }
    }

    private static func dayMonth(_ day: Day) -> String {
        day.value.suffix(5).split(separator: "-").reversed().joined(separator: "/")
    }

    private func row(_ task: TaskItem) -> some View {
        let owner = host.snapshot.project(task.projectID)
        let time = when(task)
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
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            if let owner {
                                Circle().fill(TLColor.project(owner.color)).frame(width: 8, height: 8)
                                Text(owner.name)
                            }
                            if let time { Text(owner == nil ? time : "· " + time) }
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

extension StudioModel {
    /// O número de "coisas que pedem você": o mesmo no Início e no selo da barra.
    public func attentionCount(_ snapshot: Snapshot) -> Int {
        let open = snapshot.liveTasks.filter(\.isOpen)
        return proposals.count + docs.filter { $0.folder == .outputs }.count + snapshot.pendingProposals.count
            + open.filter { $0.agentState == .awaitingOK }.count + open.filter { $0.blocker != nil }.count
    }
}
#endif
