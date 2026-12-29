#if canImport(SwiftUI)
import SwiftUI

/// Revisão de uma mudança da IA: vermelho sai, verde entra.
struct ReviewView: View {
    @ObservedObject var studio: StudioModel
    let proposal: Proposal
    @State private var adjusting = false
    @State private var draft = ""

    var body: some View {
        let current = studio.vault.source(proposal.target)
        let conflict = proposal.conflicts(with: current)
        VStack(alignment: .leading, spacing: 10) {
            Label("\(proposal.author) sugeriu uma mudança", systemImage: "sparkles").font(.headline).foregroundStyle(TLColor.ai)
            Text(proposal.reason).font(.callout).foregroundStyle(TLColor.muted)
            if conflict {
                Label("Você mexeu neste texto depois da IA. Aceitar troca pela versão dela (a sua fica no histórico).",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(TLColor.warn)
            }
            if adjusting {
                TextEditor(text: $draft).font(.system(.callout, design: .monospaced)).frame(minHeight: 220)
            } else {
                DiffView(old: current ?? "", new: proposal.proposed)
            }
            HStack {
                Button(conflict ? "Aceitar mesmo assim" : "Aceitar") {
                    studio.accept(proposal, edited: adjusting ? draft : nil, force: conflict)
                }
                .buttonStyle(AeliraButtonStyle(filled: true))
                Button(adjusting ? "Ver diferenças" : "Ajustar") {
                    if !adjusting, draft.isEmpty { draft = proposal.proposed }
                    adjusting.toggle()
                }
                .buttonStyle(AeliraButtonStyle())
                Button("Descartar") { studio.discard(proposal) }.buttonStyle(AeliraButtonStyle())
            }
        }
        .padding(14)
        .glass(14)
    }
}

struct DiffView: View {
    let old: String
    let new: String

    var body: some View {
        // só as linhas que mudaram e as vizinhas
        let lines = Diff.lines(old, new)
        let changed = lines.indices.filter { lines[$0].kind != .same }
        let shown = lines.indices.filter { i in changed.contains { abs($0 - i) <= 2 } }
        VStack(alignment: .leading, spacing: 1) {
            if shown.isEmpty { Text("Sem diferenças.").foregroundStyle(TLColor.muted) }
            ForEach(shown, id: \.self) { i in
                let line = lines[i]
                Text((line.kind == .added ? "+ " : line.kind == .removed ? "- " : "  ") + line.text)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
                    .background(line.kind == .added ? TLColor.ok.opacity(0.18) : line.kind == .removed ? TLColor.bad.opacity(0.18) : Color.clear)
            }
        }
    }
}

/// Rascunho de IA: nada entra sozinho no resto.
struct OutputActions: View {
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
                Menu("Sugerir incluir em…") {
                    ForEach(targets) { target in Button(target.title) { studio.suggest(doc, into: target) } }
                }
                .fixedSize()
                Button("Descartar") { try? studio.remove(doc) }.buttonStyle(AeliraButtonStyle())
            }
        }
        .padding(14)
        .glass(14)
    }
}

/// Propriedades do topo (frontmatter) em formulário limpo.
struct PropertiesEditor: View {
    @ObservedObject var studio: StudioModel
    let doc: StudioDoc
    @State private var kind = StudioKind.note
    @State private var project = ""
    @State private var scope = ""
    @State private var tags = ""
    @State private var rev = ""
    @State private var review = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PillSegments("Tipo", selection: $kind, options: [StudioKind.note, .knowledge, .skill]) { $0.title }
            field("Projeto", $project)
            field("Vale em (global ou projetos)", $scope)
            field("Tags", $tags)
            if kind != .note {
                field("Revisão", $rev)
                field("Rever em (AAAA-MM-DD)", $review)
            }
            HStack {
                Button("Salvar propriedades") { save() }.buttonStyle(AeliraButtonStyle(filled: true))
                Text(doc.id).font(.caption).foregroundStyle(TLColor.faint).textSelection(.enabled)
            }
        }
        .padding(12)
        .glass(12)
        .onAppear {
            kind = doc.kind
            project = doc.meta.text("project") ?? ""
            scope = doc.meta.list("scope").joined(separator: ", ")
            tags = doc.tags.joined(separator: ", ")
            rev = doc.meta.text("rev") ?? ""
            review = doc.meta.text("review") ?? ""
        }
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(title).font(.caption).foregroundStyle(TLColor.muted).frame(width: 130, alignment: .leading)
            TextField(title, text: text).textFieldStyle(.roundedBorder)
        }
    }

    private func save() {
        guard var changed = studio.doc(doc.id) else { return }
        func list(_ text: String) -> [String] {
            text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        func set(_ key: String, _ value: Frontmatter.Value?) { changed.meta[key] = value }
        set("type", .text(kind.rawValue))
        set("project", project.isEmpty ? nil : .text(project))
        set("scope", list(scope).isEmpty ? nil : .list(list(scope)))
        set("tags", list(tags).isEmpty ? nil : .list(list(tags)))
        set("rev", Int(rev).map { .text(String($0)) })
        set("review", review.count == 10 ? .text(review) : nil)
        studio.save(changed)
    }
}

/// Painel lateral: só ligações.
struct ConnectionsList<Host: StudioHost>: View {
    @ObservedObject var studio: StudioModel
    @ObservedObject var host: Host
    let id: String

    var body: some View {
        let graph = StudioGraph(docs: studio.docs, projects: host.snapshot.projects, tasks: host.snapshot.tasks)
        let out = graph.edges.filter { $0.from == id }.compactMap { graph.node($0.to) }
        let back = graph.edges.filter { $0.to == id }.compactMap { graph.node($0.from) }
        VStack(alignment: .leading, spacing: 8) {
            section("Aponta para", out)
            section("Citado por", back)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func section(_ title: String, _ nodes: [GraphNode]) -> some View {
        Text(title).font(.caption.weight(.bold)).foregroundStyle(TLColor.muted)
        if nodes.isEmpty { Text("Nada ainda").font(.caption).foregroundStyle(TLColor.faint) }
        ForEach(nodes) { node in
            Button { open(node) } label: {
                Label(node.title, systemImage: node.kind.symbol).font(.callout).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
        }
    }

    private func open(_ node: GraphNode) {
        if studio.doc(node.id) != nil {
            studio.open(node.id)
        } else if let task = host.snapshot.tasks.first(where: { StudioGraph.taskID($0.id) == node.id }) {
            host.showTask(task.id)
        } else {
            studio.graphSelection = node.id
            studio.graphMode = .pulse
            studio.section = .map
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
    @ObservedObject var studio: StudioModel
    let docs: [StudioDoc]

    var body: some View {
        VStack(spacing: 0) {
            row("Título", "Tipo", "Projeto", bold: true)
            ForEach(docs) { doc in
                Divider()
                Button { studio.open(doc.id) } label: { row(doc.title, doc.kind.title, doc.project ?? "-") }
                    .buttonStyle(.plain)
            }
        }
        .padding(12)
        .glass(12)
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
    @ObservedObject var host: Host
    let tasks: [TaskItem]

    var body: some View {
        let columns: [(String, [TaskItem])] = [
            ("A fazer", tasks.filter { $0.isOpen && $0.agentName == nil }),
            ("Com agente", tasks.filter { $0.isOpen && $0.agentName != nil && $0.agentState != .awaitingOK }),
            ("Aguardando OK", tasks.filter { $0.isOpen && $0.agentName != nil && $0.agentState == .awaitingOK }),
            ("Feito", tasks.filter { $0.status == .done }),
        ]
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(columns, id: \.0) { column in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(column.0) · \(column.1.count)").font(.caption.weight(.bold)).foregroundStyle(TLColor.muted)
                        ForEach(column.1) { task in
                            Button { host.showTask(task.id) } label: {
                                Text(task.title).font(.callout).multilineTextAlignment(.leading)
                                    .padding(10).frame(width: 170, alignment: .leading)
                                    .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(width: 180, alignment: .topLeading)
                    .padding(8)
                    .glass(12)
                }
            }
        }
    }
}
#endif
