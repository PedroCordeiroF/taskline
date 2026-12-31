import SwiftUI
import TasklineCore

struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showAll = false
    @State private var closing = false
    @State private var note = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var today: Day { model.today }
    private var agenda: [AgendaItem] { model.display.agenda(on: today) }
    private var open: [TaskItem] { model.snapshot.tasks.filter(\.isOpen) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            topBar
            HabitStrip(host: model) { model.go(.agenda, agenda: .habits) }
            GeometryReader { geo in
                HStack(alignment: .top, spacing: 20) {
                    leftColumn.frame(width: max((geo.size.width - 20) * 0.54, 200))
                    agendaPanel
                }
            }
        }
        .padding(20)
        .sheet(isPresented: $closing) { closeSheet }
    }

    // MARK: topo

    private var doneToday: Int {
        model.snapshot.liveTasks.filter { $0.status == .done && $0.completedAt.map { Day(date: $0) } == today }.count
    }

    private var summary: String {
        let window = Planner.workday(today)
        let meetings = IntervalUnion.minutes(IntervalUnion.busy(agenda.filter { $0.kind == .meeting }, in: window))
        let blocks = IntervalUnion.minutes(IntervalUnion.busy(agenda.filter { $0.kind == .task }, in: window))
        let free = IntervalUnion.minutes(IntervalUnion.free(agenda, in: window))
        let text = "\(doneToday) \(doneToday == 1 ? "feita" : "feitas") · \(Format.hours(meetings)) compromissos · \(Format.hours(blocks)) em blocos · \(Format.hours(free)) livres"
        guard let habits = model.habitData?.summary(today), habits.total > 0 else { return text }
        return text + " · hábitos \(habits.done) de \(habits.total)"
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 14) {
            Text(Format.number(today)).font(.system(size: 46, weight: .semibold, design: .serif))
            VStack(alignment: .leading, spacing: 4) {
                Text(Format.monthLine(today)).font(.system(size: 15, weight: .bold))
                Text(summary).font(.system(size: 11)).foregroundStyle(TLColor.muted).lineLimit(1)
            }
            Spacer()
            PillToggle("Card vivo", isOn: $model.livingCards)
            let pending = model.snapshot.pendingProposals.count
            if pending > 0 {
                Button("\(pending) propostas") {
                    model.go(.home)
                }
                .buttonStyle(PillStyle())
            }
            Button("Fechar o dia") { closing = true }.buttonStyle(PillStyle())
        }
        .foregroundStyle(TLColor.text)
    }

    private var closeSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fechar o dia").font(.title2.bold())
            Text("\(doneToday) concluídas. Nada é movido sozinho.").foregroundStyle(TLColor.muted)
            ScrollView { HabitCloseList(host: model) }
                .frame(maxHeight: 260)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Uma nota para amanhã (opcional)", text: $note, axis: .vertical).lineLimit(3...6)
            HStack {
                Spacer()
                Button("Cancelar") { closing = false }.keyboardShortcut(.cancelAction)
                Button("Fechar o dia") {
                    model.perform([.closeDay(date: today, note: String(note.prefix(2000)))])
                    model.toast = Toast(text: HabitCloseList.closedText(model))
                    closing = false
                    note = ""
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    // MARK: coluna esquerda

    private var urgent: (visible: [TaskItem], hidden: [TaskItem]) {
        Urgency.urgent(model.snapshot.tasks, today: today)
    }

    /// A tarefa já destacada em "Agora · livre" não se repete logo abaixo.
    private var featured: TaskItem? {
        guard let current else { return urgent.visible.first }
        guard current.kind == .task else { return nil }
        return (urgent.visible + urgent.hidden).first { "task:" + $0.id.uuidString == current.id }
    }

    @AppStorage("taskline.assignee.backlog") private var assignee = AssigneeScope.mine.stored

    private var unscheduled: [TaskItem] {
        let shown = Set(urgent.visible.map(\.id) + urgent.hidden.map(\.id))
        return open.filter { task in
            task.scheduledAt == nil && !shown.contains(task.id) && (task.dueDate == nil || task.dueDate == today)
        }
    }

    private var noTime: [TaskItem] { unscheduled.filter(AssigneeScope(stored: assignee, fallback: .mine).includes) }

    private var leftColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                nowSection
                urgentSection
                noTimeSection
            }
            .padding(.trailing, TLLayout.scrollGutter)
        }
    }

    private var current: AgendaItem? {
        agenda.first { $0.start <= model.now && model.now < $0.end }
    }

    @ViewBuilder private var nowSection: some View {
        let next = agenda.map(\.start).filter { $0 > model.now }.min()
        if let current {
            SectionTitle(text: "Agora · " + Format.time(model.now) + " / até " + Format.time(current.end))
            if current.kind == .task, let task = model.snapshot.task(UUID(uuidString: String(current.id.dropFirst(5)))) {
                TaskCard(task: task)
            } else {
                AgendaBlock(item: current, conflict: false, height: 80)
            }
        } else {
            SectionTitle(text: next.map { "Agora · livre até " + Format.time($0) } ?? "Agora · livre")
            if let first = urgent.visible.first {
                TaskCard(task: first)
                Button("Começar agora") { model.startNow(first) }.buttonStyle(AeliraButtonStyle(.primary))
            } else {
                EmptyNote(text: "Nada urgente hoje.")
            }
        }
    }

    private var urgentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            let list = (showAll ? urgent.visible + urgent.hidden : urgent.visible).filter { $0.id != featured?.id }
            SectionTitle(text: "Urgentes e aguardando você",
                         count: urgent.visible.count + urgent.hidden.count - (featured == nil ? 0 : 1))
            if list.isEmpty { EmptyNote(text: featured == nil ? "Nada urgente hoje." : "Nada além da tarefa acima.") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach(list) { TaskCard(task: $0) }
            }
            if !urgent.hidden.isEmpty {
                Button(showAll ? "ver menos" : "ver todas") { showAll.toggle() }.buttonStyle(PillStyle())
            }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let id = model.draggedTask(items) else { return false }
            model.patch(id, ["pinned": .bool(true)])
            return true
        }
    }

    private var noTimeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SectionTitle(text: "Sem hora hoje", count: noTime.count)
                    .fixedSize()
                Spacer(minLength: 0)
                AssigneePill(tasks: unscheduled, stored: $assignee, fallback: .mine, shrinks: true)
            }
            if noTime.isEmpty { NoTimeNote(tasks: unscheduled, stored: $assignee) }
            ForEach(noTime) { TaskCard(task: $0, forceSimple: true) }
        }
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            guard let id = model.draggedTask(items) else { return false }
            model.patch(id, ["scheduled_at": .null, "due_date": .day(today), "pinned": .bool(false)])
            return true
        }
    }

    // MARK: agenda

    private var outside: Int {
        let window = Planner.workday(today)
        return agenda.filter { $0.end <= window.start || $0.start >= window.end }.count
    }

    private var agendaPanel: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionTitle(text: "Onde cabe · hoje")
                    Spacer()
                    let conflicts = OverlapLayout.conflictCount(agenda)
                    if conflicts > 0 { Text(conflicts == 1 ? "1 conflito" : "\(conflicts) conflitos").font(.system(size: 12, weight: .bold)).foregroundStyle(TLColor.red) }
                    if outside > 0 { Text("\(outside) fora de 08–19h").font(.system(size: 11)).foregroundStyle(TLColor.muted) }
                    Button("Agora") {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                            proxy.scrollTo(NowAnchor.id, anchor: NowAnchor.unit)
                        }
                    }
                    .buttonStyle(PillStyle())
                    .help("Voltar ao horário atual")
                }
                if model.calendarDenied {
                    Text("Reuniões ocultas: o Kuroe não tem acesso ao Calendário.")
                        .font(.system(size: 11)).foregroundStyle(TLColor.muted)
                }
                ScrollView {
                    DayColumn(day: today, startHour: 8, endHour: 19,
                              points: model.livingCards ? TLLayout.livingPoints : TLLayout.simplePoints)
                        .padding(.vertical, 10)
                        .padding(.trailing, TLLayout.scrollGutter)
                }
                .task {
                    // espera o primeiro layout, senão o macOS ignora o scrollTo
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    // abre numa hora cheia, sem cortar o primeiro bloco
                    proxy.scrollTo(NowAnchor.startID, anchor: .top)
                }
            }
        }
        .padding(14)
        .panel()
    }
}
