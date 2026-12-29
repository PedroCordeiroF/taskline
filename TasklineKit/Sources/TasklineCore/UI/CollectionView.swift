#if canImport(SwiftUI)
import SwiftUI

/// Visões de uma coleção (pasta ou projeto).
public enum CollectionLens: String, CaseIterable, Sendable {
    case list = "Lista", table = "Tabela", board = "Board", graph = "Grafo"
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

    private var tasks: [TaskItem] {
        StudioCollection.tasks(of: docs, folder: folder, projects: studio.projects, tasks: host.snapshot.liveTasks,
                               folderProject: studio.project(folder: folder.split(separator: "/").prefix(2).joined(separator: "/"))?.project)
    }

    private var title: String {
        StudioFolder(rawValue: folder)?.title ?? studio.folderTitle(folder)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.largeTitle.weight(.heavy))
                Text("\(docs.count) arquivo(s) · \(tasks.count) tarefa(s)").font(.callout).foregroundStyle(TLColor.muted)
                PillSegments("Visão", selection: $studio.collectionLens, options: CollectionLens.allCases) { $0.rawValue }
                content
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(20)
            .padding(.trailing, trailing)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(TLColor.text)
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
                .glass(12)
            }
        case .table:
            if docs.isEmpty { empty("Nenhum arquivo aqui ainda.") } else { DocTable(studio: studio, docs: docs) }
        case .board:
            if tasks.isEmpty { empty("Nenhuma tarefa ligada a esta pasta.") } else { TaskBoard(host: host, tasks: tasks) }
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
            Text(doc.kind.title).font(.caption).foregroundStyle(TLColor.muted)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(TLColor.muted).padding(.vertical, 12)
    }
}
#endif
