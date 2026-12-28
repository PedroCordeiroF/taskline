import SwiftUI
import TasklineCore

/// Card de tarefa. "Vivo" mostra checklist, local e reunião; "simples" só o essencial.
struct TaskCard: View {
    @EnvironmentObject private var model: AppModel
    let task: TaskItem
    var forceSimple = false
    /// Na bandeja não há menu de contexto: o toque longo é da alça de arrastar.
    var inTray = false

    private var living: Bool { model.livingCards && !forceSimple }
    private var color: Color { TLColor.project(model.snapshot.project(task.projectID)?.color) }
    private var items: [ChecklistItem] { model.snapshot.checklist(of: task.id) }

    var body: some View {
        if inTray {
            card
        } else {
            card.contextMenu { TaskActions(task: task) }
        }
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: TLMetrics.blockRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            header
            titleRow
            if living {
                progress
                if let location = task.location, !location.isEmpty { PlaceView(place: location) }
                if let link = task.meetingURL, !link.isEmpty { MeetingLinkRow(link: link) }
                footer
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(TLColor.ink)
        .background(color, in: shape)
        .contentShape(shape)
        .onTapGesture { model.inspected = task.id }
    }

    private var when: String {
        var parts: [String] = []
        if let start = task.scheduledAt { parts.append(Format.time(start)) }
        if let due = task.dueDate { parts.append(due < model.today ? "atrasada · " + Format.short(due) : "prazo " + Format.short(due)) }
        if let minutes = task.durationMin { parts.append(Format.hours(minutes)) }
        return parts.isEmpty ? "sem hora" : parts.joined(separator: " · ")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(when).font(.caption.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 4)
            if inTray {
                Button { model.scheduleNext(task, on: model.tab == .week ? max(model.weekDay, model.today) : model.today) } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(PillStyle(filled: true, onPastel: true))
                .accessibilityLabel("Agendar no próximo horário livre")
            }
            Menu { TaskActions(task: task) } label: {
                Image(systemName: "ellipsis").frame(width: 32, height: 28).contentShape(Rectangle())
            }
            .accessibilityLabel("Mais ações")
        }
    }

    private var titleRow: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { model.toggleDone(task) } label: {
                Image(systemName: task.status == .done ? "checkmark.square.fill" : "square").font(.title3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.status == .done ? "Reabrir" : "Concluir")
            Text(task.title)
                .font(.subheadline.weight(.bold))
                .strikethrough(task.status == .done)
                .lineLimit(living ? 3 : 1)
        }
    }

    @ViewBuilder private var progress: some View {
        if !items.isEmpty {
            let done = items.filter(\.done).count
            let fraction = Double(done) / Double(items.count)
            HStack(spacing: 8) {
                Text("\(done)/\(items.count)").font(.caption.weight(.semibold))
                StripedBar(fraction: fraction)
                Text("\(Int((fraction * 100).rounded()))%").font(.caption.weight(.semibold))
            }
            ForEach(items.prefix(5)) { item in
                Button {
                    model.perform([.patch(.checklist, id: model.key(item.id), ["done": .bool(!item.done)])])
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        Text(item.title).strikethrough(item.done).lineLimit(1)
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let label = stateLabel {
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .foregroundStyle(Color.white)
                    .background(TLColor.ink, in: Capsule())
            }
            Text(model.snapshot.project(task.projectID)?.name ?? "Sem projeto").font(.caption2)
        }
    }

    private var stateLabel: String? {
        if task.agentState == .withAgent { return "Com " + (task.agentName ?? "agente") }
        if task.agentState == .awaitingOK { return "Aguardando OK" }
        return task.status == .doing ? "Em andamento" : nil
    }
}

struct TaskActions: View {
    @EnvironmentObject private var model: AppModel
    let task: TaskItem

    var body: some View {
        Button("Lembrar em 1 hora") { model.remind(task, at: Date().addingTimeInterval(3600)) }
        Button("Lembrar amanhã às 9h") { model.remind(task, at: model.today.adding(days: 1).date(minute: 540)) }
        Button("Arquivar") { model.archive(task) }
        Button("Excluir", role: .destructive) { model.delete(task) }
    }
}

struct MeetingLinkRow: View {
    let link: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "video")
            Text(link).font(.caption).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Button { Links.copy(link) } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(PillStyle(onPastel: true))
                .accessibilityLabel("Copiar link")
            Button("Entrar") { Links.web(link) }.buttonStyle(PillStyle(filled: true, onPastel: true))
        }
    }
}

/// Reunião do Calendário. A próxima fica em amarelo manteiga.
struct MeetingCard: View {
    @EnvironmentObject private var model: AppModel
    let item: AgendaItem
    var isNext = false

    var body: some View {
        let event = model.localEvent(for: item)
        let link = event.flatMap { Links.meetingLink($0) }
        return VStack(alignment: .leading, spacing: 8) {
            Text(Format.time(item.start) + "–" + Format.time(item.end) + (isNext ? " · próxima" : ""))
                .font(.caption.weight(.semibold))
            Text(item.title).font(.subheadline.weight(.bold))
            if model.livingCards {
                if let place = PhysicalPlace.physical(event?.location) {
                    PlaceView(place: place)
                }
                if let link { MeetingLinkRow(link: link) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(TLColor.ink)
        .background(isNext ? TLColor.butter : TLColor.project("slate"),
                    in: RoundedRectangle(cornerRadius: TLMetrics.blockRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: TLMetrics.blockRadius, style: .continuous))
        .onTapGesture { model.openedMeeting = item.id }
        .accessibilityAction(named: "Detalhes") { model.openedMeeting = item.id }
    }
}

struct AgendaItemView: View {
    @EnvironmentObject private var model: AppModel
    let item: AgendaItem
    /// Calculado uma vez pela tela.
    let nextID: String?

    var body: some View {
        if item.id.hasPrefix("habit:") {
            HabitBlockView(host: model, item: item).frame(height: 48)
        } else if let task = model.task(for: item) {
            TaskCard(task: task)
        } else {
            MeetingCard(item: item, isNext: item.id == nextID)
        }
    }
}

/// Itens que se sobrepõem entram juntos, com trilho lateral.
struct ConflictGroup: View {
    let overlap: DateInterval
    let items: [AgendaItem]
    let nextID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Conflito · " + Format.range(overlap))
                .font(.caption.weight(.bold))
                .foregroundStyle(TLColor.text)
            ForEach(items) { AgendaItemView(item: $0, nextID: nextID) }
        }
        .padding(.leading, 12)
        .overlay(alignment: .leading) {
            Capsule().fill(TLColor.red).frame(width: 4)
        }
    }
}
