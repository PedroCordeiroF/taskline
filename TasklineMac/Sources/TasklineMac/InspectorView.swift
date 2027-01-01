import SwiftUI
import TasklineCore

/// Detalhes no Mac: popup ou painel lateral. O visual é o mesmo do iPhone (TaskDetailView).
struct InspectorView: View {
    @EnvironmentObject private var model: AppModel
    let taskID: UUID

    var body: some View {
        TaskDetailView(stored: model.snapshot.task(taskID),
                       projects: model.snapshot.projects,
                       checklist: model.snapshot.checklist(of: taskID),
                       links: model.snapshot.links(of: taskID),
                       today: model.today,
                       trailingSpace: TLLayout.scrollGutter,
                       notes: notes,
                       people: model.snapshot.liveTasks.compactMap(\.holder),
                       actions: actions) {
            Button { model.detailPresentation = model.detailPresentation.other } label: {
                Label(popup ? "Fixar na lateral" : "Abrir como popup",
                      systemImage: popup ? "sidebar.right" : "rectangle.on.rectangle")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Color.white.opacity(0.55), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var popup: Bool { model.detailPresentation == .popup }

    private var notes: TaskNoteLinks {
        let model = model
        return TaskNoteLinks(docs: model.studio.docs, refs: model.studio.taskRefs[taskID] ?? [],
            citedBy: model.studio.notes(citing: taskID, tasks: model.snapshot.tasks), studio: model.studio,
            open: {
                model.studio.open($0)
                if model.detailPresentation == .popup { model.inspected = nil }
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
            open: { Open.web($0) },
            maps: { Open.maps($0) },
            copy: { Open.copy($0) },
            archive: { task in
                model.archive(task)
                model.inspected = nil
            },
            delete: { model.delete($0) })
    }
}
