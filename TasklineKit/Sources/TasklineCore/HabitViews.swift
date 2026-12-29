#if canImport(SwiftUI)
import SwiftUI

// Telas de Hábitos, iguais no Mac e no iPhone. As regras ficam em Habits.swift e HabitActions.swift.

/// Folha aberta a partir de um hábito.
public enum HabitRoute: Identifiable, Hashable {
    case day(UUID)
    case edit(UUID)
    case new

    public var id: String {
        switch self {
        case .day(let id): return "day:" + id.uuidString
        case .edit(let id): return "edit:" + id.uuidString
        case .new: return "new"
        }
    }
}

/// Anel do dia: enche com o progresso e vira um visto quando está feito.
public struct HabitRing: View {
    private let progress: Double
    private let done: Bool
    private let skipped: Bool
    private let color: Color
    private let ink: Color
    private let size: CGFloat

    public init(progress: Double, done: Bool, skipped: Bool, color: Color, ink: Color = TLColor.text, size: CGFloat = 22) {
        self.progress = progress
        self.done = done
        self.skipped = skipped
        self.color = color
        self.ink = ink
        self.size = size
    }

    public var body: some View {
        ZStack {
            if done {
                Circle().fill(color)
                Image(systemName: "checkmark").font(.system(size: size * 0.45, weight: .heavy)).foregroundStyle(TLColor.ink)
            } else {
                Circle().stroke(ink.opacity(0.25), lineWidth: 3)
                Circle().trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if skipped {
                    Image(systemName: "minus").font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(ink)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Selo manteiga de um evento que terminou: só sugere.
public struct HabitSeal: View {
    private let time: String

    public init(time: String) { self.time = time }

    public var body: some View {
        Text("Terminou \(time) · marcar?")
            .font(.system(size: 11, weight: .bold))
            .lineLimit(1)
            .foregroundStyle(TLColor.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(TLColor.butter, in: Capsule())
    }
}

/// As ações de um hábito, no clique direito (Mac) ou no toque longo (iPhone).
private struct HabitMenu<Host: HabitHost & ObservableObject>: View {
    @ObservedObject var host: Host
    let habit: Habit
    let open: (HabitRoute) -> Void

    var body: some View {
        if let data = host.habitData {
            if let start = data.log(habit.id, host.today)?.blockStart {
                Button("Tirar da agenda (\(host.habitTime(start)))") { host.toggleBooking(habit) }
            } else if data.isDue(habit, host.today) {
                Button("Reservar horário · \(habit.suggestedMin) min") { host.toggleBooking(habit) }
            }
            Button(data.isSkipped(habit, host.today) ? "Cancelar folga de hoje" : "Folga hoje") { host.toggleSkip(habit) }
            if let event = host.habitSuggestion(habit) {
                Button("Ignorar sugestão das \(host.habitTime(event.end))") { host.dismissSuggestions(habit) }
            }
            Divider()
            Button("Histórico") { open(.day(habit.id)) }
            Button("Editar") { open(.edit(habit.id)) }
        }
    }
}

/// Mac: a pílula enche na cor do hábito. Um clique marca; o clique direito traz o resto.
private struct HabitPill<Host: HabitHost & ObservableObject>: View {
    @ObservedObject var host: Host
    let habit: Habit
    let open: (HabitRoute) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let data = host.habitData {
            pill(data)
        }
    }

    private func pill(_ data: HabitData) -> some View {
        let day = host.today
        let progress = data.progress(habit, day)
        let event = host.habitSuggestion(habit)
        let color = TLColor.project(habit.color)
        return Button {
            if event != nil { host.acceptSuggestion(habit) } else { host.tapHabit(habit) }
        } label: {
            label(data, event: event, ink: TLColor.text)
                // um só desenho: o preenchimento suave fica atrás do texto, recortado pela cápsula (M11)
                .background(alignment: .leading) {
                    GeometryReader { geo in
                        Rectangle().fill(color.opacity(0.42)).frame(width: geo.size.width * progress)
                    }
                }
                .background(TLColor.card)
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(event == nil ? TLColor.edge : TLColor.butter, lineWidth: event == nil ? 1 : 2))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: progress)
        .contextMenu { HabitMenu(host: host, habit: habit, open: open) }
        .help(habit.name + " · " + data.cadence(habit))
        .accessibilityLabel(habit.name + ", " + (event.map { "terminou \(host.habitTime($0.end)), marcar?" }
                            ?? data.todayText(habit, day)))
    }

    private func label(_ data: HabitData, event: LocalEvent?, ink: Color) -> some View {
        let day = host.today
        let short = data.shortText(habit, day)
        return HStack(spacing: 8) {
            HabitRing(progress: data.progress(habit, day), done: data.isDone(habit, day),
                      skipped: data.isSkipped(habit, day), color: TLColor.project(habit.color), ink: ink)
            Text(habit.name).font(.system(size: 13, weight: .bold)).lineLimit(1)
            if let event {
                HabitSeal(time: host.habitTime(event.end))
            } else if !short.isEmpty {
                Text("· " + short).font(.system(size: 12)).lineLimit(1)
            }
        }
        .foregroundStyle(ink)
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .frame(height: 36)
        .fixedSize()
    }
}

/// Mac: a faixa "Hábitos de hoje", no topo da tela Hoje.
public struct HabitStrip<Host: HabitHost & ObservableObject>: View {
    @ObservedObject private var host: Host
    private let seeAll: () -> Void
    @State private var route: HabitRoute?

    public init(host: Host, seeAll: @escaping () -> Void) {
        self.host = host
        self.seeAll = seeAll
    }

    public var body: some View {
        if let data = host.habitData, !data.todays(host.today).isEmpty {
            strip(data)
                .habitSheet(host: host, route: $route)
        }
    }

    #if os(iOS)
    private static var hint: String { "Segure: opções" }
    #else
    private static var hint: String { "Clique direito: horário, folga e mais" }
    #endif

    private func strip(_ data: HabitData) -> some View {
        let list = data.todays(host.today)
        let summary = data.summary(host.today)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Hábitos de hoje").font(.system(size: 14, weight: .bold))
                Text("\(summary.done) de \(summary.total)").font(.system(size: 12)).foregroundStyle(TLColor.muted)
                Spacer()
                Text(summary.total > 0 && summary.done == summary.total
                     ? "Tudo marcado por hoje. Bom ritmo." : Self.hint)
                    .font(.system(size: 11)).foregroundStyle(TLColor.muted).lineLimit(1)
                Button("Ver todos", action: seeAll)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(list.prefix(6)) { habit in
                        HabitPill(host: host, habit: habit) { route = $0 }
                    }
                    if list.count > 6 {
                        Button("+\(list.count - 6)", action: seeAll)
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .overlay(Capsule().strokeBorder(TLColor.edge))
                    }
                }
                .padding(1)
            }
        }
        .foregroundStyle(TLColor.text)
    }
}

/// Início do iPhone: pílulas numa faixa leve; um toque marca, toque longo abre as opções.
public struct HabitPillRow<Host: HabitHost & ObservableObject>: View {
    @ObservedObject private var host: Host
    private let seeAll: () -> Void
    @State private var route: HabitRoute?

    public init(host: Host, seeAll: @escaping () -> Void) {
        self.host = host
        self.seeAll = seeAll
    }

    public var body: some View {
        if let data = host.habitData, !data.todays(host.today).isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(data.todays(host.today)) { habit in
                        HabitPill(host: host, habit: habit) { route = $0 }
                            .frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, 1)
            }
            #if os(iOS)
            .sensoryFeedback(.impact(weight: .light), trigger: data.summary(host.today).done)
            #endif
            .habitSheet(host: host, route: $route)
        } else {
            Button("Hábitos · ver todos", action: seeAll).buttonStyle(AeliraButtonStyle(.quiet))
        }
    }
}

/// Início do Mac: os últimos 7 dias de cada hábito de hoje.
public struct HabitWeek<Host: HabitHost & ObservableObject>: View {
    @ObservedObject private var host: Host
    private let fill: Bool
    private let seeAll: () -> Void
    @State private var route: HabitRoute?

    public init(host: Host, fill: Bool, seeAll: @escaping () -> Void) {
        self.host = host
        self.fill = fill
        self.seeAll = seeAll
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let data = host.habitData
            let list = data?.todays(host.today) ?? []
            HStack(spacing: 8) {
                Text("Hábitos").font(.system(size: 14, weight: .bold))
                if let summary = data?.summary(host.today), summary.total > 0 {
                    Text("hoje: \(summary.done) de \(summary.total)")
                        .font(.system(size: 12)).foregroundStyle(TLColor.muted)
                }
                Spacer()
                Button("Ver todos", action: seeAll)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
            }
            if let data, !list.isEmpty {
                ForEach(list.prefix(3)) { habit in line(data, habit) }
            } else {
                Text("Nenhum hábito para hoje.").font(.callout).foregroundStyle(TLColor.muted).frame(minHeight: 40)
            }
        }
        .foregroundStyle(TLColor.text)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
        .glass()
        .habitSheet(host: host, route: $route)
    }

    private func line(_ data: HabitData, _ habit: Habit) -> some View {
        let days = (0..<7).reversed().map { host.today.adding(days: -$0) }
        let count = days.filter { data.isDone(habit, $0) }.count
        let color = TLColor.project(habit.color)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(habit.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text("\(count) de 7 dias").font(.system(size: 11)).foregroundStyle(TLColor.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .contextMenu { HabitMenu(host: host, habit: habit) { route = $0 } }
            ForEach(days, id: \.value) { day in
                let done = data.isDone(habit, day)
                let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                Button { host.tapHabitCell(habit, on: day) } label: {
                    Text(String(day.value.suffix(2)))
                        .font(.system(size: 11, weight: done ? .bold : .regular).monospacedDigit())
                        .foregroundStyle(done ? TLColor.text : TLColor.muted)
                        .frame(width: 28, height: 28)
                        .background(done ? color.opacity(0.2) : TLColor.card2, in: shape)
                        .overlay(shape.strokeBorder(done ? color.opacity(0.6)
                                                    : day == host.today ? TLColor.faint : Color.clear))
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(habit.name), dia \(day.value.suffix(2)), \(done ? "feito" : "pendente")")
            }
        }
    }
}

/// iPhone: o card dobrável, em uma coluna.
public struct HabitFold<Host: HabitHost & ObservableObject>: View {
    @ObservedObject private var host: Host
    private let seeAll: () -> Void
    @AppStorage("habits.folded") private var folded = true
    @State private var route: HabitRoute?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(host: Host, seeAll: @escaping () -> Void) {
        self.host = host
        self.seeAll = seeAll
    }

    public var body: some View {
        if let data = host.habitData {
            card(data)
                .habitSheet(host: host, route: $route)
        }
    }

    private func card(_ data: HabitData) -> some View {
        let list = data.todays(host.today)
        let summary = data.summary(host.today)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { folded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text("Hábitos · \(summary.done)/\(summary.total)").font(.subheadline.weight(.bold))
                    Spacer(minLength: 4)
                    ForEach(list.prefix(8)) { dot($0, data) }
                    Image(systemName: folded ? "chevron.down" : "chevron.up").font(.footnote.weight(.bold))
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hábitos, \(summary.done) de \(summary.total)")
            .accessibilityHint(folded ? "Abrir a lista" : "Recolher a lista")
            if !folded {
                ForEach(list) { habit in
                    Divider()
                    HabitSwipeRow(host: host, habit: habit) { route = $0 }
                }
                Divider()
                HStack {
                    Text(list.isEmpty ? "Nenhum hábito para hoje" : "Deslize para folga ou horário")
                        .font(.caption).foregroundStyle(TLColor.muted)
                    Spacer()
                    Button("Ver todos", action: seeAll)
                        .buttonStyle(.plain)
                        .font(.footnote.weight(.bold))
                        .frame(minHeight: 44)
                }
                .padding(.horizontal, 14)
            }
        }
        .foregroundStyle(TLColor.text)
        .background(TLColor.card, in: RoundedRectangle(cornerRadius: TLShape.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: TLShape.card, style: .continuous).strokeBorder(TLColor.line))
    }

    private func dot(_ habit: Habit, _ data: HabitData) -> some View {
        let done = data.isDone(habit, host.today)
        let color = TLColor.project(habit.color)
        let suggested = host.habitSuggestion(habit) != nil
        return ZStack {
            Circle().fill(done ? color : Color.clear)
            if !done, data.progress(habit, host.today) > 0 { Circle().fill(color.opacity(0.45)) }
            Circle().strokeBorder(suggested ? TLColor.butter : (done ? color : TLColor.edge), lineWidth: suggested ? 2 : 1)
        }
        .frame(width: 10, height: 10)
        .accessibilityHidden(true)
    }
}

/// Linha do iPhone: anel marca, nome abre o histórico, deslizar para a esquerda traz folga e horário.
private struct HabitSwipeRow<Host: HabitHost & ObservableObject>: View {
    @ObservedObject var host: Host
    let habit: Habit
    let open: (HabitRoute) -> Void
    @State private var revealed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let actionWidth: CGFloat = 192

    var body: some View {
        if let data = host.habitData {
            ZStack(alignment: .trailing) {
                if revealed { actions(data) }
                row(data)
                    .background(TLColor.card)
                    .offset(x: revealed ? -actionWidth : 0)
            }
            .clipped()
            // simultâneo: a rolagem vertical continua funcionando
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                let x = value.translation.width
                guard abs(x) > abs(value.translation.height) * 1.5 else { return }
                reveal(x < 0)
            })
        }
    }

    private func reveal(_ value: Bool) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { revealed = value }
    }

    private func actions(_ data: HabitData) -> some View {
        let booked = data.log(habit.id, host.today)?.blockStart != nil
        return HStack(spacing: 0) {
            action(data.isSkipped(habit, host.today) ? "Tirar folga" : "Folga hoje", TLColor.card2) {
                host.toggleSkip(habit)
            }
            action(booked ? "Tirar horário" : "Reservar horário", TLColor.butter) { host.toggleBooking(habit) }
        }
        .frame(width: actionWidth)
    }

    private func action(_ title: String, _ fill: Color, run: @escaping () -> Void) -> some View {
        Button {
            reveal(false)
            run()
        } label: {
            Text(title)
                .font(.caption.weight(.bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(fill == TLColor.butter ? TLColor.ink : TLColor.text)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(fill)
        }
        .buttonStyle(.plain)
    }

    private func row(_ data: HabitData) -> some View {
        let day = host.today
        let event = host.habitSuggestion(habit)
        return HStack(spacing: 10) {
            Button { host.tapHabit(habit) } label: {
                HabitRing(progress: data.progress(habit, day), done: data.isDone(habit, day),
                          skipped: data.isSkipped(habit, day), color: TLColor.project(habit.color), size: 28)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel((data.isDone(habit, day) ? "Desmarcar " : "Marcar ") + habit.name)
            VStack(alignment: .leading, spacing: 2) {
                Button { open(.day(habit.id)) } label: {
                    Text(habit.name).font(.subheadline.weight(.bold)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let event {
                    Button { host.acceptSuggestion(habit) } label: { HabitSeal(time: host.habitTime(event.end)) }
                        .buttonStyle(.plain)
                } else {
                    Text(subtitle(data)).font(.caption).foregroundStyle(TLColor.muted).lineLimit(1)
                }
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(TLColor.muted).accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { if revealed { reveal(false) } else { open(.day(habit.id)) } }
        .contextMenu { HabitMenu(host: host, habit: habit, open: open) }
        .accessibilityAction(named: "Folga hoje") { host.toggleSkip(habit) }
        .accessibilityAction(named: "Reservar ou tirar horário") { host.toggleBooking(habit) }
    }

    private func subtitle(_ data: HabitData) -> String {
        var text = data.todayText(habit, host.today)
        if let start = data.log(habit.id, host.today)?.blockStart { text += " · às " + host.habitTime(start) }
        return text
    }
}

/// Um quadrado da grade. Folga é listrada: não depende só da cor.
private struct HabitCell: View {
    let state: HabitCellState
    let color: Color
    var number: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return ZStack {
            switch state {
            case .done: shape.fill(color)
            case .partial: shape.fill(color.opacity(0.45))
            case .skip:
                shape.fill(TLColor.card2)
                Canvas { context, size in
                    var x = -size.height
                    while x < size.width {
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: size.height))
                        path.addLine(to: CGPoint(x: x + size.height, y: 0))
                        context.stroke(path, with: .color(TLColor.edge), lineWidth: 2)
                        x += 6
                    }
                }
                .clipShape(shape)
            case .blank: shape.fill(TLColor.card2)
            case .off: Color.clear
            }
            if state != .off { shape.strokeBorder(state == .done ? color : TLColor.edge) }
            if let number {
                Text(number)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(state == .done || state == .partial ? TLColor.ink : TLColor.muted)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(shape)
    }
}

/// Uma linha da semana: nome e ritmo à esquerda, "N de 7 dias" à direita, quadrados embaixo (M16).
private struct HabitWeekRow<Host: HabitHost & ObservableObject>: View {
    @ObservedObject var host: Host
    let habit: Habit
    let open: (HabitRoute) -> Void
    @State private var hover = false

    var body: some View {
        if let data = host.habitData {
            row(data)
        }
    }

    private func row(_ data: HabitData) -> some View {
        let days = (0..<7).map { host.today.adding(days: $0 - 6) }
        let done = days.filter { data.isDone(habit, $0) }.count
        let booked = data.log(habit.id, host.today)?.blockStart != nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { open(.day(habit.id)) } label: {
                    HStack(spacing: 6) {
                        Text(habit.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(data.rhythm(habit, today: host.today))
                            .font(.system(size: 11)).foregroundStyle(TLColor.muted).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if hover {
                    Button(data.isSkipped(habit, host.today) ? "Tirar folga" : "Folga") { host.toggleSkip(habit) }
                    Button(booked ? "Tirar horário" : "Reservar") { host.toggleBooking(habit) }
                }
                Text("\(done) de 7 dias").font(.system(size: 12).monospacedDigit()).foregroundStyle(TLColor.muted).fixedSize()
            }
            .buttonStyle(.borderless)
            .font(.system(size: 12, weight: .semibold))
            .frame(minHeight: 20)
            HStack(spacing: 5) {
                ForEach(days, id: \.value) { day in
                    let state = data.state(habit, day, today: host.today)
                    let name = HabitData.weekdayNames[HabitData.weekday(day) - 1]
                    Button { host.tapHabitCell(habit, on: day) } label: {
                        HabitCell(state: state, color: TLColor.project(habit.color),
                                  number: String(Int(day.value.suffix(2)) ?? 0))
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: 30)
                    .help(name)
                    .accessibilityLabel("\(name), \(state.label)")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu { HabitMenu(host: host, habit: habit, open: open) }
    }
}

/// O mês de um hábito. Toque num dia para corrigir.
private struct HabitMonthGrid<Host: HabitHost & ObservableObject>: View {
    @ObservedObject var host: Host
    let habit: Habit

    var body: some View {
        if let data = host.habitData {
            let days = HabitData.month(of: host.today)
            let blanks = HabitData.weekday(days[0]) - 1
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(0..<(blanks + days.count), id: \.self) { index in
                    if index < blanks {
                        Color.clear.aspectRatio(1, contentMode: .fit)
                    } else {
                        cell(days[index - blanks], data)
                    }
                }
            }
        }
    }

    private func cell(_ day: Day, _ data: HabitData) -> some View {
        let state = data.state(habit, day, today: host.today)
        let number = String(Int(day.value.suffix(2)) ?? 0)
        return Button { host.tapHabitCell(habit, on: day) } label: {
            HabitCell(state: state, color: TLColor.project(habit.color), number: number)
        }
        .buttonStyle(.plain)
        .disabled(day > host.today)
        .accessibilityLabel("Dia \(number), \(state.label)")
    }
}

private struct HabitLegend: View {
    var body: some View {
        HStack(spacing: 12) {
            item(.done, "feito")
            item(.partial, "parcial")
            item(.skip, "folga")
            item(.blank, "em branco")
            item(.off, "não previsto")
        }
        .font(.system(size: 11))
        .foregroundStyle(TLColor.muted)
    }

    private func item(_ state: HabitCellState, _ title: String) -> some View {
        HStack(spacing: 4) {
            HabitCell(state: state, color: TLColor.project("mint"))
                .frame(width: 12, height: 12)
                .overlay {
                    if state == .off { RoundedRectangle(cornerRadius: 3).strokeBorder(TLColor.line) }
                }
            Text(title).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// Os meses lado a lado: usado na tela Hábitos e em Métricas.
public struct HabitMonthCards<Host: HabitHost & ObservableObject>: View {
    @ObservedObject private var host: Host
    @State private var route: HabitRoute?

    public init(host: Host) { self.host = host }

    public var body: some View {
        if let data = host.habitData, !data.active.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 360), spacing: 12, alignment: .top)],
                          alignment: .leading, spacing: 12) {
                    ForEach(data.active) { card($0, data) }
                }
                HabitLegend()
            }
            .foregroundStyle(TLColor.text)
            .habitSheet(host: host, route: $route)
        }
    }

    private func card(_ habit: Habit, _ data: HabitData) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { route = .day(habit.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Text(data.rhythm(habit, today: host.today)).font(.system(size: 11)).foregroundStyle(TLColor.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HabitMonthGrid(host: host, habit: habit)
        }
        .padding(14)
        .background(TLColor.card, in: RoundedRectangle(cornerRadius: TLShape.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: TLShape.card, style: .continuous).strokeBorder(TLColor.line))
    }
}

/// A tela Hábitos: semana ou mês, e "+ Novo hábito". O conteúdo entra numa rolagem de quem chama.
public struct HabitsBoard<Host: HabitHost & ObservableObject>: View {
    @ObservedObject private var host: Host
    @State private var month = false
    @State private var route: HabitRoute?

    public init(host: Host) { self.host = host }

    public var body: some View {
        if let data = host.habitData {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Text("Hábitos").font(.system(size: 22, weight: .bold)).tracking(-0.4)
                    Spacer(minLength: 4)
                    PillSegments("Período", selection: $month, options: [false, true]) { $0 ? "Mês" : "7 dias" }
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
                if data.localOnly == true {
                    Label("Guardados só neste aparelho: o seu banco ainda não tem a parte de Hábitos (migração 002).",
                          systemImage: "internaldrive")
                        .font(.system(size: 12)).foregroundStyle(TLColor.warn)
                }
                if data.active.isEmpty {
                    Text("Nenhum hábito ainda. Crie o primeiro: ele volta sozinho e nunca vira atraso.")
                        .font(.system(size: 13)).foregroundStyle(TLColor.muted)
                } else if month {
                    HabitMonthCards(host: host)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(data.active.enumerated()), id: \.element.id) { index, habit in
                            if index > 0 { Hairline() }
                            HabitWeekRow(host: host, habit: habit) { route = $0 }
                        }
                    }
                    .background(TLColor.card, in: RoundedRectangle(cornerRadius: TLShape.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: TLShape.card, style: .continuous).strokeBorder(TLColor.line).allowsHitTesting(false))
                    HabitLegend()
                }
                Text("Toque num dia para corrigir. Folga não conta contra você e nada vira atraso.")
                    .font(.system(size: 11)).foregroundStyle(TLColor.muted)
            }
            .foregroundStyle(TLColor.text)
            .habitSheet(host: host, route: $route)
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Carregando os hábitos…").font(.system(size: 13)).foregroundStyle(TLColor.muted)
            }
        }
    }
}

/// "Fechar o dia": marcar o que faltou, sem cobrança.
public struct HabitCloseList<Host: HabitHost & ObservableObject>: View {
    @ObservedObject private var host: Host

    public init(host: Host) { self.host = host }

    public var body: some View {
        if let data = host.habitData, !data.todays(host.today).isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Hábitos de hoje").font(.system(size: 13, weight: .bold))
                ForEach(data.todays(host.today)) { habit in
                    Button { host.tapHabit(habit) } label: {
                        HStack(spacing: 10) {
                            HabitRing(progress: data.progress(habit, host.today), done: data.isDone(habit, host.today),
                                      skipped: data.isSkipped(habit, host.today), color: TLColor.project(habit.color))
                            Text(habit.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Spacer()
                            Text(data.todayText(habit, host.today)).font(.system(size: 12)).foregroundStyle(TLColor.muted)
                        }
                        .frame(minHeight: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text("O que ficar em branco não vira atraso.").font(.system(size: 11)).foregroundStyle(TLColor.muted)
            }
            .foregroundStyle(TLColor.text)
        }
    }

    /// Texto do aviso depois de fechar o dia.
    @MainActor public static func closedText(_ host: Host) -> String {
        guard let summary = host.habitData?.summary(host.today), summary.total > 0 else { return "Dia fechado" }
        return "Dia fechado · \(summary.done) de \(summary.total) hábitos"
    }
}

/// Bloco tracejado na agenda: horário reservado, que não é tarefa.
public struct HabitBlockView<Host: HabitHost & ObservableObject>: View {
    @ObservedObject private var host: Host
    private let item: AgendaItem
    private let compact: Bool
    @State private var route: HabitRoute?

    public init(host: Host, item: AgendaItem, compact: Bool = false) {
        self.host = host
        self.item = item
        self.compact = compact
    }

    public var body: some View {
        if let data = host.habitData, let id = UUID(uuidString: String(item.id.dropFirst(6))),
           let habit = data.habit(id) {
            let done = data.isDone(habit, host.today)
            let color = TLColor.project(habit.color)
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            HStack(spacing: 6) {
                Button { route = .day(habit.id) } label: {
                    Text(host.habitTime(item.start) + " " + habit.name)
                        .font(.system(size: compact ? 10 : 12, weight: .bold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button(done ? "Feito ✓" : "Marcar") { host.tapHabit(habit, source: .block) }
                    .buttonStyle(.plain)
                    .font(.system(size: compact ? 10 : 12, weight: .heavy))
            }
            .foregroundStyle(TLColor.text)
            .padding(.horizontal, 8)
            .background(color.opacity(0.18), in: shape)
            .overlay(shape.strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: [5])))
            .clipShape(shape)
            .habitSheet(host: host, route: $route)
        }
    }
}

extension View {
    /// A ficha e o editor de um hábito.
    public func habitSheet<Host: HabitHost & ObservableObject>(host: Host, route: Binding<HabitRoute?>) -> some View {
        sheet(item: route) { current in
            HabitSheet(host: host, route: current) { route.wrappedValue = nil }
        }
    }
}

private struct HabitSheet<Host: HabitHost & ObservableObject>: View {
    @ObservedObject var host: Host
    @State var route: HabitRoute
    let close: () -> Void

    init(host: Host, route: HabitRoute, close: @escaping () -> Void) {
        self.host = host
        self._route = State(initialValue: route)
        self.close = close
    }

    var body: some View {
        ScrollView {
            Group {
                switch route {
                case .day(let id):
                    if let habit = host.habitData?.habit(id) { detail(habit) }
                case .edit(let id):
                    if let habit = host.habitData?.habit(id) {
                        HabitEditor(host: host, habit: habit, isNew: false, close: close)
                    }
                case .new:
                    HabitEditor(host: host, habit: Habit(name: "", createdAt: host.now), isNew: true, close: close)
                }
            }
            .padding(20)
        }
        .foregroundStyle(TLColor.text)
        .background(TLColor.card)
        #if os(macOS)
        .frame(width: 420, height: 560)
        #else
        .presentationDetents([.large])
        #endif
    }

    @ViewBuilder private func detail(_ habit: Habit) -> some View {
        if let data = host.habitData {
            let today = host.today
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(habit.name).font(.title2.bold())
                    Spacer()
                    pill("Fechar", action: close)
                }
                Text(data.cadence(habit) + " · " + data.rhythm(habit, today: today))
                    .font(.system(size: 12)).foregroundStyle(TLColor.muted)
                HStack(spacing: 10) {
                    if habit.kind == .count {
                        pill("−") { host.adjustHabit(habit, by: -1) }.accessibilityLabel("Diminuir")
                        Text(data.todayText(habit, today)).font(.system(size: 17, weight: .bold))
                        pill("+") { host.adjustHabit(habit, by: 1) }.accessibilityLabel("Aumentar")
                    } else {
                        pill(data.isDone(habit, today) ? "Desmarcar hoje" : "Marcar hoje", filled: true) {
                            host.tapHabit(habit)
                        }
                    }
                }
                HStack(spacing: 8) {
                    pill(data.isSkipped(habit, today) ? "Tirar folga" : "Folga hoje") { host.toggleSkip(habit) }
                    if let start = data.log(habit.id, today)?.blockStart {
                        pill("Tirar da agenda (\(host.habitTime(start)))") { host.toggleBooking(habit) }
                    } else if data.isDue(habit, today) {
                        pill("Reservar horário · \(habit.suggestedMin) min") { host.toggleBooking(habit) }
                    }
                }
                if !data.isDue(habit, today) {
                    Text("Hoje não é dia deste hábito.").font(.system(size: 12)).foregroundStyle(TLColor.muted)
                }
                if let event = host.habitSuggestion(habit) {
                    Button { host.acceptSuggestion(habit) } label: { HabitSeal(time: host.habitTime(event.end)) }
                        .buttonStyle(.plain)
                    pill("Não contar o evento das \(host.habitTime(event.end))") { host.dismissSuggestions(habit) }
                }
                HabitMonthGrid(host: host, habit: habit)
                HabitLegend()
                pill("Editar") { route = .edit(habit.id) }
            }
        }
    }

    private func pill(_ title: String, filled: Bool = false, action: @escaping () -> Void) -> some View {
        HabitButton(title: title, filled: filled, action: action)
    }
}

private struct HabitButton: View {
    let title: String
    var filled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 14)
                .frame(minWidth: 36, minHeight: 34)
                .foregroundStyle(filled ? TLColor.bg : TLColor.text)
                .background(filled ? TLColor.text : Color.clear, in: Capsule())
                .overlay(Capsule().strokeBorder(filled ? Color.clear : TLColor.edge))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct HabitEditor<Host: HabitHost & ObservableObject>: View {
    @ObservedObject var host: Host
    let isNew: Bool
    let close: () -> Void
    @State private var habit: Habit
    @State private var unit: String
    @State private var days: Set<Int>
    @State private var times: Int
    @State private var match: String
    @State private var problem: String?

    init(host: Host, habit: Habit, isNew: Bool, close: @escaping () -> Void) {
        self.host = host
        self.isNew = isNew
        self.close = close
        _habit = State(initialValue: habit)
        _unit = State(initialValue: habit.unit ?? "vezes")
        _days = State(initialValue: Set(habit.weekdays ?? [1, 2, 3, 4, 5]))
        _times = State(initialValue: habit.timesPerWeek ?? 3)
        _match = State(initialValue: habit.calendarMatchValue ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "Novo hábito" : "Editar hábito").font(.title2.bold())
            field("Nome") {
                TextField("Ex.: Beber água", text: $habit.name).textFieldStyle(.roundedBorder)
            }
            PillSegments("Tipo", selection: $habit.kind, options: HabitKind.allCases) {
                $0 == .check ? "Feito ou não" : "Contagem"
            }
            if habit.kind == .count {
                HStack {
                    KStepper("Meta: \(habit.target)", value: $habit.target, in: 1...1000)
                    TextField("Unidade", text: $unit).textFieldStyle(.roundedBorder).frame(width: 120)
                }
            }
            PillSegments("Frequência", selection: $habit.frequency, options: HabitFrequency.allCases) {
                switch $0 {
                case .daily: return "Todo dia"
                case .days: return "Dias certos"
                case .weekly: return "Vezes na semana"
                }
            }
            if habit.frequency == .days { weekdayPicker }
            if habit.frequency == .weekly {
                KStepper("\(times)× na semana", value: $times, in: 1...7)
            }
            field("Cor") { colorPicker }
            field("Evento da agenda (opcional)") {
                VStack(alignment: .leading, spacing: 8) {
                    PillSegments("Evento", selection: $habit.calendarMatchMode, options: HabitMatchMode.allCases) {
                        switch $0 {
                        case .none: return "Nenhum"
                        case .title: return "Título igual"
                        case .keyword: return "Contém"
                        }
                    }
                    if habit.calendarMatchMode != .none {
                        TextField("Ex.: Academia", text: $match).textFieldStyle(.roundedBorder)
                        PillToggle("Marcar sozinho", isOn: $habit.calendarAutoComplete)
                        Text("O texto da regra vai para a sua conta na nuvem; os eventos ficam só no aparelho.")
                            .font(.system(size: 11)).foregroundStyle(TLColor.muted)
                    }
                }
            }
            if let problem {
                Text(problem).font(.system(size: 12, weight: .bold)).foregroundStyle(TLColor.red)
            }
            HStack {
                HabitButton(title: "Cancelar", action: close)
                Spacer()
                HabitButton(title: isNew ? "Criar hábito" : "Salvar", filled: true, action: save)
            }
            if !isNew {
                HabitButton(title: "Arquivar hábito") {
                    host.archiveHabit(habit)
                    close()
                }
            }
        }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(TLColor.muted)
            content()
        }
    }

    private var weekdayPicker: some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { day in
                HabitButton(title: HabitData.weekdayNames[day - 1], filled: days.contains(day)) {
                    if days.contains(day) { days.remove(day) } else { days.insert(day) }
                }
                .accessibilityAddTraits(days.contains(day) ? .isSelected : [])
            }
        }
    }

    private var colorPicker: some View {
        HStack(spacing: 4) {
            ForEach(TLPalette.names, id: \.self) { name in
                Button { habit.color = name } label: {
                    Circle().fill(TLColor.project(name))
                        .frame(width: 26, height: 26)
                        .overlay {
                            if habit.color == name {
                                Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy))
                                    .foregroundStyle(TLColor.ink)
                            }
                        }
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cor " + name)
                .accessibilityAddTraits(habit.color == name ? .isSelected : [])
            }
        }
    }

    private func save() {
        var result = habit
        result.name = String(result.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        if result.name.isEmpty { problem = "Dê um nome ao hábito."; return }
        if result.frequency == .days, days.isEmpty { problem = "Escolha pelo menos um dia."; return }
        result.weekdays = result.frequency == .days ? days.sorted() : nil
        result.timesPerWeek = result.frequency == .weekly ? times : nil
        if result.kind == .count {
            let text = String(unit.trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
            result.unit = text.isEmpty ? "vezes" : text
        } else {
            result.unit = nil
            result.target = 1
            result.step = 1
        }
        if result.calendarMatchMode == .none {
            result.calendarMatchValue = nil
            result.calendarAutoComplete = false
        } else {
            let text = String(match.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
            if text.count < 2 { problem = "Escreva pelo menos 2 letras do evento."; return }
            result.calendarMatchValue = text
        }
        host.saveHabit(result, isNew: isNew)
        close()
    }
}
#endif
