import SwiftUI
import TasklineCore

struct WeekView: View {
    @EnvironmentObject private var model: AppModel
    let showsMonth: Bool
    @State private var offset = 0
    @State private var fullWeek = false
    @State private var suggestions: [Planner.Suggestion] = []
    @State private var suggestionDay: Day?

    private var monday: Day { Planner.weekStart(model.today).adding(days: offset * 7) }
    private var days: [Day] { (0..<(fullWeek ? 7 : 5)).map { monday.adding(days: $0) } }
    @AppStorage("taskline.assignee.backlog") private var assignee = AssigneeScope.mine.stored
    private var unscheduled: [TaskItem] { model.snapshot.tasks.filter { $0.isOpen && $0.scheduledAt == nil } }
    private var scope: AssigneeScope { AssigneeScope(stored: assignee, fallback: .mine) }
    private var noTime: [TaskItem] { unscheduled.filter(scope.includes) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsMonth {
                MonthView(snapshot: model.display, today: model.today, actions: monthActions)
            } else {
                toolbar
                if !suggestions.isEmpty { confirmBar }
                HStack(alignment: .top, spacing: 14) {
                    inbox.frame(width: 220)
                    grid
                }
            }
        }
        .padding(20)
    }

    private var monthActions: MonthActions {
        MonthActions(
            open: { model.inspected = $0 },
            toggle: { id in if let task = model.snapshot.task(id) { model.toggleDone(task) } },
            join: { Open.web($0) },
            link: { id in model.localEvent(forID: id).flatMap { Open.meetingLink($0) } },
            details: { model.openedMeeting = $0 })
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Text("Semana de " + Format.short(monday)).font(.system(size: 22, weight: .bold)).tracking(-0.4)
            Spacer()
            Button { move(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(PillStyle())
            Button("Hoje") { move(-offset) }.buttonStyle(PillStyle())
            Button { move(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(PillStyle())
            PillSegments("Dias da semana", selection: $fullWeek, options: [false, true]) { $0 ? "7 dias" : "5 dias" }
            Button("Sugerir encaixe") { suggest() }.buttonStyle(PillStyle(filled: true))
        }
        .foregroundStyle(TLColor.text)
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
        suggestions = Planner.suggest(tasks: model.snapshot.tasks.filter(scope.includes), agenda: model.display.agenda(on: day),
                                      day: day, notBefore: model.now)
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

    private var inbox: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SectionTitle(text: "Sem hora", count: noTime.count)
                    .fixedSize()
                Spacer(minLength: 0)
                AssigneePill(tasks: unscheduled, stored: $assignee, fallback: .mine, shrinks: true)
            }
            ScrollView {
                VStack(spacing: 8) {
                    if noTime.isEmpty {
                        NoTimeNote(tasks: unscheduled, stored: $assignee)
                    }
                    ForEach(noTime) { TaskCard(task: $0, forceSimple: true) }
                }
                .padding(.trailing, TLLayout.scrollGutter)
            }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let id = model.draggedTask(items) else { return false }
            model.patch(id, ["scheduled_at": .null])
            return true
        }
    }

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

/// Lista "Sem hora" vazia: avisa quando é o filtro que está escondendo tarefas.
struct NoTimeNote: View {
    let tasks: [TaskItem]
    @Binding var stored: String

    var body: some View {
        if let note = AssigneeScope(stored: stored, fallback: .mine).hiddenNote(tasks) {
            VStack(alignment: .leading, spacing: 6) {
                EmptyNote(text: note)
                Button("Mostrar todas") { stored = AssigneeScope.all.stored }
                    .buttonStyle(AeliraButtonStyle())
            }
        } else {
            EmptyNote(text: "Inbox zerada.")
        }
    }
}
