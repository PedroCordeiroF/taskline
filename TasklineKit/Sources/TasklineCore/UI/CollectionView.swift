#if canImport(SwiftUI)
import SwiftUI

/// Visões de uma coleção (pasta ou projeto).
public enum CollectionLens: String, CaseIterable, Sendable {
    case list = "Lista", board = "Tarefas", table = "Tabela", graph = "Grafo"
}

public struct CollectionView<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let folder: String
    private let trailing: CGFloat
    @State private var prefs = CollectionPrefs()
    @State private var filtering = false
    @AppStorage("aelira.projectTasksAsList") private var asList = false

    public init(studio: StudioModel, host: Host, folder: String, trailing: CGFloat = 0) {
        self.studio = studio
        self.host = host
        self.folder = folder
        self.trailing = trailing
    }

    private var docs: [StudioDoc] { StudioCollection.docs(in: folder, studio.docs) }

    private var project: Project? {
        studio.project(folder: folder.split(separator: "/").prefix(2).joined(separator: "/"))?.project
    }

    private var tasks: [TaskItem] {
        StudioCollection.tasks(of: docs, folder: folder, projects: studio.projects, tasks: host.snapshot.liveTasks,
                               folderProject: project)
    }

    private var title: String {
        StudioFolder(rawValue: folder)?.title ?? studio.folderTitle(folder)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                #if os(macOS)
                Breadcrumb(studio: studio, path: folder, includesLast: false)
                #endif
                Text(title).screenTitle()
                Text("\(docs.count) \(docs.count == 1 ? "arquivo" : "arquivos") · \(tasks.count) \(tasks.count == 1 ? "tarefa" : "tarefas")").font(.callout).foregroundStyle(TLColor.muted)
                FavoriteStrip(studio: studio, docs: docs.filter(\.isFavorite), color: project?.color)
                controls
                if prefs.count > 0 { filterChips }
                content
                linkedNotes
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(20)
            .padding(.trailing, trailing)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(TLColor.text)
        .onAppear { restore() }
        .onChange(of: folder) { _, _ in restore() }
        .onChange(of: prefs) { _, value in studio.setPrefs(value, folder) }
        .onChange(of: studio.collectionLens) { _, lens in prefs.view = lens.rawValue }
    }

    /// Cada projeto volta na visão em que foi deixado.
    private func restore() {
        let saved = studio.prefs(folder)
        prefs = saved
        if let tag = SmokeHarness.string("smokeFilter") { prefs.filters = [.tag: [tag]] }
        if let lens = saved.view.flatMap(CollectionLens.init(rawValue:)) { studio.collectionLens = lens }
    }

    private var shownDocs: [StudioDoc] { docs.filter { prefs.matches(ItemFacts($0)) } }
    private var shownTasks: [TaskItem] { tasks.filter { prefs.matches(ItemFacts($0)) } }
    private var facts: [ItemFacts] { docs.map(ItemFacts.init) + tasks.map(ItemFacts.init) }

    /// Uma linha: visões à esquerda; filtro, grupo e formato à direita.
    private var controls: some View {
        #if os(iOS)
        HStack(spacing: 8) {
            KMenu("Visão") {
                CollectionLens.allCases.map { lens in
                    KItem(lens.rawValue, checked: lens == studio.collectionLens) { studio.collectionLens = lens }
                } + (studio.collectionLens == .board
                     ? [KItem("Ver como board", id: "board", checked: !asList) { asList = false },
                        KItem("Ver como lista", id: "lista", checked: asList) { asList = true }] : [])
            } label: { ControlPill(text: studio.collectionLens.rawValue) }
            Spacer(minLength: 0)
            Button { filtering = true } label: {
                ControlPill(text: prefs.count > 0 ? "Filtrar e agrupar · \(prefs.count)" : "Filtrar e agrupar",
                            symbol: "line.3.horizontal.decrease", active: prefs.count > 0, chevron: false)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $filtering) {
                FilterPanel(prefs: $prefs, facts: facts, grouping: true)
                    .padding(.top, 16)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(TLColor.card)
            }
        }
        #else
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { lensPicker; Spacer(minLength: 12); tools }
            VStack(alignment: .leading, spacing: 8) { lensPicker; HStack(spacing: 8) { tools } }
        }
        #endif
    }

    private var lensPicker: some View {
        PillSegments("Visão", selection: $studio.collectionLens, options: CollectionLens.allCases) { $0.rawValue }
    }

    @ViewBuilder private var tools: some View {
        Button { filtering.toggle() } label: {
            ControlPill(text: prefs.count > 0 ? "Filtrar · \(prefs.count)" : "Filtrar",
                        symbol: "line.3.horizontal.decrease", active: prefs.count > 0, chevron: false)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $filtering) {
            FilterPanel(prefs: $prefs, facts: facts).frame(width: 320, height: 380).background(TLColor.card)
        }
        KMenu("Agrupar") {
            GroupField.allCases.map { field in
                KItem(field.rawValue, checked: field == prefs.group) { prefs.group = field; prefs.collapsed = [] }
            }
        } label: {
            ControlPill(text: prefs.group == .none ? "Agrupar" : prefs.group.rawValue, symbol: "rectangle.grid.1x2",
                        active: prefs.group != .none)
        }
        .fixedSize()
        if studio.collectionLens == .board {
            KMenu("Formato") {
                [KItem("Board", checked: !asList) { asList = false }, KItem("Lista", checked: asList) { asList = true }]
            } label: { ControlPill(text: asList ? "Lista" : "Board") }
            .fixedSize()
        }
    }

    private var filterChips: some View {
        TLChipFlow(spacing: 8) {
            ForEach(FilterField.allCases, id: \.self) { field in
                ForEach((prefs.filters[field] ?? []).sorted(), id: \.self) { value in
                    Button { prefs.toggle(field, value) } label: {
                        ControlPill(text: "\(field.rawValue): \(value)", symbol: "xmark", active: true, chevron: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remover filtro \(field.rawValue): \(value)")
                }
            }
            Button("Limpar") { prefs.filters = [:] }
                .buttonStyle(.plain)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(TLColor.muted)
                .padding(.vertical, 6)
        }
    }

    private var linked: [StudioDoc] {
        let parts = folder.split(separator: "/")
        guard parts.count == 2, parts[0] == "projects", studio.collectionLens != .graph else { return [] }
        return StudioCollection.linked(to: folder, project: project?.name ?? title, studio.docs)
    }

    @ViewBuilder private var linkedNotes: some View {
        if !linked.isEmpty {
            Text("Notas linkadas").font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(linked) { doc in
                    Button { studio.open(doc.id) } label: { row(doc) }
                        .buttonStyle(.plain)
                    if doc.id != linked.last?.id { Divider() }
                }
            }
            .padding(.horizontal, 12)
            .glass()
        }
    }

    @ViewBuilder private var content: some View {
        switch studio.collectionLens {
        case .list:
            if shownDocs.isEmpty {
                empty(docs.isEmpty ? "Nenhum arquivo aqui ainda." : "Nenhum arquivo passa no filtro.")
            } else {
                grouped(shownDocs, facts: ItemFacts.init) { list($0) }
            }
        case .table:
            if shownDocs.isEmpty {
                empty(docs.isEmpty ? "Nenhum arquivo aqui ainda." : "Nenhum arquivo passa no filtro.")
            } else {
                grouped(shownDocs, facts: ItemFacts.init) { DocTable(studio: studio, docs: $0) }
            }
        case .board:
            ProjectTasks(studio: studio, host: host, tasks: shownTasks, project: project, notes: shownDocs,
                         prefs: $prefs)
        case .graph:
            GraphCanvas(studio: studio, host: host, only: Set(docs.map(\.id) + tasks.map { StudioGraph.taskID($0.id) }))
                .frame(height: 460)
                .glass()
        }
    }

    private func list(_ docs: [StudioDoc]) -> some View {
        VStack(spacing: 0) {
            ForEach(docs) { doc in
                DocRow(studio: studio, doc: doc)
                if doc.id != docs.last?.id { Divider() }
            }
        }
        .padding(.horizontal, 12)
        .glass()
    }

    @ViewBuilder private func grouped<Item, Content: View>(_ items: [Item], facts: @escaping (Item) -> ItemFacts,
                                                          @ViewBuilder content: @escaping ([Item]) -> Content) -> some View {
        if prefs.group == .none {
            content(items)
        } else {
            ForEach(prefs.sections(items, facts: facts), id: \.title) { section in
                let closed = prefs.collapsed.contains(section.title)
                GroupHeader(title: section.title, count: section.items.count, collapsed: closed) {
                    if closed { prefs.collapsed.remove(section.title) } else { prefs.collapsed.insert(section.title) }
                }
                if !closed { content(section.items) }
            }
        }
    }

    private func row(_ doc: StudioDoc) -> some View {
        HStack(spacing: 10) {
            Image(systemName: doc.kind.symbol).foregroundStyle(TLColor.accentText).frame(width: 20)
            Text(doc.title).font(.callout.weight(.medium)).lineLimit(2)
            Spacer(minLength: 8)
            if doc.isPrivate { Chip("Só você", symbol: "lock") }
            Text(doc.kind.title).font(.caption).foregroundStyle(TLColor.muted)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(TLColor.muted).padding(.vertical, 12)
    }
}
/// Aba Tarefas do projeto: quadro ou lista, criação na hora e as notas ao lado do trabalho.
struct ProjectTasks<Host: StudioHost>: View {
    @ObservedObject var studio: StudioModel
    @ObservedObject var host: Host
    let tasks: [TaskItem]
    let project: Project?
    let notes: [StudioDoc]
    @Binding var prefs: CollectionPrefs
    @AppStorage("aelira.projectTasksAsList") private var asList = false
    @State private var title = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let project {
                HStack(spacing: 8) {
                    TextField("Nova tarefa em \(project.name)", text: $title)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 12)
                        .frame(height: KMetrics.control)
                        .background(TLColor.card2, in: Capsule())
                        .onSubmit { add(to: project) }
                    Button("Adicionar") { add(to: project) }
                        .buttonStyle(AeliraButtonStyle())
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if tasks.isEmpty {
                Text(prefs.count > 0 ? "Nenhuma tarefa passa no filtro." : "Nenhuma tarefa aqui ainda.")
                    .font(.callout).foregroundStyle(TLColor.muted).padding(.vertical, 12)
            } else if prefs.group != .none, prefs.group != .status || asList {
                ForEach(prefs.sections(tasks, facts: ItemFacts.init), id: \.title) { section in
                    let closed = prefs.collapsed.contains(section.title)
                    GroupHeader(title: section.title, count: section.items.count, collapsed: closed) {
                        if closed { prefs.collapsed.remove(section.title) } else { prefs.collapsed.insert(section.title) }
                    }
                    if !closed { TaskTable(host: host, tasks: section.items) }
                }
            } else if asList {
                TaskTable(host: host, tasks: tasks)
            } else {
                TaskBoard(host: host, tasks: tasks)
            }
            if !notes.isEmpty {
                Text("Notas do projeto").font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(notes) { doc in
                        Button { studio.open(doc.id) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: doc.kind.symbol).foregroundStyle(TLColor.accentText).frame(width: 20)
                                Text(doc.title).font(.callout).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if doc.id != notes.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, 12)
                .glass()
            }
        }
    }

    private func add(to project: Project) {
        let text = title.trimmingCharacters(in: .whitespaces)
        var task = TaskItem(title: text, projectID: project.id)
        task.assignee = Assignee.me
        guard !text.isEmpty, let mutation = Mutation.add(.tasks, task) else { return }
        host.perform([mutation])
        title = ""
    }
}
#endif
