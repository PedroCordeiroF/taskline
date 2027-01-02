import SwiftUI
import TasklineCore

struct TodayView: View {
    var themed = Themed()
    /// Sobe quando "Dia" é tocado de novo: a linha do dia volta ao agora.
    var nowRequest = 0
    var body: some View { TodayScreen(nowRequest: nowRequest) }
}

/// Agenda › Dia (TL-80): uma data, uma linha de resumo e a linha do dia.
private struct TodayScreen: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    let nowRequest: Int
    @State private var closing = false
    @State private var habitsOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var today: Day { model.today }
    private var agenda: [AgendaItem] { model.display.agenda(on: today) }

    private var rows: [DayTimeline.Row] {
        let done = Set(model.snapshot.tasks.filter { $0.status == .done }.map { "task:" + $0.id.uuidString })
        return DayTimeline.rows(agenda + model.habitBlocks(on: today), window: Planner.workday(today), done: done)
    }

    var body: some View {
        ScrollViewReader { proxy in
                VStack(spacing: 10) {
                // fora da rolagem: a data e o resumo ficam à vista quando o dia abre no agora
                header
                    .padding(.horizontal, 16)
                .padding(.top, 8)
                ScreenScroll {
                    VStack(alignment: .leading, spacing: 10) {
                        if !model.status.isEmpty {
                            Text(model.status).font(.caption).foregroundStyle(TLColor.muted)
                        }
                        if model.calendarDenied {
                            EmptyNote(text: "Reuniões ocultas: o Kuroe não tem acesso ao Calendário. Libere em Ajustes do iPhone.")
                        }
                        timeline
                        Button("Ver amanhã →") {
                            model.weekDay = today.adding(days: 1)
                            model.go(.agenda, agenda: .week)
                        }
                        .buttonStyle(AeliraButtonStyle(.quiet))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                    }
                    .padding(.horizontal, 16)
                }
                .task {
                    // espera o primeiro layout antes de rolar
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    jumpToNow(proxy)
                }
                .onChange(of: nowRequest) { _, _ in jumpToNow(proxy) }
            }
        }
        .sheet(isPresented: $closing) { CloseDaySheet() }
        .sheet(isPresented: $habitsOpen) { habitsSheet }
    }

    private func jumpToNow(_ proxy: ScrollViewProxy) {
        guard let id = DayTimeline.currentRowID(rows, now: model.now) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
            proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.25))
        }
    }

    private var header: some View {
        let window = Planner.workday(today)
        let busy = IntervalUnion.minutes(IntervalUnion.busy(agenda, in: window))
        let total = max(Int(window.duration / 60), 1)
        let conflicts = OverlapLayout.conflictCount(agenda)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(Format.longDay(today)).font(.system(.title3, design: .serif, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Button("Fechar o dia") { closing = true }.buttonStyle(AeliraButtonStyle(.quiet, compact: true)).fixedSize()
            }
            if model.isDemo {
                Button { model.useMyFiles() } label: { Chip("Modo Demo · sair") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Modo Demo. Usar meus arquivos")
                    .frame(minHeight: 32)
                    .accessibilityHint("Dados de exemplo, só neste iPhone")
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(TLColor.line)
                    Capsule().fill(TLColor.accent)
                        .frame(width: geo.size.width * min(CGFloat(busy) / CGFloat(total), 1))
                }
            }
            .frame(height: 3)
            .accessibilityElement()
            .accessibilityLabel("Capacidade do dia")
            .accessibilityValue("\(Int(min(Double(busy) / Double(total), 1) * 100))%")
            HStack(spacing: 12) {
                Text("\(Format.hours(busy)) de \(Format.hours(total))")
                    .foregroundStyle(TLColor.muted)
                    .accessibilityLabel("\(Format.hours(busy)) ocupadas de \(Format.hours(total))")
                if conflicts > 0 {
                    Text(conflicts == 1 ? "1 conflito" : "\(conflicts) conflitos").foregroundStyle(TLColor.red)
                }
                Spacer(minLength: 0)
                if let data = model.habitData, !data.todays(today).isEmpty {
                    let count = data.summary(today)
                    Button { habitsOpen = true } label: {
                        Label("Hábitos \(count.done)/\(count.total)", systemImage: "checkmark.circle")
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
        }
        .foregroundStyle(TLColor.text)
    }

    private var habitsSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HabitCloseList(host: model)
                Button("Ver todos") {
                    habitsOpen = false
                    model.studio.showHabits()
                }
                .buttonStyle(AeliraButtonStyle(.quiet))
            }
            .padding(20)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder private var timeline: some View {
        let list = rows
        if list.isEmpty { EmptyNote(text: "Dia sem compromissos.") }
        ForEach(list) { row in
            switch row {
            case .free(let gap): FreeRow(gap: gap).id(row.id)
            case .single(let item): DayRow(item: item, conflict: false).id(row.id)
            case .conflict(_, let items):
                VStack(spacing: 10) {
                    ForEach(items) { DayRow(item: $0, conflict: true) }
                }
                .id(row.id)
            }
        }
    }
}

/// Uma linha do dia: hora à esquerda e o bloco com o filete da cor do projeto.
private struct DayRow: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    let item: AgendaItem
    let conflict: Bool

    private var task: TaskItem? { model.task(for: item) }
    private var isNow: Bool { item.start <= model.now && model.now < item.end }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(Format.time(item.start))
                .font(.caption.monospacedDigit())
                .foregroundStyle(TLColor.muted)
                .frame(width: 42, alignment: .leading)
                .padding(.top, 12)
            if item.id.hasPrefix("habit:") {
                HabitBlockView(host: model, item: item).frame(height: 48)
            } else {
                block
            }
        }
    }

    private var fill: Color {
        if let task { return TLColor.project(task.color ?? model.snapshot.project(task.projectID)?.color) }
        return TLColor.project("slate")
    }

    private var detail: String {
        var parts: [String] = []
        if isNow {
            parts.append("Agora · até " + Format.time(item.end))
        } else if let task {
            if let minutes = task.durationMin { parts.append(Format.hours(minutes)) }
        } else {
            parts.append(Format.time(item.start) + "–" + Format.time(item.end))
        }
        if let task {
            let items = model.checklist(of: task.id)
            if !items.isEmpty { parts.append("\(items.filter(\.done).count)/\(items.count)") }
            if task.agentState == .awaitingOK { parts.append("aguardando OK") }
            if task.agentState == .withAgent { parts.append("com " + (task.agentName ?? "agente")) }
        }
        if conflict { parts.append("conflito") }
        return parts.joined(separator: " · ")
    }

    private var link: String? {
        guard model.livingCards else { return nil }
        if let task { return task.meetingURL.flatMap { $0.isEmpty ? nil : $0 } }
        return model.localEvent(for: item).flatMap { Links.meetingLink($0) }
    }

    private func open() {
        if let task { model.inspected = task.id } else { model.openedMeeting = item.id }
    }

    private var block: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let task = self.task
        return HStack(alignment: .top, spacing: 8) {
            if let task {
                Button { model.toggleDone(task) } label: {
                    Image(systemName: task.status == .done ? "checkmark.circle.fill" : "circle")
                        .font(.body)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle().inset(by: -8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(task.status == .done ? "Reabrir" : "Concluir")
            }
            Button(action: open) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(task?.status == .done)
                        .multilineTextAlignment(.leading)
                    if !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(TLColor.muted)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let link {
                Button("Entrar") { Links.web(link) }.buttonStyle(PillStyle())
            }
        }
        .padding(.vertical, 8)
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .foregroundStyle(TLColor.text)
        .background(fill.opacity(scheme == .dark ? 0.12 : 0.08))
        .background(TLColor.card)
        .overlay(alignment: .leading) { Rectangle().fill(fill).frame(width: 3).allowsHitTesting(false) }
        .clipShape(shape)
        .overlay(shape.strokeBorder(isNow ? TLColor.accent : Color.clear, lineWidth: 2).allowsHitTesting(false))
        .opacity(task?.status == .done ? 0.55 : 1)
        .contextMenu {
            if let task { TaskActions(task: task) }
        }
    }
}

/// Tempo livre entre duas linhas tracejadas. No agora, oferece primeiro a urgente.
private struct FreeRow: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    let gap: DateInterval

    @AppStorage("taskline.assignee.backlog") private var assignee = AssigneeScope.mine.stored

    private var isNow: Bool { gap.start <= model.now && model.now < gap.end }

    private var candidates: [TaskItem] {
        let scope = AssigneeScope(stored: assignee, fallback: .mine)
        return Array(model.snapshot.tasks.filter { $0.isOpen && $0.scheduledAt == nil && scope.includes($0) }.prefix(8))
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(Format.time(gap.start))
                .font(.caption.monospacedDigit())
                .foregroundStyle(TLColor.muted)
                .frame(width: 42, alignment: .leading)
            VStack(spacing: 0) {
                dashes
                HStack {
                    Text((isNow ? "Agora · livre" : "Livre") + " · " + Format.hours(Int(gap.duration / 60)))
                        .font(.caption.weight(isNow ? .bold : .regular))
                        .foregroundStyle(isNow ? TLColor.text : TLColor.muted)
                    Spacer()
                    slot
                }
                .frame(minHeight: 38)
                dashes
            }
        }
    }

    private var dashes: some View {
        Line().stroke(TLColor.line, style: StrokeStyle(lineWidth: 1, dash: [4])).frame(height: 1)
    }

    private var slot: some View {
        KMenu("Encaixar tarefa") {
            let mine = AssigneeScope(stored: assignee, fallback: .mine) == .mine
            let unscheduled = model.snapshot.tasks.filter { $0.isOpen && $0.scheduledAt == nil }
            let empty = AssigneeScope(stored: assignee, fallback: .mine).hiddenNote(unscheduled)
                ?? "Nenhuma tarefa sem hora"
            let urgent = isNow ? Urgency.urgent(model.snapshot.tasks, today: model.today).visible.first : nil
            let others = candidates.filter { $0.id != urgent?.id }
            var items: [KItem] = []
            if let urgent {
                items.append(KItem("Começar agora: " + urgent.title, id: "now", symbol: "play.fill") { model.startNow(urgent) })
            }
            items += others.map { task in
                KItem(task.title, id: task.id.uuidString) { model.schedule(task.id, at: max(gap.start, roundedNow)) }
            }
            if items.isEmpty { items.append(KItem(empty, id: "empty") {}) }
            items.append(KItem(mine ? "Mostrar também as dos agentes" : "Mostrar só as minhas", id: "scope") {
                assignee = (mine ? AssigneeScope.all : .mine).stored
            })
            return items
        } label: {
            Text("+ encaixar")
                .font(.caption.weight(.bold))
                .foregroundStyle(TLColor.accentText)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
    }

    /// Numa janela que já começou, encaixa no próximo quarto de hora.
    private var roundedNow: Date {
        let quarter = (model.now.timeIntervalSince1970 / 900).rounded(.up) * 900
        let date = Date(timeIntervalSince1970: quarter)
        return date < gap.end ? date : gap.start
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

private struct CloseDaySheet: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""

    private var doneToday: Int {
        model.snapshot.liveTasks.filter { $0.status == .done && $0.completedAt.map { Day(date: $0) } == model.today }.count
    }

    var body: some View {
        ScrollView { form }
            .presentationDetents(model.habitData == nil ? [.medium] : [.large])
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Fechar o dia").font(.title2.bold())
            Text("\(doneToday) \(doneToday == 1 ? "concluída" : "concluídas"). Nada é movido sozinho.").foregroundStyle(TLColor.muted)
            HabitCloseList(host: model)
            TextField("Uma nota para amanhã (opcional)", text: $note, axis: .vertical)
                .lineLimit(3...6)
                .textFieldStyle(.roundedBorder)
                // mostra o que já foi salvo: apagar o texto aqui apaga a nota
                .onAppear { note = model.snapshot.reviews.first { $0.date == model.today }?.note ?? "" }
            HStack {
                Button("Cancelar") { dismiss() }.buttonStyle(PillStyle())
                Spacer()
                Button("Fechar o dia") {
                    model.perform([.closeDay(date: model.today, note: String(note.prefix(2000)))])
                    model.toast = Toast(text: HabitCloseList.closedText(model))
                    dismiss()
                }
                .buttonStyle(PillStyle(filled: true))
            }
        }
        .foregroundStyle(TLColor.text)
        .padding(20)
    }
}
