import SwiftUI
import TasklineCore

struct TodayView: View {
    var body: some View { TodayScreen() }
}

private struct TodayScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var closing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var today: Day { model.today }
    private var agenda: [AgendaItem] { model.display.agenda(on: today) }

    private var rows: [DayTimeline.Row] {
        let done = Set(model.snapshot.tasks.filter { $0.status == .done }.map { "task:" + $0.id.uuidString })
        return DayTimeline.rows(agenda + model.habitBlocks(on: today), window: Planner.workday(today), done: done)
    }

    var body: some View {
        ScrollViewReader { proxy in
            scroll(proxy)
        }
        .sheet(isPresented: $closing) { CloseDaySheet() }
        .sheet(isPresented: $model.showHabits) { HabitsSheet() }
    }

    private var nextID: String? { AgendaItem.nextMeetingID(agenda, after: model.now) }

    private func scroll(_ proxy: ScrollViewProxy) -> some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: 14) {
                header
                if !model.status.isEmpty {
                    Text(model.status).font(.caption).foregroundStyle(TLColor.muted)
                }
                HabitFold(host: model) { model.showHabits = true }
                nowCard
                HStack {
                    SectionTitle(text: "Linha do dia")
                    Spacer()
                    if !rows.isEmpty {
                        Button("Agora") { jumpToNow(proxy) }
                            .buttonStyle(PillStyle())
                            .accessibilityLabel("Ir para o horário atual")
                    }
                }
                if model.calendarDenied {
                    EmptyNote(text: "Reuniões ocultas: o Kuroe não tem acesso ao Calendário. Libere em Ajustes do iPhone.")
                }
                timeline
                Button("Ver amanhã →") {
                    model.weekDay = today.adding(days: 1)
                    model.go(.agenda, agenda: .week)
                }
                .buttonStyle(PillStyle())
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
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
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Format.longDay(today)).font(.system(.title3, design: .serif, weight: .semibold))
                if model.isDemo {
                    Button { model.useMyFiles() } label: { Chip("Modo Demo · sair") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Modo Demo. Usar meus arquivos")
                        .frame(minHeight: 32)
                        .accessibilityHint("Dados de exemplo, só neste iPhone")
                }
            }
            ProgressView(value: min(Double(busy) / Double(total), 1))
                .tint(TLColor.accent)
                .accessibilityLabel("Capacidade do dia")
            HStack {
                Text("\(Format.hours(busy)) ocupadas de \(Format.hours(total))")
                    .font(.caption)
                    .foregroundStyle(TLColor.muted)
                Spacer()
                Button("Fechar o dia") { closing = true }.buttonStyle(PillStyle())
            }
        }
        .foregroundStyle(TLColor.text)
    }

    @ViewBuilder private var nowCard: some View {
        let current = agenda.first { $0.start <= model.now && model.now < $0.end }
        let next = agenda.filter { $0.start > model.now }.min { $0.start < $1.start }
        if let current {
            SectionTitle(text: "Agora · até " + Format.time(current.end))
            AgendaItemView(item: current, nextID: nextID)
                .overlay(RoundedRectangle(cornerRadius: TLMetrics.blockRadius, style: .continuous)
                    .strokeBorder(TLColor.accent, lineWidth: 1.5).allowsHitTesting(false))
        } else if let next {
            SectionTitle(text: "Próximo · livre até " + Format.time(next.start))
            AgendaItemView(item: next, nextID: nextID)
        } else {
            SectionTitle(text: "Agora · livre")
            if let first = Urgency.urgent(model.snapshot.tasks, today: today).visible.first {
                TaskCard(task: first)
                Button("Começar agora") { model.startNow(first) }.buttonStyle(AeliraButtonStyle(.primary))
            } else {
                EmptyNote(text: "Nada urgente hoje.")
            }
        }
    }

    @ViewBuilder private var timeline: some View {
        let list = rows
        let nextID = self.nextID
        if list.isEmpty { EmptyNote(text: "Dia sem compromissos.") }
        ForEach(list) { row in
            switch row {
            case .free(let gap): FreeRow(gap: gap)
            case .single(let item): AgendaItemView(item: item, nextID: nextID)
            case .conflict(let overlap, let items): ConflictGroup(overlap: overlap, items: items, nextID: nextID)
            }
        }
    }
}

private struct HabitsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Button("← Voltar") { dismiss() }.buttonStyle(PillStyle())
                HabitsBoard(host: model)
            }
            .padding(16)
        }
        .background(TLColor.bg)
        // o aviso com "Desfazer" fica atrás da folha, então repete aqui
        .overlay(alignment: .bottom) { ToastView() }
    }
}

private struct FreeRow: View {
    @EnvironmentObject private var model: AppModel
    let gap: DateInterval

    @AppStorage("taskline.assignee.backlog") private var assignee = AssigneeScope.mine.stored

    private var candidates: [TaskItem] {
        let scope = AssigneeScope(stored: assignee, fallback: .mine)
        return Array(model.snapshot.tasks.filter { $0.isOpen && $0.scheduledAt == nil && scope.includes($0) }.prefix(8))
    }

    var body: some View {
        HStack {
            Text("Livre " + Format.range(gap) + " · " + Format.hours(Int(gap.duration / 60)))
                .font(.caption)
                .foregroundStyle(TLColor.muted)
            Spacer()
            KMenu("Encaixar tarefa") {
                let mine = AssigneeScope(stored: assignee, fallback: .mine) == .mine
                let unscheduled = model.snapshot.tasks.filter { $0.isOpen && $0.scheduledAt == nil }
                let empty = AssigneeScope(stored: assignee, fallback: .mine).hiddenNote(unscheduled)
                    ?? "Nenhuma tarefa sem hora"
                let tasks = candidates.isEmpty ? [KItem(empty, id: "empty") {}]
                    : candidates.map { task in
                        KItem(task.title, id: task.id.uuidString) { model.schedule(task.id, at: max(gap.start, roundedNow)) }
                    }
                return tasks + [KItem(mine ? "Mostrar também as dos agentes" : "Mostrar só as minhas", id: "scope") {
                    assignee = (mine ? AssigneeScope.all : .mine).stored
                }]
            } label: {
                Text("+ encaixar")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(TLColor.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(TLColor.line, style: StrokeStyle(dash: [5])))
    }

    /// Numa janela que já começou, encaixa no próximo quarto de hora.
    private var roundedNow: Date {
        let quarter = (model.now.timeIntervalSince1970 / 900).rounded(.up) * 900
        let date = Date(timeIntervalSince1970: quarter)
        return date < gap.end ? date : gap.start
    }
}

private struct CloseDaySheet: View {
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
            Text("\(doneToday) concluídas. Nada é movido sozinho.").foregroundStyle(TLColor.muted)
            HabitCloseList(host: model)
            TextField("Uma nota para amanhã (opcional)", text: $note, axis: .vertical)
                .lineLimit(3...6)
                .textFieldStyle(.roundedBorder)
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
