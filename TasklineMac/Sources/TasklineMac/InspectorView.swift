import SwiftUI
import TasklineCore

/// Detalhes no Mac: popup ou painel lateral. O visual é o mesmo do iPhone (TaskDetailView).
struct InspectorView: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    let taskID: UUID
    /// Página inteira na aba, em vez de pop-up ou painel lateral.
    var page = false

    var body: some View {
        TaskDetailView(stored: model.snapshot.task(taskID),
                       projects: model.snapshot.projects,
                       checklist: model.snapshot.checklist(of: taskID),
                       links: model.snapshot.links(of: taskID),
                       today: model.today,
                       trailingSpace: TLLayout.scrollGutter,
                       notes: notes,
                       people: model.snapshot.liveTasks.compactMap(\.holder),
                       actions: actions,
                       back: page ? model.studio.pageBackTitle : nil,
                       expand: page ? nil : expand) {
            Button {
                if page {
                    model.detailPresentation = .sidebar
                    model.studio.leavePage()
                    model.inspected = taskID
                } else {
                    model.detailPresentation = model.detailPresentation.other
                }
            } label: {
                Label(popup || page ? "Fixar na lateral" : "Abrir como popup",
                      systemImage: popup || page ? "sidebar.right" : "rectangle.on.rectangle")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(page ? .clear : Color.white.opacity(0.55), in: Capsule())
                    .overlay(Capsule().strokeBorder(page ? TLColor.line : .clear))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var popup: Bool { model.detailPresentation == .popup }

    /// A aba atual vira a tarefa; com ⌘, uma aba nova.
    private func expand() {
        let newTab = StudioModel.commandClick
        model.inspected = nil
        model.studio.showPage(task: taskID, newTab: newTab)
    }

    private func leave() {
        if page { model.studio.leavePage() } else { model.inspected = nil }
    }

    private var notes: TaskNoteLinks {
        let model = model
        return TaskNoteLinks(docs: model.studio.docs, refs: model.studio.taskRefs[taskID] ?? [],
            citedBy: model.studio.notes(citing: taskID, tasks: model.snapshot.tasks), studio: model.studio,
            open: {
                model.studio.open($0)
                if !page, model.detailPresentation == .popup { model.inspected = nil }
            })
    }

    private var actions: TaskDetailActions {
        let model = model, id = taskID, leave = leave
        return TaskDetailActions(
            patch: { model.patch(id, $0) },
            close: { leave() },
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
                leave()
            },
            delete: { model.delete($0) })
    }
}
