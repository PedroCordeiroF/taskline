import SwiftUI
import TasklineCore

struct TodayView: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    @Binding var closing: Bool
    @State private var note = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var today: Day { model.today }
    private var agenda: [AgendaItem] { model.display.agenda(on: today) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HabitStrip(host: model) { model.studio.showHabits() }
            agendaPanel
        }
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

    private var agendaPanel: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionTitle(text: "Onde cabe · hoje")
                    Spacer()
                    PillToggle("Card vivo", isOn: $model.livingCards)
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
