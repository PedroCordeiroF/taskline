#if canImport(SwiftUI)
import SwiftUI

/// Revisão de uma mudança da IA: vermelho sai, verde entra.
struct ReviewView: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let proposal: Proposal
    @State private var adjusting = false
    @State private var draft = ""

    private var when: String {
        Calendar.current.isDateInToday(proposal.created)
            ? proposal.created.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "pt_BR")))
            : proposal.created.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "pt_BR")))
    }

    var body: some View {
        let current = studio.vault.source(proposal.target)
        let conflict = proposal.conflicts(with: current)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Chip(proposal.author, symbol: "sparkles", color: TLColor.ai)
                    Text(when).font(.caption).foregroundStyle(TLColor.muted)
                    Spacer(minLength: 0)
                }
                Text(proposal.reason).font(.callout).foregroundStyle(TLColor.text)
                if conflict {
                    Label("Você mexeu neste texto depois da IA. Aceitar troca pela versão dela (a sua fica no histórico).",
                          systemImage: "exclamationmark.triangle")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(TLColor.warn)
                }
            }
            .padding(14)
            Hairline()
            if adjusting {
                TextEditor(text: $draft).font(.body).scrollContentBackground(.hidden).frame(minHeight: 220).padding(10)
            } else {
                DiffView(old: Frontmatter.parse(current ?? "").1, new: Frontmatter.parse(proposal.proposed).1,
                         empty: "O texto não muda; só as propriedades da nota.")
            }
            Hairline()
            actions(conflict).padding(12)
        }
        .glass()
    }

    private func actions(_ conflict: Bool) -> some View {
        HStack(spacing: 8) {
            Button(conflict ? "Aceitar mesmo assim" : "Aceitar") {
                studio.accept(proposal, edited: adjusting ? draft : nil, force: conflict)
            }
            .buttonStyle(AeliraButtonStyle(filled: true))
            #if os(macOS)
            Button(adjusting ? "Ver diferenças" : "Ajustar") { adjust() }.buttonStyle(AeliraButtonStyle())
            Spacer(minLength: 8)
            Button("Descartar") { studio.discard(proposal) }.buttonStyle(AeliraButtonStyle())
            #else
            Spacer(minLength: 8)
            KMenu("Mais ações da sugestão") {
                [KItem(adjusting ? "Ver diferenças" : "Ajustar") { adjust() },
                 KItem("Descartar", destructive: true) { studio.discard(proposal) }]
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }
            #endif
        }
    }

    private func adjust() {
        if !adjusting, draft.isEmpty { draft = proposal.proposed }
        adjusting.toggle()
    }
}

/// Só o que mudou, em fonte de leitura, com faixas de ponta a ponta.
struct DiffView: View {
    var themed = Themed()
    let old: String
    let new: String
    var empty = "Sem diferenças."

    /// A linha sem as marcas do Markdown.
    private func readable(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespaces)
        for (mark, shown) in [("- [ ] ", "☐ "), ("- [x] ", "☑ "), ("- [X] ", "☑ "), ("- ", "• "), ("* ", "• "), ("> ", "")]
        where text.hasPrefix(mark) {
            text = shown + text.dropFirst(mark.count)
            break
        }
        if text.hasPrefix("#") { text = String(text.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces) }
        return Markdown.plain(text).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
    }

    var body: some View {
        let lines = Diff.lines(old, new)
        let shown = lines.filter { $0.kind != .same && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        VStack(alignment: .leading, spacing: 0) {
            if shown.isEmpty { Text(old == new && empty != "Sem diferenças." ? empty : "Sem diferenças.").foregroundStyle(TLColor.muted).padding(14) }
            ForEach(shown) { line in
                let added = line.kind == .added
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(added ? "+" : "−").font(.body.weight(.bold)).foregroundStyle(added ? TLColor.ok : TLColor.bad)
                    Text(readable(line.text))
                        .font(.body)
                        .strikethrough(!added, color: TLColor.bad.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background((added ? TLColor.ok : TLColor.bad).opacity(0.14))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel((added ? "Entra: " : "Sai: ") + readable(line.text))
            }
        }
    }
}

/// Rascunho de IA: nada entra sozinho no resto.
struct OutputActions: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let doc: StudioDoc

    var body: some View {
        let targets = studio.docs.filter { $0.folder == .projects || $0.folder == .skills }
        VStack(alignment: .leading, spacing: 8) {
            Label("Rascunho de \(doc.author). Só vale quando você aceitar.", systemImage: "sparkles")
                .font(.callout.weight(.semibold))
                .foregroundStyle(TLColor.ai)
            HStack {
                Button("Aceitar") { studio.keep(doc) }.buttonStyle(AeliraButtonStyle(filled: true))
                KMenu("Sugerir incluir em…") {
                    targets.map { target in KItem(target.title, id: target.id) { studio.suggest(doc, into: target) } }
                } label: {
                    KCapsule("Sugerir incluir em…")
                }
                .fixedSize()
                Button("Descartar") { try? studio.remove(doc) }.buttonStyle(AeliraButtonStyle())
            }
        }
        .padding(14)
        .glass()
    }
}

/// Ligações de uma nota: o que ela cita e quem a cita, e o envio ao agente.
struct ConnectionsList<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    @ObservedObject var host: Host
    let id: String
    @State private var sending = false

    var body: some View {
        let links = studio.graph(tasks: host.snapshot.tasks).connections(of: id)
        let tasks = Dictionary(host.snapshot.tasks.map { (StudioGraph.taskID($0.id), $0) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 8) {
            Text("Ligações").font(.headline)
            if links.cites.isEmpty, links.citedBy.isEmpty {
                Text("Nada ainda. Escreva [[nome]] para ligar.").font(.caption).foregroundStyle(TLColor.muted)
            }
            ConnectionRows(title: "Cita", rows: links.cites.map { row($0, tasks) })
            ConnectionRows(title: "Citada por", rows: links.citedBy.map { row($0, tasks) })
            if let doc = studio.doc(id), !doc.isPrivate {
                Button { sending = true } label: { Label("Enviar ao agente", systemImage: "sparkles") }
                    .buttonStyle(AeliraButtonStyle())
                    .sheet(isPresented: $sending) {
                        SendSheet(studio: studio, subject: doc.id, title: doc.title, project: doc.project,
                                  linked: Markdown.links(doc.body) + doc.uses.map(\.title))
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ node: GraphNode, _ tasks: [String: TaskItem]) -> ConnectionRow {
        if let task = tasks[node.id] {
            return ConnectionRow(id: node.id, title: node.title, detail: ConnectionRow.detail(task),
                                 symbol: task.status == .done ? "checkmark.circle.fill" : "circle") { host.showTask(task.id) }
        }
        let doc = studio.doc(node.id)
        let kind = doc?.kind == .skill ? "Skill" : doc?.kind == .knowledge ? "Conhecimento" : "Nota"
        return ConnectionRow(id: node.id, title: node.title, detail: [kind, node.project].compactMap { $0 }.joined(separator: " · "),
                             symbol: node.isPrivate ? "lock" : node.kind.symbol) { studio.open(node.id) }
    }
}

/// Uma linha das ligações.
struct ConnectionRow: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let open: @MainActor () -> Void

    static func detail(_ task: TaskItem) -> String {
        if task.status == .done { return "Tarefa · feita" }
        if task.blocker != nil { return "Tarefa · bloqueada" }
        guard let due = task.dueDate else { return "Tarefa" }
        let format = Date.FormatStyle.dateTime.day(.twoDigits).month(.twoDigits).locale(Locale(identifier: "pt_BR"))
        return "Tarefa · prazo " + due.date(minute: 720).formatted(format)
    }
}

/// "Cita · 2" e o cartão com as linhas.
struct ConnectionRows: View {
    var themed = Themed()
    let title: String
    let rows: [ConnectionRow]

    var body: some View {
        if !rows.isEmpty {
            Text("\(title) · \(rows.count)").font(.caption.weight(.bold)).foregroundStyle(TLColor.muted).padding(.top, 4)
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Hairline() }
                    Button { row.open() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: row.symbol).foregroundStyle(TLColor.accentText).frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title).font(.callout.weight(.semibold)).foregroundStyle(TLColor.text)
                                Text(row.detail).font(.caption).foregroundStyle(TLColor.muted)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(TLColor.faint)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(TLColor.line))
        }
    }
}

extension GraphNode.Kind {
    var symbol: String {
        switch self {
        case .doc: return "doc.text"
        case .knowledge: return "book"
        case .skill: return "bolt"
        case .task: return "checkmark.circle"
        case .project: return "folder.fill"
        }
    }
    var title: String {
        switch self {
        case .doc: return "Notas"
        case .knowledge: return "Conhecimento"
        case .skill: return "Skills"
        case .task: return "Tarefas"
        case .project: return "Projetos"
        }
    }
    var color: Color {
        switch self {
        case .doc: return TLColor.accentText
        case .knowledge: return TLColor.info
        case .skill: return TLColor.ai
        case .task: return TLColor.ok
        case .project: return TLColor.warn
        }
    }
}

/// O que vai e o que fica de fora, antes de enviar.
struct PackList: View {
    var themed = Themed()
    let pack: ContextPack

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Vai junto").font(.caption.weight(.bold)).foregroundStyle(TLColor.ok)
            if pack.included.isEmpty { Text("Só o próprio item").font(.caption).foregroundStyle(TLColor.muted) }
            ForEach(pack.included) { row($0, "checkmark.circle", TLColor.ok) }
            Text("Fica de fora").font(.caption.weight(.bold)).foregroundStyle(TLColor.bad).padding(.top, 4)
            ForEach(pack.excluded) { row($0, "nosign", TLColor.bad) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ item: ContextPack.Item, _ symbol: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading) {
                Text(item.title).font(.callout)
                Text(item.reason).font(.caption2).foregroundStyle(TLColor.muted)
            }
        }
    }
}

public struct SendSheet: View {
    var themed = Themed()
    @ObservedObject private var studio: StudioModel
    @Environment(\.dismiss) private var dismiss
    @State private var request = ""
    private let subject: String
    private let title: String
    private let project: String?
    private let linked: [String]

    public init(studio: StudioModel, subject: String, title: String, project: String?, linked: [String] = []) {
        self.studio = studio
        self.subject = subject
        self.title = title
        self.project = project
        self.linked = linked
    }

    public var body: some View {
        let pack = ContextPack(subject: subject, project: project, linked: linked, docs: studio.docs)
        VStack(alignment: .leading, spacing: 12) {
            Text("Enviar ao agente").font(.title2.weight(.bold))
            Text(title).font(.callout).foregroundStyle(TLColor.muted)
            TextField("O que o agente deve fazer?", text: $request).textFieldStyle(.roundedBorder)
            ScrollView { PackList(pack: pack) }
            Text("Simulado nesta versão: o pedido fica salvo na caixa de saída do Estúdio.")
                .font(.caption).foregroundStyle(TLColor.muted)
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }.buttonStyle(AeliraButtonStyle())
                Button("Enviar") {
                    studio.send(subject: subject, request: request.isEmpty ? title : request, pack: pack)
                    dismiss()
                }
                .buttonStyle(AeliraButtonStyle(filled: true))
            }
        }
        .foregroundStyle(TLColor.text)
        .padding(20)
        #if os(macOS)
        .frame(width: 420, height: 520)
        #endif
        .background(TLColor.bg)
    }
}

/// Versões anteriores de um arquivo.
struct HistorySheet: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let path: String
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Vault.Version?

    var body: some View {
        let versions = studio.vault.history(path)
        VStack(alignment: .leading, spacing: 10) {
            Text("Versões anteriores").font(.title2.weight(.bold))
            if versions.isEmpty { Text("Ainda não há versões guardadas.").foregroundStyle(TLColor.muted) }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(versions) { version in
                        Button(version.date.formatted(date: .abbreviated, time: .shortened)) { selected = version }
                            .buttonStyle(AeliraButtonStyle(filled: selected == version))
                        if selected == version, let text = studio.vault.versionText(path, version) {
                            DiffView(old: studio.vault.source(path) ?? "", new: text)
                            Button("Voltar para esta") {
                                try? studio.vault.restore(path, version)
                                studio.reload()
                                dismiss()
                            }
                            .buttonStyle(AeliraButtonStyle(filled: true))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Fechar") { dismiss() }.buttonStyle(AeliraButtonStyle())
        }
        .foregroundStyle(TLColor.text)
        .padding(20)
        #if os(macOS)
        .frame(width: 480, height: 480)
        #endif
        .background(TLColor.bg)
    }
}

/// Lente Tabela.
struct DocTable: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let docs: [StudioDoc]

    var body: some View {
        LazyVStack(spacing: 0) {
            row("Título", "Tipo", "Projeto", bold: true)
            ForEach(docs) { doc in
                Divider()
                Button { studio.open(doc.id) } label: { row(doc.title, doc.kind.title, doc.project ?? "-") }
                    .buttonStyle(.plain)
            }
        }
        .padding(12)
        .glass()
    }

    private func row(_ a: String, _ b: String, _ c: String, bold: Bool = false) -> some View {
        HStack {
            Text(a).frame(maxWidth: .infinity, alignment: .leading)
            Text(b).frame(width: 100, alignment: .leading)
            Text(c).frame(width: 90, alignment: .leading)
        }
        .font(bold ? .caption.weight(.bold) : .callout)
        .lineLimit(1)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// Lente Board.
struct TaskBoard<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject var host: Host
    let tasks: [TaskItem]

    var body: some View {
        let columns: [(String, [TaskItem])] = [
            ("A fazer", tasks.filter { $0.isOpen && $0.agentName == nil }),
            ("Com agente", tasks.filter { $0.isOpen && $0.agentName != nil && $0.agentState != .awaitingOK }),
            ("Aguardando OK", tasks.filter { $0.isOpen && $0.agentName != nil && $0.agentState == .awaitingOK }),
            (TaskStatus.done.title, tasks.filter { $0.status == .done }),
        ]
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(columns, id: \.0) { column in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(column.0) · \(column.1.count)").font(.caption.weight(.bold)).foregroundStyle(TLColor.muted)
                        ForEach(column.1) { task in
                            Button { host.showTask(task.id) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(task.title).font(.callout).multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    TaskMarks(task: task, today: host.today, wraps: true)
                                }
                                .padding(10).frame(width: 170, alignment: .leading)
                                .projectSurface(TLColor.project(host.snapshot.project(task.projectID)?.color), radius: 10,
                                                own: task.color)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(width: 180, alignment: .topLeading)
                    .padding(8)
                    .glass()
                }
            }
        }
    }
}

/// Selos das propriedades preenchidas: prioridade alta, prazo e bloqueio.
struct TaskMarks: View {
    var themed = Themed()
    let task: TaskItem
    let today: Day
    /// No cartão estreito do board os selos descem de linha em vez de cortar.
    var wraps = false

    var body: some View {
        if wraps {
            TLChipFlow(spacing: 4) { marks }
        } else {
            HStack(spacing: 4) { marks }
        }
    }

    @ViewBuilder private var marks: some View {
            if task.priority == .high { Chip("Alta", color: TLColor.bad) }
            if let who = task.assignee { Chip(Assignee.title(who), symbol: "person") }
            if let due = task.dueDate, task.isOpen {
                Chip(due < today ? "atrasada" : due == today ? "hoje" : due.value.suffix(5).split(separator: "-").reversed().joined(separator: "/"),
                     symbol: "calendar", color: due <= today ? TLColor.warn : TLColor.muted)
            }
            if task.blocker != nil { Chip("Bloqueada", color: TLColor.bad) }
    }
}

/// Bloco `/tabela`: as tarefas ligadas à nota.
struct TaskTable<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject var host: Host
    let tasks: [TaskItem]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(tasks) { task in
                Button { host.showTask(task.id) } label: {
                    HStack {
                        if let color = task.color { Circle().fill(TLColor.project(color)).frame(width: 9, height: 9) }
                        Text(task.title).font(.callout).frame(maxWidth: .infinity, alignment: .leading).lineLimit(2)
                        TaskMarks(task: task, today: host.today)
                        Text(task.status.title).font(.caption).foregroundStyle(TLColor.muted)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if task.id != tasks.last?.id { Divider() }
            }
        }
        .padding(.horizontal, 12)
        .glass()
    }

}
#endif
