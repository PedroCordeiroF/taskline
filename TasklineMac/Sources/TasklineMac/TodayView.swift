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
            BriefingCard()
            HabitStrip(host: model) { model.go(.habits) }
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
        let text = "\(doneToday) feitas · \(Format.hours(meetings)) compromissos · \(Format.hours(blocks)) em blocos · \(Format.hours(free)) livres"
        guard let habits = model.habitData?.summary(today), habits.total > 0 else { return text }
        return text + " · hábitos \(habits.done) de \(habits.total)"
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 14) {
            Text(Format.number(today)).font(.system(size: 46, weight: .heavy))
            VStack(alignment: .leading, spacing: 4) {
                Text(Format.monthLine(today)).font(.system(size: 15, weight: .bold))
                Text(summary).font(.system(size: 11)).foregroundStyle(TLColor.muted).lineLimit(1)
            }
            Spacer()
            PillToggle("Card vivo", isOn: $model.livingCards)
            let pending = model.snapshot.pendingProposals.count
            if pending > 0 {
                Button("\(pending) propostas") {
                    model.go(.list)
                    model.listTab = .proposals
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

    private var noTime: [TaskItem] {
        let shown = Set(urgent.visible.map(\.id) + urgent.hidden.map(\.id))
        return open.filter { task in
            task.scheduledAt == nil && !shown.contains(task.id) && (task.dueDate == nil || task.dueDate == today)
        }
    }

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
                Button("Começar agora") { model.startNow(first) }.buttonStyle(PillStyle(filled: true))
            } else {
                EmptyNote(text: "Nada urgente hoje.")
            }
        }
    }

    private var urgentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Urgentes e aguardando você", count: urgent.visible.count + urgent.hidden.count)
            if urgent.visible.isEmpty { EmptyNote(text: "Nada urgente hoje.") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach(showAll ? urgent.visible + urgent.hidden : urgent.visible) { TaskCard(task: $0) }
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
            SectionTitle(text: "Sem hora hoje", count: noTime.count)
            if noTime.isEmpty { EmptyNote(text: "Inbox zerada.") }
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
                    if conflicts > 0 { Text("\(conflicts) conflitos").font(.system(size: 12, weight: .bold)).foregroundStyle(TLColor.red) }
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
                    Text("Reuniões ocultas: o taskline não tem acesso ao Calendário.")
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
                    proxy.scrollTo(NowAnchor.id, anchor: NowAnchor.unit)
                }
            }
        }
        .padding(14)
        .panel()
    }
}

struct BriefingCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let briefing = model.snapshot.briefing(model.today) {
            Button { model.showBriefing = true } label: {
                HStack(spacing: 10) {
                    Text("Briefing 07:00").font(.system(size: 14, weight: .bold))
                    Text(briefing.isNew ? "novo" : "lido")
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .foregroundStyle(briefing.isNew ? TLColor.ink : TLColor.muted)
                        .background(briefing.isNew ? TLColor.butter : TLColor.card2, in: Capsule())
                    Text(briefing.payload.summary ?? "").font(.system(size: 12)).foregroundStyle(TLColor.muted).lineLimit(1)
                    Spacer()
                    Text("Abrir →").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(TLColor.text)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(TLColor.butter.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(TLColor.butter.opacity(0.7)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
