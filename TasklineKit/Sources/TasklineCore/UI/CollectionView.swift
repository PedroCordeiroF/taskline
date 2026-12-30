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
                PillSegments("Visão", selection: $studio.collectionLens, options: CollectionLens.allCases) { $0.rawValue }
                content
                linkedNotes
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(20)
            .padding(.trailing, trailing)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(TLColor.text)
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
            if docs.isEmpty {
                empty("Nenhum arquivo aqui ainda.")
            } else {
                VStack(spacing: 0) {
                    ForEach(docs) { doc in
                        Button { studio.open(doc.id) } label: { row(doc) }
                            .buttonStyle(.plain)
                        if doc.id != docs.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, 12)
                .glass()
            }
        case .table:
            if docs.isEmpty { empty("Nenhum arquivo aqui ainda.") } else { DocTable(studio: studio, docs: docs) }
        case .board:
            ProjectTasks(studio: studio, host: host, tasks: tasks, project: project, notes: docs)
        case .graph:
            GraphCanvas(studio: studio, host: host, only: Set(docs.map(\.id) + tasks.map { StudioGraph.taskID($0.id) }))
                .frame(height: 460)
                .glass()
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
    @AppStorage("aelira.projectTasksAsList") private var asList = false
    @State private var title = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                PillSegments("Formato", selection: $asList, options: [false, true]) { $0 ? "Lista" : "Board" }
                Spacer(minLength: 0)
            }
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
                Text("Nenhuma tarefa aqui ainda.").font(.callout).foregroundStyle(TLColor.muted).padding(.vertical, 12)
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
        guard !text.isEmpty, let mutation = Mutation.add(.tasks, TaskItem(title: text, projectID: project.id)) else { return }
        host.perform([mutation])
        title = ""
    }
}
#endif
