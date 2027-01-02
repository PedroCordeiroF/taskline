import SwiftUI
import TasklineCore

struct TodayView: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    @Binding var closing: Bool
    var nowRequest = 0
    @State private var habitsOpen = false
    @State private var note = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var today: Day { model.today }
    private var agenda: [AgendaItem] { model.display.agenda(on: today) }

    var body: some View {
        agendaDay
            .sheet(isPresented: $closing) { closeSheet }
    }

    private var doneToday: Int {
        model.snapshot.liveTasks.filter { $0.status == .done && $0.completedAt.map { Day(date: $0) } == today }.count
    }

    private var closeSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fechar o dia").font(.title2.bold())
            Text("\(doneToday) \(doneToday == 1 ? "concluída" : "concluídas"). Nada é movido sozinho.").foregroundStyle(TLColor.muted)
            ScrollView { HabitCloseList(host: model) }
                .frame(maxHeight: 260)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Uma nota para amanhã (opcional)", text: $note, axis: .vertical).lineLimit(3...6)
                // mostra o que já foi salvo: apagar o texto aqui apaga a nota
                .onAppear { note = model.snapshot.reviews.first { $0.date == today }?.note ?? "" }
            HStack {
                Spacer()
                Button("Cancelar") { closing = false }.buttonStyle(AeliraButtonStyle(.quiet)).keyboardShortcut(.cancelAction)
                Button("Fechar o dia") {
                    model.perform([.closeDay(date: today, note: String(note.prefix(2000)))])
                    model.toast = Toast(text: HabitCloseList.closedText(model))
                    closing = false
                    note = ""
                }
                .buttonStyle(AeliraButtonStyle(filled: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    // MARK: agenda

    private var outside: Int {
        let window = Planner.workday(today)
        return agenda.filter { $0.end <= window.start || $0.start >= window.end }.count
    }

    private var busy: Int {
        IntervalUnion.minutes(IntervalUnion.busy(agenda, in: Planner.workday(today)))
    }

    private var total: Int { max(Int(Planner.workday(today).duration / 60), 1) }

    /// Uma linha de 32 com o estado do dia, e a barra de ocupação.
    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 16) {
                (Text(Format.hours(busy)).bold().foregroundStyle(TLColor.text)
                    + Text(" de \(Format.hours(total)) ocupadas").foregroundStyle(TLColor.muted))
                    .lineLimit(1)
                let conflicts = OverlapLayout.conflictCount(agenda)
                if conflicts > 0 {
                    Text(conflicts == 1 ? "1 conflito" : "\(conflicts) conflitos")
                        .fontWeight(.semibold).foregroundStyle(TLColor.red).lineLimit(1)
                }
                if outside > 0 { Text("\(outside) fora de 08–19h").foregroundStyle(TLColor.muted).lineLimit(1) }
                habits
                if model.calendarDenied {
                    Text("Reuniões ocultas: sem acesso ao Calendário.").foregroundStyle(TLColor.muted).lineLimit(1)
                        .help("Libere o Calendário para o Kuroe nos Ajustes do Sistema.")
                }
                Spacer(minLength: 0)
                Button("Fechar o dia") { closing = true }.buttonStyle(AeliraButtonStyle(.quiet, compact: true)).fixedSize()
            }
            .font(.system(size: 13))
            .frame(height: 32)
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
        }
    }

    @ViewBuilder private var habits: some View {
        if let data = model.habitData, !data.todays(today).isEmpty {
            let count = data.summary(today)
            Button { habitsOpen = true } label: {
                Label("Hábitos \(count.done)/\(count.total)", systemImage: "checkmark.circle")
                    .foregroundStyle(TLColor.muted)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .popover(isPresented: $habitsOpen, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    ScrollView { HabitCloseList(host: model) }
                        .frame(maxHeight: 320)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Ver todos") {
                        habitsOpen = false
                        model.studio.showHabits()
                    }
                    .buttonStyle(AeliraButtonStyle(.quiet, compact: true))
                }
                .padding(14)
                .frame(width: 280)
            }
        }
    }

    private var agendaDay: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 8) {
                summary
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
                .onChange(of: nowRequest) { _, _ in
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                        proxy.scrollTo(NowAnchor.id, anchor: NowAnchor.unit)
                    }
                }
            }
        }
    }
}
