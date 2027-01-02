import SwiftUI
import TasklineCore

/// Agenda no Mac (TL-80): um cabeçalho, Dia · Semana · Mês · Tarefas, coluna "Sem hora" à esquerda.
struct AgendaScreen: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @AppStorage("taskline.agenda.columnHidden") private var columnHidden = false
    @State private var offset = 0
    @State private var fullWeek = false
    @State private var suggestions: [Planner.Suggestion] = []
    @State private var suggestionDay: Day?
    @State private var closing = false
    /// Sobe quando "Dia" é tocado de novo: a grade volta ao agora.
    @State private var nowRequest = 0

    /// Abaixo disto a coluna recolhe sozinha.
    private static let narrow: CGFloat = 760

    private var tab: AgendaTab { studio.agendaTab }
    private var monday: Day { Planner.weekStart(model.today).adding(days: offset * 7) }
    private var days: [Day] { (0..<(fullWeek ? 7 : 5)).map { monday.adding(days: $0) } }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= Self.narrow
            VStack(alignment: .leading, spacing: 16) {
                header(wide: wide)
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                if tab == .list {
                    TasksView(host: model, trailing: TLLayout.scrollGutter)
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        if wide, !columnHidden {
                            column(wide: wide).frame(width: 232).padding(.trailing, 16)
                            Rectangle().fill(TLColor.line).frame(width: 1).padding(.trailing, 24)
                        }
                        calendar
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)
                }
            }
        }
    }

    private func header(wide: Bool) -> some View {
        HStack(spacing: 8) {
            Text("Agenda").font(.system(size: 22, weight: .bold)).tracking(-0.4)
                .fixedSize()
                .padding(.trailing, 8)
            period(wide: wide)
            Spacer(minLength: 8)
            picker
            options(wide: wide)
            Button("Nova tarefa") { model.startNewTask() }.buttonStyle(PillStyle(filled: true)).fixedSize()
        }
        .frame(height: 32)
        .foregroundStyle(TLColor.text)
    }

    @ViewBuilder private func period(wide: Bool) -> some View {
        switch tab {
        case .today:
            subtitle(Format.longDay(model.today))
        case .week:
            HStack(spacing: 4) {
                Button { move(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(AeliraButtonStyle(.quiet, compact: true)).accessibilityLabel("Semana anterior")
                subtitle(weekLabel(short: !wide))
                Button { move(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(AeliraButtonStyle(.quiet, compact: true)).accessibilityLabel("Próxima semana")
                if offset != 0 {
                    Button("Hoje") { move(-offset) }.buttonStyle(AeliraButtonStyle(.quiet, compact: true)).fixedSize()
                }
            }
        case .month:
            EmptyView()
        case .list:
            let open = model.snapshot.liveTasks.filter(\.isOpen).count
            subtitle(open == 1 ? "1 aberta" : "\(open) abertas")
        }
    }

    private func subtitle(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(TLColor.muted).lineLimit(1)
    }

    /// "28 dez – 1 jan"; apertado, "28–1 jan".
    private func weekLabel(short: Bool) -> String {
        let last = days.last ?? monday
        let end = HabitData.shortDay(last)
        guard short else { return HabitData.shortDay(monday) + " – " + end }
        return Format.number(monday) + "–" + end
    }

    /// Tocar "Dia" estando no Dia volta ao agora.
    private var picker: some View {
        let selection = Binding(get: { studio.agendaTab }, set: { (chosen: AgendaTab) in
            if chosen == .today, studio.agendaTab == .today { nowRequest += 1 }
            studio.agendaTab = chosen
        })
        return PillSegments("Agenda", selection: selection, options: AgendaTab.allCases) { $0.title }
            .fixedSize()
    }

    @ViewBuilder private func options(wide: Bool) -> some View {
        KMenu("Opções da Agenda") {
            var items: [KItem] = []
            if wide {
                items.append(KItem("Coluna “Sem hora”", checked: !columnHidden) { columnHidden.toggle() })
            }
            items.append(KItem("Card vivo", checked: model.livingCards) { model.livingCards.toggle() })
            items.append(KItem("Semana com 5 dias", checked: !fullWeek, separated: true) { fullWeek = false })
            items.append(KItem("Semana com 7 dias", checked: fullWeek) { fullWeek = true })
            if tab == .week, columnHidden || !wide {
                items.append(KItem("Sugerir encaixe", symbol: "wand.and.stars", separated: true) { suggest() })
            }
            return items
        } label: {
            Image(systemName: "ellipsis").frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .fixedSize()
    }

    private func column(wide: Bool) -> some View {
        TaskColumn(host: model, trailing: TLLayout.scrollGutter,
                   action: tab == .week ? ("Sugerir encaixe", { suggest() }) : nil,
                   unschedule: { items in
                       guard let id = model.draggedTask(items) else { return false }
                       model.patch(id, ["scheduled_at": .null])
                       return true
                   }, card: { ColumnTaskRow(task: $0) })
    }

    @ViewBuilder private var calendar: some View {
        switch tab {
        case .today:
            TodayView(closing: $closing, nowRequest: nowRequest)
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
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    let days: [Day]
    let suggestionDay: Day?
    let suggestions: [Planner.Suggestion]

    var body: some View { grid }

    private var grid: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 44, height: 1)
                ForEach(days, id: \.self) { day in
                    Text(Format.weekday(day) + " " + Format.number(day))
                        .font(.system(size: 12, weight: day == model.today ? .bold : .regular))
                        .foregroundStyle(day == model.today ? TLColor.accentText : TLColor.muted)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.trailing, TLLayout.scrollGutter)
            ScrollViewReader { proxy in
                ScrollView {
                    HStack(alignment: .top, spacing: 0) {
                        hourLabels
                        ForEach(days, id: \.self) { day in
                            DayColumn(day: day, startHour: 7, endHour: 21, points: TLLayout.simplePoints, gutter: 0,
                                      suggestions: day == suggestionDay ? suggestions : [])
                                .padding(.horizontal, 2)
                                .overlay(alignment: .leading) { Rectangle().fill(TLColor.line).frame(width: 1) }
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
