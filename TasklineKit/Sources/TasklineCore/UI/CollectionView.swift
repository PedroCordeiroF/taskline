#if canImport(SwiftUI)
import SwiftUI

/// Visões de uma coleção (pasta ou projeto).
public enum CollectionLens: String, CaseIterable, Sendable {
    case list = "Lista", board = "Tarefas", table = "Tabela", graph = "Grafo"
    /// A lente "Grafo" é só do Mac.
    static var available: [CollectionLens] { allCases.filter { $0 != .graph || StudioModel.hasMap } }
}

public struct CollectionView<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let folder: String
    private let trailing: CGFloat
    @State private var prefs = CollectionPrefs()
    @AppStorage("aelira.projectTasksAsList") private var asList = false

    public init(studio: StudioModel, host: Host, folder: String, trailing: CGFloat = 0) {
        self.studio = studio
        self.host = host
        self.folder = folder
        self.trailing = trailing
    }

    private var project: Project? {
        studio.project(folder: folder.split(separator: "/").prefix(2).joined(separator: "/"))?.project
    }

    /// O que a pasta tem, lido uma vez por desenho. Antes cada trecho da tela relia as notas por conta própria.
    private struct Contents {
        var docs: [StudioDoc]
        var tasks: [TaskItem]
        var facts: [ItemFacts]
        var shownDocs: [StudioDoc]
        var shownTasks: [TaskItem]
    }

    private var contents: Contents {
        let docs = StudioCollection.docs(in: folder, studio.docs)
        let tasks = StudioCollection.tasks(of: docs, folder: folder, projects: studio.projects,
                                           tasks: host.snapshot.liveTasks, folderProject: project)
        let docFacts = docs.map { ItemFacts($0) }, taskFacts = tasks.map { ItemFacts($0) }
        return Contents(docs: docs, tasks: tasks, facts: docFacts + taskFacts,
                        shownDocs: zip(docs, docFacts).filter { prefs.matches($0.1) }.map(\.0),
                        shownTasks: zip(tasks, taskFacts).filter { prefs.matches($0.1) }.map(\.0))
    }

    private var title: String {
        StudioFolder(rawValue: folder)?.title ?? studio.folderTitle(folder)
    }

    public var body: some View {
        let contents = self.contents
        let docs = contents.docs, tasks = contents.tasks, filtering = self.filtering(contents)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                #if os(macOS)
                Breadcrumb(studio: studio, path: folder, includesLast: false)
                #endif
                Text(title).screenTitle()
                Text("\(docs.count) \(docs.count == 1 ? "arquivo" : "arquivos") · \(tasks.count) \(tasks.count == 1 ? "tarefa" : "tarefas")").font(.callout).foregroundStyle(TLColor.muted)
                if project != nil || docs.contains(where: \.isFavorite) {
                    FavoriteSection(studio: studio, docs: docs.filter(\.isFavorite), color: project?.color)
                        .padding(.vertical, 10)
                }
                controls(filtering)
                FilterChips(setup: filtering)
                content(contents)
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
        if let lens = saved.view.flatMap(CollectionLens.init(rawValue:)) {
            studio.collectionLens = CollectionLens.available.contains(lens) ? lens : .list
        }
    }

    private func filtering(_ contents: Contents) -> FilterSetup {
        FilterSetup(filter: $prefs.filter, facts: contents.facts,
                    shown: contents.shownTasks.count + contents.shownDocs.count, noun: "itens")
    }

    /// Uma linha: visões à esquerda; filtro, grupo e formato à direita.
    private func controls(_ filtering: FilterSetup) -> some View {
        #if os(iOS)
        return TLChipFlow(spacing: 8) {
            KMenu("Visão") {
                CollectionLens.available.map { lens in
                    KItem(lens.rawValue, checked: lens == studio.collectionLens) { studio.collectionLens = lens }
                } + (studio.collectionLens == .board
                     ? [KItem("Ver como board", id: "board", checked: !asList, separated: true) { asList = false },
                        KItem("Ver como lista", id: "lista", checked: asList) { asList = true }] : [])
            } label: { KCapsule(studio.collectionLens.rawValue) }
            groupMenu
            FilterButton(setup: filtering)
        }
        #else
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { lensPicker; Spacer(minLength: 12); tools(filtering) }
            VStack(alignment: .leading, spacing: 8) { lensPicker; HStack(spacing: 8) { tools(filtering) } }
        }
        #endif
    }

    private var groupMenu: some View {
        KMenu("Agrupar") {
            GroupField.allCases.map { field in
                KItem(field.rawValue, checked: field == prefs.group) { prefs.group = field; prefs.collapsed = [] }
            }
        } label: {
            KCapsule(prefs.group == .none ? "Agrupar" : prefs.group.rawValue, symbol: "rectangle.grid.1x2")
        }
        .fixedSize()
    }

    private var lensPicker: some View {
        PillSegments("Visão", selection: $studio.collectionLens, options: CollectionLens.available) { $0.rawValue }
    }

    @ViewBuilder private func tools(_ filtering: FilterSetup) -> some View {
        FilterButton(setup: filtering)
        groupMenu
        if studio.collectionLens == .board {
            KDropdown("Formato", selection: $asList, options: [KOption(false, "Board"), KOption(true, "Lista")])
        }
    }

    private var linked: [StudioDoc] {
        let parts = folder.split(separator: "/")
        guard parts.count == 2, parts[0] == "projects", studio.collectionLens != .graph else { return [] }
        return studio.linked(to: folder, project: project?.name ?? title)
    }

    @ViewBuilder private var linkedNotes: some View {
        let linked = self.linked
        if !linked.isEmpty {
            Text("Notas linkadas").font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
            let last = linked.last?.id
            LazyVStack(spacing: 0) {
                ForEach(linked) { doc in
                    Button { studio.open(doc.id) } label: { row(doc) }
                        .buttonStyle(.plain)
                    if doc.id != last { Divider() }
                }
            }
            .padding(.horizontal, 12)
            .glass()
        }
    }

    @ViewBuilder private func content(_ contents: Contents) -> some View {
        let shownDocs = contents.shownDocs
        switch studio.collectionLens {
        case .list:
            if shownDocs.isEmpty {
                noDocs(contents.docs.isEmpty)
            } else {
                grouped(shownDocs, facts: { ItemFacts($0) }) { list($0) }
            }
        case .table:
            if shownDocs.isEmpty {
                noDocs(contents.docs.isEmpty)
            } else {
                grouped(shownDocs, facts: { ItemFacts($0) }) { DocTable(studio: studio, docs: $0) }
            }
        case .board:
            ProjectTasks(studio: studio, host: host, tasks: contents.shownTasks, project: project, notes: shownDocs,
                         prefs: $prefs)
        case .graph:
            GraphCanvas(studio: studio, host: host, only: Set(contents.docs.map(\.id) + contents.tasks.map { StudioGraph.taskID($0.id) }))
                .frame(height: 460)
                .glass()
        }
    }

    private func list(_ docs: [StudioDoc]) -> some View {
        let last = docs.last?.id
        return LazyVStack(spacing: 0) {
            ForEach(docs) { doc in
                DocRow(studio: studio, doc: doc)
                if doc.id != last { Divider() }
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

    @ViewBuilder private func noDocs(_ empty: Bool) -> some View {
        if empty {
            Text("Nenhum arquivo aqui ainda.").font(.callout).foregroundStyle(TLColor.muted).padding(.vertical, 12)
        } else {
            FilterEmpty(text: "Nenhum arquivo com esses filtros.") { prefs.filter.clear() }
        }
    }
}
/// Aba Tarefas do projeto: quadro ou lista, criação na hora e as notas ao lado do trabalho.
struct ProjectTasks<Host: StudioHost>: View {
    var themed = Themed()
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
                if prefs.count > 0 {
                    FilterEmpty { prefs.filter.clear() }
                } else {
                    Text("Nenhuma tarefa aqui ainda.").font(.callout).foregroundStyle(TLColor.muted).padding(.vertical, 12)
                }
            } else if prefs.group != .none, prefs.group != .status || asList {
                ForEach(prefs.sections(tasks, facts: { ItemFacts($0) }), id: \.title) { section in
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
                LazyVStack(spacing: 0) {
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
