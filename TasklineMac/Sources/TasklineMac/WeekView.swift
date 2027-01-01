import SwiftUI
import TasklineCore

/// Agenda no Mac: Dia · Semana · Mês · Lista, com a coluna "Sem hora" recolhível à esquerda (TL-43).
struct AgendaScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @AppStorage("taskline.agenda.columnHidden") private var columnHidden = false
    @State private var offset = 0
    @State private var fullWeek = false
    @State private var suggestions: [Planner.Suggestion] = []
    @State private var suggestionDay: Day?
    @State private var closing = false

    /// Abaixo disto a coluna recolhe sozinha.
    private static let narrow: CGFloat = 760

    private var tab: AgendaTab { studio.agendaTab }
    private var monday: Day { Planner.weekStart(model.today).adding(days: offset * 7) }
    private var days: [Day] { (0..<(fullWeek ? 7 : 5)).map { monday.adding(days: $0) } }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= Self.narrow
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        title
                        Spacer(minLength: 12)
                        actions(wide: wide)
                        picker
                        newTask
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) { title; Spacer(minLength: 12); newTask }
                        HStack(spacing: 8) { picker; Spacer(minLength: 0); actions(wide: wide) }
                    }
                }
                .foregroundStyle(TLColor.text)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                if tab == .list {
                    TasksView(host: model, trailing: TLLayout.scrollGutter)
                } else {
                    HStack(alignment: .top, spacing: 14) {
                        if wide, !columnHidden { column.frame(width: 240) }
                        calendar
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
        }
        .sheet(isPresented: $studio.habitsOpen) { habitsSheet }
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("Agenda").font(.system(size: 22, weight: .bold)).tracking(-0.4)
            Text(subtitle).font(.system(size: 13)).foregroundStyle(TLColor.muted).lineLimit(1)
        }
        .fixedSize()
    }

    private var subtitle: String {
        switch tab {
        case .today: return Format.longDay(model.today)
        case .week: return "Semana de " + Format.short(monday)
        case .month: return ""
        case .list:
            let open = model.snapshot.liveTasks.filter(\.isOpen).count
            return open == 1 ? "1 aberta" : "\(open) abertas"
        }
    }

    private var picker: some View {
        PillSegments("Agenda", selection: $studio.agendaTab, options: AgendaTab.allCases) { $0.title }
            .fixedSize()
    }

    private var newTask: some View {
        Button("Nova tarefa") { model.startNewTask() }.buttonStyle(PillStyle(filled: true)).fixedSize()
    }

    @ViewBuilder private func actions(wide: Bool) -> some View {
        HStack(spacing: 8) {
            if tab != .list, wide {
                Button { columnHidden.toggle() } label: { Image(systemName: "sidebar.left") }
                    .buttonStyle(PillStyle())
                    .help(columnHidden ? "Mostrar a coluna Sem hora" : "Recolher a coluna Sem hora")
                    .accessibilityLabel(columnHidden ? "Mostrar a coluna Sem hora" : "Recolher a coluna Sem hora")
            }
            if tab == .today {
                Button("Fechar o dia") { closing = true }.buttonStyle(PillStyle())
            }
            if tab == .week {
                Button { move(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(PillStyle()).accessibilityLabel("Semana anterior")
                Button("Hoje") { move(-offset) }.buttonStyle(PillStyle())
                Button { move(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(PillStyle()).accessibilityLabel("Próxima semana")
                PillSegments("Dias da semana", selection: $fullWeek, options: [false, true]) { $0 ? "7 dias" : "5 dias" }
                Button("Sugerir encaixe") { suggest() }.buttonStyle(PillStyle())
            }
        }
        .fixedSize()
    }

    private var column: some View {
        TaskColumn(host: model, trailing: TLLayout.scrollGutter, unschedule: { items in
            guard let id = model.draggedTask(items) else { return false }
            model.patch(id, ["scheduled_at": .null])
            return true
        }, card: { TaskCard(task: $0, forceSimple: true) })
    }

    @ViewBuilder private var calendar: some View {
        switch tab {
        case .today:
            TodayView(closing: $closing)
        case .week:
            VStack(alignment: .leading, spacing: 12) {
                if !suggestions.isEmpty { confirmBar }
                WeekGrid(days: days, suggestionDay: suggestionDay, suggestions: suggestions)
            }
        case .month:
            MonthView(snapshot: model.display, today: model.today, actions: monthActions)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        case .list:
            EmptyView()
        }
    }

    private var habitsSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                Button("Fechar") { studio.habitsOpen = false }.keyboardShortcut(.cancelAction)
            }
            ScrollView { HabitsBoard(host: model).padding(.trailing, TLLayout.scrollGutter) }
        }
        .padding(20)
        .frame(width: 720, height: 560)
        .background(TLColor.bg)
    }

    private var monthActions: MonthActions {
        MonthActions(
            open: { model.inspected = $0 },
            toggle: { id in if let task = model.snapshot.task(id) { model.toggleDone(task) } },
            join: { Open.web($0) },
            link: { id in model.localEvent(forID: id).flatMap { Open.meetingLink($0) } },
            details: { model.openedMeeting = $0 })
    }

    private func move(_ weeks: Int) {
        offset += weeks
        suggestions = []
    }

    private func suggest() {
        guard let day = days.first(where: { $0 >= model.today }) else {
            model.toast = Toast(text: "Essa semana já passou.")
            return
        }
        suggestionDay = day
        // o que está com agente não é encaixado no seu dia sem você pedir
        let mine = TaskListPrefs.unscheduled(model).filter { $0.holder == nil }
        suggestions = Planner.suggest(tasks: mine, agenda: model.display.agenda(on: day), day: day, notBefore: model.now)
        if suggestions.isEmpty { model.toast = Toast(text: "Não achei um buraco livre.") }
    }

    /// Nada é movido sem o "Confirmar".
    private var confirmBar: some View {
        HStack {
            Text("\(suggestions.count) sugestões em " + Format.short(suggestionDay ?? model.today))
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Button("Descartar") { suggestions = [] }.buttonStyle(PillStyle())
            Button("Confirmar") {
                for item in suggestions { model.schedule(item.taskID, at: item.start) }
                suggestions = []
            }
            .buttonStyle(PillStyle(filled: true))
        }
        .padding(12)
        .panel(TLLayout.blockRadius)
    }
}

private struct WeekGrid: View {
    @EnvironmentObject private var model: AppModel
    let days: [Day]
    let suggestionDay: Day?
    let suggestions: [Planner.Suggestion]

    var body: some View { grid }

    private var grid: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Color.clear.frame(width: 44, height: 1)
                ForEach(days, id: \.self) { day in
                    Text(Format.weekday(day) + " " + Format.number(day))
                        .font(.system(size: 12, weight: day == model.today ? .heavy : .regular))
                        .foregroundStyle(day == model.today ? TLColor.text : TLColor.muted)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.trailing, TLLayout.scrollGutter)
            ScrollViewReader { proxy in
                ScrollView {
                    HStack(alignment: .top, spacing: 4) {
                        hourLabels
                        ForEach(days, id: \.self) { day in
                            DayColumn(day: day, startHour: 7, endHour: 21, points: TLLayout.simplePoints, gutter: 0,
                                      suggestions: day == suggestionDay ? suggestions : [])
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.trailing, TLLayout.scrollGutter)
                }
                .task {
                    // espera o primeiro layout, senão o macOS ignora o scrollTo
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    proxy.scrollTo(NowAnchor.id, anchor: NowAnchor.unit)
                }
            }
        }
        .padding(10)
        .panel()
    }

    private var nowY: CGFloat {
        let minutes = model.now.timeIntervalSince(model.today.date(minute: 7 * 60)) / 60
        return CGFloat(min(max(minutes, 0), 14 * 60)) * TLLayout.simplePoints
    }

    private var hourLabels: some View {
        ZStack(alignment: .topTrailing) {
            ForEach(7...21, id: \.self) { hour in
                Text(String(format: "%02d:00", hour))
                    .font(.system(size: 10))
                    .foregroundStyle(TLColor.muted)
                    .offset(y: CGFloat((hour - 7) * 60) * TLLayout.simplePoints - 6)
            }
        }
        .frame(width: 44, height: CGFloat(14 * 60) * TLLayout.simplePoints, alignment: .topTrailing)
        .overlay(alignment: .top) { NowAnchor(y: nowY) }
    }
}
