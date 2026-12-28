import SwiftUI
import TasklineCore

/// Card de tarefa. "Vivo" mostra checklist, local e reunião; "simples" só o essencial.
struct TaskCard: View {
    @EnvironmentObject private var model: AppModel
    let task: TaskItem
    var forceSimple = false

    private var living: Bool { model.livingCards && !forceSimple }
    private var color: Color { TLColor.project(model.snapshot.project(task.projectID)?.color) }
    private var items: [ChecklistItem] { model.snapshot.checklist(of: task.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            titleRow
            if living {
                progress
                place
                meeting
                footer
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(TLColor.ink)
        .background(color, in: RoundedRectangle(cornerRadius: TLLayout.blockRadius, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { model.inspected = task.id }
        .draggable("task:" + task.id.uuidString)
    }

    private var when: String {
        var parts: [String] = []
        if let start = task.scheduledAt { parts.append(Format.time(start)) }
        if let due = task.dueDate { parts.append(due < model.today ? "atrasada · " + Format.short(due) : "prazo " + Format.short(due)) }
        if let minutes = task.durationMin { parts.append(Format.hours(minutes)) }
        return parts.joined(separator: " · ")
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(when).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Spacer()
            Button { model.inspected = task.id } label: { Image(systemName: "arrow.up.right") }
                .buttonStyle(PillStyle(onPastel: true))
                .help("Abrir")
            TaskMenu(task: task)
        }
    }

    private var titleRow: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { model.toggleDone(task) } label: {
                Image(systemName: task.status == .done ? "checkmark.square.fill" : "square").font(.system(size: 17))
            }
            .buttonStyle(.plain)
            .help(task.status == .done ? "Reabrir" : "Concluir")
            Text(task.title)
                .font(.system(size: 14, weight: .bold))
                .strikethrough(task.status == .done)
                .lineLimit(living ? 3 : 1)
        }
    }

    @ViewBuilder private var progress: some View {
        if !items.isEmpty {
            let done = items.filter(\.done).count
            let fraction = Double(done) / Double(items.count)
            HStack(spacing: 8) {
                Text("\(done)/\(items.count)").font(.system(size: 11, weight: .semibold))
                StripedBar(fraction: fraction)
                Text("\(Int((fraction * 100).rounded()))%").font(.system(size: 11, weight: .semibold))
            }
            ForEach(items.prefix(5)) { item in
                Button {
                    model.perform([.patch(.checklist, id: model.key(item.id), ["done": .bool(!item.done)])])
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        Text(item.title).strikethrough(item.done).lineLimit(1)
                    }
                    .font(.system(size: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var place: some View {
        if let location = task.location, !location.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "mappin.and.ellipse")
                Text(location).font(.system(size: 12)).lineLimit(1)
                Spacer()
                if let address = PhysicalPlace.clean(location) {
                    Button("Abrir no Mapas") { Open.maps(address) }.buttonStyle(PillStyle(onPastel: true))
                }
            }
        }
    }

    @ViewBuilder private var meeting: some View {
        if let link = task.meetingURL, !link.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "video")
                Text(link).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button { Open.copy(link) } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(PillStyle(onPastel: true))
                    .help("Copiar link")
                Button("Entrar") { Open.web(link) }.buttonStyle(PillStyle(filled: true, onPastel: true))
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let label = stateLabel {
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .foregroundStyle(Color.white)
                    .background(TLColor.ink, in: Capsule())
            }
            Text(model.snapshot.project(task.projectID)?.name ?? "Sem projeto").font(.system(size: 11))
        }
    }

    private var stateLabel: String? {
        if task.agentState == .withAgent { return "Com " + (task.agentName ?? "agente") }
        if task.agentState == .awaitingOK { return "Aguardando OK" }
        return task.status == .doing ? "Em andamento" : nil
    }
}

struct TaskMenu: View {
    @EnvironmentObject private var model: AppModel
    let task: TaskItem

    var body: some View {
        Menu {
            Button("Lembrar em 1 hora") { remind(Date().addingTimeInterval(3600)) }
            Button("Lembrar amanhã às 9h") { remind(model.today.adding(days: 1).date(minute: 540)) }
            Button("Arquivar") { model.archive(task) }
            Divider()
            Button("Excluir", role: .destructive) { model.delete(task) }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func remind(_ date: Date) {
        model.patch(task.id, ["remind_at": .date(date)])
        model.toast = Toast(text: "Lembrete às " + Format.time(date))
    }
}
