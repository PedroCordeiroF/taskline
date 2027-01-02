#if canImport(SwiftUI)
import SwiftUI

/// Lado do quadrado e verbo do rodapé: o iPhone pede alvo de toque maior.
private enum HabitMetrics {
    #if os(iOS)
    static let cell: CGFloat = 44
    static let phone = true
    #else
    static let cell: CGFloat = 32
    static let phone = false
    #endif
    static let list: CGFloat = 560
}

/// Um dia de um hábito: hoje marca na hora; dia passado abre o editor (TL-86).
private struct HabitDayCell<Host: HabitHost & ObservableObject>: View {
    var themed = Themed()
    @ObservedObject var host: Host
    let habit: Habit
    let day: Day
    @State private var editing = false

    var body: some View {
        if let data = host.habitData {
            cell(data)
        }
    }

    private func cell(_ data: HabitData) -> some View {
        let state = data.state(habit, day, today: host.today)
        let number = String(Int(day.value.suffix(2)) ?? 0)
        return Button {
            if day == host.today { host.tapHabitCell(habit, on: day) } else { editing = true }
        } label: {
            HabitCell(state: state, color: TLColor.project(habit.color), number: number)
                .overlay {
                    if editing {
                        RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(TLColor.accentSoft, lineWidth: 3).padding(-3)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(day > host.today)
        .frame(maxWidth: HabitMetrics.cell)
        .help(HabitData.longDay(day))
        .accessibilityLabel("\(HabitData.longDay(day)), \(state.label)")
        // captura de tela: abre o editor de ontem no primeiro hábito
        .onAppear {
            if SmokeHarness.bool("smokeHabitDay"), day == host.today.adding(days: -1), data.active.first?.id == habit.id {
                editing = true
            }
        }
        .popover(isPresented: $editing, arrowEdge: .bottom) {
            HabitDayEditor(host: host, habit: habit, day: day) { editing = false }
        }
    }
}

/// Popover no Mac, folha da altura do conteúdo no iPhone.
private struct HabitDayEditor<Host: HabitHost & ObservableObject>: View {
    var themed = Themed()
    @ObservedObject var host: Host
    let habit: Habit
    let day: Day
    let close: () -> Void
    @State private var height: CGFloat = 260

    var body: some View {
        if let data = host.habitData {
            content(data)
                .padding(16)
                .foregroundStyle(TLColor.text)
                #if os(macOS)
                .frame(width: 264, alignment: .leading)
                .background(TLColor.card)
                #else
                .padding(.top, 8)
                .background(GeometryReader { geo in
                    Color.clear
                        .onAppear { height = geo.size.height }
                        .onChange(of: geo.size.height) { _, value in height = value }
                })
                .frame(maxHeight: .infinity, alignment: .top)
                .presentationCompactAdaptation(.sheet)
                .presentationDetents([.height(height)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(24)
                .presentationBackground(TLColor.card)
                #endif
        }
    }

    private func content(_ data: HabitData) -> some View {
        let done = data.isDone(habit, day), skipped = data.isSkipped(habit, day), due = data.isDue(habit, day)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(habit.name).font(.system(size: 15, weight: .semibold))
                Text(HabitData.longDay(day)).font(.system(size: 12)).foregroundStyle(TLColor.muted)
            }
            if !due {
                Text("Não previsto").font(.system(size: 13)).foregroundStyle(TLColor.muted)
                action(done ? "Desmarcar" : "Marcar mesmo assim") { host.tapHabit(habit, on: day) }
            } else {
                if habit.kind == .count {
                    HStack(spacing: 12) {
                        step("−", "Diminuir") { host.adjustHabit(habit, by: -1, on: day) }
                        Text("\(data.value(habit, day))/\(data.target(habit, day)) \(habit.unit ?? "")")
                            .font(.system(size: 17, weight: .semibold).monospacedDigit())
                            .frame(maxWidth: .infinity)
                        step("+", "Aumentar") { host.adjustHabit(habit, by: 1, on: day) }
                    }
                    if !done { action("Completar o dia") { host.tapHabit(habit, on: day) } }
                } else {
                    action(done ? "Desmarcar" : "Marcar como feito") { host.tapHabit(habit, on: day) }
                }
                Button(skipped ? "Tirar folga" : "Folga neste dia") { host.toggleSkip(habit, on: day) }
                    .buttonStyle(AeliraButtonStyle(.quiet))
                    .frame(maxWidth: .infinity)
                previews(data, done: done, skipped: skipped)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func previews(_ data: HabitData, done: Bool, skipped: Bool) -> some View {
        let lines = [done ? nil : data.streakPreview(habit, day, skip: false, today: host.today),
                     done || skipped ? nil : data.streakPreview(habit, day, skip: true, today: host.today)].compactMap { $0 }
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(lines, id: \.self) { Text($0) }
            }
            .font(.system(size: 12)).foregroundStyle(TLColor.muted)
        }
    }

    /// Principal na folha do iPhone; no Mac a tela já tem a sua ("+ Novo hábito").
    private func action(_ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) { Text(title).frame(maxWidth: .infinity) }
            .buttonStyle(AeliraButtonStyle(filled: HabitMetrics.phone))
    }

    private func step(_ symbol: String, _ label: String, run: @escaping () -> Void) -> some View {
        Button(symbol, action: run)
            .buttonStyle(AeliraButtonStyle())
            .accessibilityLabel(label)
    }
}

/// O mês de um hábito, começando na segunda.
struct HabitMonthGrid<Host: HabitHost & ObservableObject>: View {
    var themed = Themed()
    @ObservedObject var host: Host
    let habit: Habit
    /// Qualquer dia do mês mostrado.
    let month: Day

    var body: some View {
        let days = HabitData.month(of: month)
        let blanks = HabitData.weekday(days[0]) - 1
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(maximum: HabitMetrics.cell), spacing: 4), count: 7),
                  alignment: .leading, spacing: 4) {
            ForEach(0..<(blanks + days.count), id: \.self) { index in
                if index < blanks {
                    Color.clear.aspectRatio(1, contentMode: .fit)
                } else {
                    HabitDayCell(host: host, habit: habit, day: days[index - blanks]).id(days[index - blanks].value)
                }
            }
        }
        .frame(maxWidth: 7 * HabitMetrics.cell + 24)
    }
}

/// Nome, cor e sequência atual: a mesma linha na semana e no mês.
private struct HabitTitle: View {
    var themed = Themed()
    let data: HabitData
    let habit: Habit
    let today: Day
    let open: () -> Void

    var body: some View {
        let streak = data.streakText(habit, today: today)
        Button(action: open) {
            HStack(spacing: 8) {
                Circle().fill(TLColor.project(habit.color)).frame(width: 8, height: 8)
                Text(habit.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 8)
                if let streak { Text(streak).font(.system(size: 12)).foregroundStyle(TLColor.muted).fixedSize() }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([habit.name, streak].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }
}

/// Uma linha dos 7 dias.
private struct HabitWeekRow<Host: HabitHost & ObservableObject>: View {
    var themed = Themed()
    @ObservedObject var host: Host
    let habit: Habit
    let days: [Day]
    let open: (HabitRoute) -> Void
    @State private var hover = false

    var body: some View {
        if let data = host.habitData {
            row(data)
        }
    }

    private func row(_ data: HabitData) -> some View {
        let done = days.filter { data.isDone(habit, $0) }.count
        let booked = data.log(habit.id, host.today)?.blockStart != nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                HabitTitle(data: data, habit: habit, today: host.today) { open(.day(habit.id)) }
                if hover {
                    Group {
                        Button(data.isSkipped(habit, host.today) ? "Tirar folga" : "Folga") { host.toggleSkip(habit) }
                        Button(booked ? "Tirar horário" : "Reservar") { host.toggleBooking(habit) }
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 12, weight: .semibold))
                }
            }
            .frame(minHeight: 20)
            HStack(spacing: 8) {
                ForEach(days, id: \.value) { day in HabitDayCell(host: host, habit: habit, day: day) }
                if !HabitMetrics.phone {
                    Spacer(minLength: 8)
                    Text("\(done) de 7").font(.system(size: 12).monospacedDigit()).foregroundStyle(TLColor.muted).fixedSize()
                }
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu { HabitMenu(host: host, habit: habit, open: open) }
    }
}

/// Os meses lado a lado (dois no Mac, um no iPhone): usado na tela Hábitos e em Métricas.
public struct HabitMonthCards<Host: HabitHost & ObservableObject>: View {
    var themed = Themed()
    @ObservedObject private var host: Host
    private let month: Day?
    @State private var route: HabitRoute?

    public init(host: Host, month: Day? = nil) {
        self.host = host
        self.month = month
    }

    private var width: CGFloat { 7 * HabitMetrics.cell + 24 }

    public var body: some View {
        if let data = host.habitData, !data.active.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: HabitMetrics.phone ? 260 : width, maximum: width),
                                             spacing: 32, alignment: .top)],
                          alignment: .leading, spacing: 24) {
                    ForEach(data.active) { habit in
                        VStack(alignment: .leading, spacing: 8) {
                            HabitTitle(data: data, habit: habit, today: host.today) { route = .day(habit.id) }
                            HabitMonthGrid(host: host, habit: habit, month: month ?? host.today)
                        }
                    }
                }
                HabitLegend()
            }
            .foregroundStyle(TLColor.text)
            .habitSheet(host: host, route: $route)
        }
    }
}

/// A tela Hábitos: 7 dias ou mês, navegando para trás. O conteúdo entra numa rolagem de quem chama.
public struct HabitsBoard<Host: HabitHost & ObservableObject>: View {
    var themed = Themed()
    @ObservedObject private var host: Host
    @State private var month = false
    /// Quantos períodos antes do atual (0 ou negativo).
    @State private var offset = 0
    @State private var route: HabitRoute?

    public init(host: Host) {
        self.host = host
        _month = State(initialValue: SmokeHarness.bool("smokeMonth"))
    }

    private var days: [Day] {
        let end = host.today.adding(days: offset * 7)
        return (0..<7).map { end.adding(days: $0 - 6) }
    }

    private var shownMonth: Day { HabitData.monthStart(host.today, shifted: offset) }

    private var periodTitle: String {
        guard month else { return HabitData.shortDay(days[0]) + " – " + HabitData.shortDay(days[6]) }
        let number = Int(shownMonth.value.dropFirst(5).prefix(2)) ?? 1
        let name = HabitData.monthNames[max(0, min(11, number - 1))]
        return name.prefix(1).uppercased() + name.dropFirst() + " de " + String(shownMonth.value.prefix(4))
    }

    public var body: some View {
        if let data = host.habitData {
            VStack(alignment: .leading, spacing: 16) {
                header
                if data.localOnly == true {
                    Label("Guardados só neste aparelho: o seu banco ainda não tem a parte de Hábitos (migração 002).",
                          systemImage: "internaldrive")
                        .font(.system(size: 12)).foregroundStyle(TLColor.warn)
                }
                if data.active.isEmpty {
                    Text("Nenhum hábito ainda. Crie o primeiro: ele volta sozinho e nunca vira atraso.")
                        .font(.system(size: 13)).foregroundStyle(TLColor.muted)
                } else {
                    period
                    if month {
                        HabitMonthCards(host: host, month: shownMonth)
                    } else {
                        week(data)
                        HabitLegend()
                    }
                    Text((HabitMetrics.phone ? "Toque" : "Clique") + " num dia para corrigir. Folga não conta contra você e nada vira atraso.")
                        .font(.system(size: 11)).foregroundStyle(TLColor.muted)
                }
            }
            .frame(maxWidth: HabitMetrics.list, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(TLColor.text)
            .habitSheet(host: host, route: $route)
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Carregando os hábitos…").font(.system(size: 13)).foregroundStyle(TLColor.muted)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Hábitos").font(.system(size: 22, weight: .bold)).tracking(-0.4).lineLimit(1)
            Spacer(minLength: 4)
            PillSegments("Período", selection: Binding(get: { month }, set: { month = $0; offset = 0 }),
                         options: [false, true]) { $0 ? "Mês" : "7 dias" }
            Button { route = .new } label: {
                Text("+ Novo hábito")
                    .font(.system(size: 12, weight: .bold))
                    .lineLimit(1)
                    .foregroundStyle(TLColor.onAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(TLColor.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var period: some View {
        HStack(spacing: 8) {
            arrow("chevron.left", "Período anterior") { offset -= 1 }
            Text(periodTitle).font(.system(size: 13, weight: .semibold).monospacedDigit()).frame(minWidth: 132)
            arrow("chevron.right", "Próximo período") { offset += 1 }
                .disabled(offset >= 0)
                .opacity(offset >= 0 ? 0.35 : 1)
            if offset != 0 {
                Button("Hoje") { offset = 0 }.buttonStyle(AeliraButtonStyle(.quiet))
            }
        }
    }

    private func arrow(_ symbol: String, _ label: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Cabeçalho dos dias mostrados e uma linha por hábito, só com filetes.
    private func week(_ data: HabitData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ForEach(days, id: \.value) { day in
                    Text(HabitData.weekdayNames[HabitData.weekday(day) - 1])
                        .font(.system(size: 11, weight: day == host.today ? .semibold : .regular))
                        .foregroundStyle(day == host.today ? TLColor.text : TLColor.muted)
                        .frame(maxWidth: HabitMetrics.cell)
                }
            }
            .padding(.bottom, 4)
            ForEach(data.active) { habit in
                Hairline()
                HabitWeekRow(host: host, habit: habit, days: days) { route = $0 }
                    .id(habit.id)
            }
            Hairline()
        }
    }
}
#endif
