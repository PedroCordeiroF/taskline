import SwiftUI
import TasklineCore

/// Detalhe em `.sheet`, com o mesmo visual do Mac (TaskDetailView).
struct DetailView: View {
    @EnvironmentObject private var model: AppModel
    let taskID: UUID

    var body: some View {
        TaskDetailView(stored: model.snapshot.task(taskID),
                       projects: model.snapshot.projects,
                       checklist: model.snapshot.checklist(of: taskID),
                       links: model.snapshot.links(of: taskID),
                       today: model.today,
                       notes: notes,
                       people: model.snapshot.liveTasks.compactMap(\.holder),
                       actions: actions) {
            EmptyView()
        }
    }

    private var notes: TaskNoteLinks {
        let model = model
        return TaskNoteLinks(docs: model.studio.docs, refs: model.studio.taskRefs[taskID] ?? [],
            citedBy: model.studio.notes(citing: taskID, tasks: model.snapshot.tasks), studio: model.studio,
            open: {
                model.studio.open($0)
                model.inspected = nil
            })
    }

    private var actions: TaskDetailActions {
        let model = model, id = taskID
        return TaskDetailActions(
            patch: { model.patch(id, $0) },
            close: { model.inspected = nil },
            setItemDone: { model.perform([.patch(.checklist, id: model.key($0.id), ["done": .bool($1)])]) },
            deleteItem: { model.perform([.delete(.checklist, id: model.key($0.id))]) },
            addItem: { if let add = Mutation.add(.checklist, $0) { model.perform([add]) } },
            addLink: { if let add = Mutation.add(.attachments, $0) { model.perform([add]) } },
            deleteLink: { model.perform([.delete(.attachments, id: model.key($0.id))]) },
            open: { Links.web($0) },
            maps: { Links.maps($0) },
            copy: { Links.copy($0) },
            archive: { task in
                model.archive(task)
                model.inspected = nil
            },
            delete: { model.delete($0) })
    }
}
