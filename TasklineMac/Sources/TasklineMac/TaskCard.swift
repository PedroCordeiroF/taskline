import SwiftUI
import TasklineCore

/// Linha plana da coluna "Sem hora": arraste para a grade; ↗ e "…" aparecem com o mouse em cima.
struct ColumnTaskRow: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    let task: TaskItem
    @State private var hovering = false

    private var project: Project? { model.snapshot.project(task.projectID) }
    private var overdue: Bool { task.dueDate.map { $0 < model.today } ?? false }

    private var meta: String {
        var parts = [project?.name ?? "Sem projeto"]
        if let minutes = task.durationMin { parts.append(Format.hours(minutes)) }
        if let due = task.dueDate { parts.append((overdue ? "atrasada · " : "prazo ") + Format.short(due)) }
        if task.agentState == .withAgent { parts.append("com " + (task.agentName ?? "agente")) }
        if task.agentState == .awaitingOK { parts.append("aguardando OK") }
        if task.status == .doing { parts.append("em andamento") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { model.toggleDone(task) } label: {
                Image(systemName: task.status == .done ? "checkmark.circle.fill" : "circle").font(.system(size: 15))
            }
            .buttonStyle(.plain)
            .help(task.status == .done ? "Reabrir" : "Concluir")
            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .font(.system(size: 13, weight: .semibold))
                    .strikethrough(task.status == .done)
                    .lineLimit(2)
                HStack(spacing: 5) {
                    Circle().fill(TLColor.project(task.color ?? project?.color)).frame(width: 7, height: 7)
                    Text(meta).lineLimit(1)
                }
                .font(.system(size: 11.5))
                .foregroundStyle(overdue ? TLColor.red : TLColor.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(TLColor.text)
        .overlay(alignment: .topTrailing) {
            // fica na árvore mesmo invisível, para o menu aberto não fechar quando o mouse sai
            HStack(spacing: 2) {
                Button { model.inspected = task.id } label: {
                    Image(systemName: "arrow.up.right").frame(width: 28, height: 24)
                }
                .buttonStyle(.plain)
                .help("Abrir")
                .accessibilityLabel("Abrir")
                TaskMenu(task: task)
            }
            .background(TLColor.card, in: Capsule())
            .overlay(Capsule().strokeBorder(TLColor.line))
            .padding(.top, 4)
            .opacity(hovering ? 1 : 0)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(TLColor.line).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.inspected = task.id }
        .draggable("task:" + task.id.uuidString)
        .contextMenu {
            Button("Abrir") { model.inspected = task.id }
            Button("Lembrar em 1 hora") { TaskMenu.remind(model, task, Date().addingTimeInterval(3600)) }
            Button("Lembrar amanhã às 9h") { TaskMenu.remind(model, task, model.today.adding(days: 1).date(minute: 540)) }
            Button("Arquivar") { model.archive(task) }
            Button("Excluir", role: .destructive) { model.delete(task) }
        }
    }
}

struct TaskMenu: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    let task: TaskItem

    var body: some View {
        KMenu("Mais ações") {
            [KItem("Lembrar em 1 hora") { Self.remind(model, task, Date().addingTimeInterval(3600)) },
             KItem("Lembrar amanhã às 9h") { Self.remind(model, task, model.today.adding(days: 1).date(minute: 540)) },
             KItem("Arquivar") { model.archive(task) },
             KItem("Excluir", destructive: true) { model.delete(task) }]
        } label: {
            Image(systemName: "ellipsis").frame(width: 28, height: 24)
        }
        .fixedSize()
    }

    @MainActor static func remind(_ model: AppModel, _ task: TaskItem, _ date: Date) {
        model.patch(task.id, ["remind_at": .date(date)])
        model.toast = Toast(text: "Lembrete às " + Format.time(date))
    }
}
