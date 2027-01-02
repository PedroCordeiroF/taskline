#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// O que a visão Mês pede ao app. Igual no Mac e no iPhone.
@MainActor
public struct MonthActions {
    /// Abre os Detalhes da tarefa.
    public var open: @MainActor (UUID) -> Void
    public var toggle: @MainActor (UUID) -> Void
    public var join: @MainActor (String) -> Void
    /// Link de vídeo da reunião, pelo `id` do item.
    public var link: @MainActor (String) -> String?
    /// Abre a ficha da reunião.
    public var details: @MainActor (String) -> Void
    public var select: @MainActor (Day) -> Void

    public init(open: @escaping @MainActor (UUID) -> Void, toggle: @escaping @MainActor (UUID) -> Void,
                join: @escaping @MainActor (String) -> Void,
                link: @escaping @MainActor (String) -> String?,
                details: @escaping @MainActor (String) -> Void,
                select: @escaping @MainActor (Day) -> Void = { _ in }) {
        self.open = open
        self.toggle = toggle
        self.join = join
        self.link = link
        self.details = details
        self.select = select
    }
}

enum MonthText {
    static let months = ["Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho", "Agosto",
                         "Setembro", "Outubro", "Novembro", "Dezembro"]
    static let weekdays = ["Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado", "Domingo"]

    static func parts(_ day: Day) -> (year: Int, month: Int, day: Int) {
        let parts = day.value.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? (parts[0], parts[1], parts[2]) : (2000, 1, 1)
    }

    static func weekday(_ day: Day) -> String {
        weekdays[(Calendar.app().component(.weekday, from: day.date(minute: 720)) + 5) % 7]
    }

    static func month(_ day: Day) -> String { months[max(0, min(11, parts(day).month - 1))] }

    static func short(_ day: Day) -> String { "\(parts(day).day) \(month(day).prefix(3).lowercased())" }

    static func time(_ date: Date) -> String {
        let c = Calendar.app().dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func range(_ entry: MonthEntry) -> String {
        if entry.allDay { return "Dia inteiro" }
        guard let start = entry.start, let end = entry.end else { return "Sem hora" }
        return time(start) + " – " + time(end)
    }

    static func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : String(format: "%dh%02d", minutes / 60, minutes % 60)
    }
}

private enum MonthMetrics {
    #if os(iOS)
    static let mac = false
    static let card: CGFloat = 212
    static let button: CGFloat = 44
    static let inset: CGFloat = 14
    #else
    static let mac = true
    static let card: CGFloat = 232
    static let button: CGFloat = 30
    static let inset: CGFloat = 0
    #endif
    static let cardHeight: CGFloat = 118
}

/// Calendário do mês sempre inteiro; o dia escolhido fica no pé, em um carrossel.
public struct MonthView: View {
    var themed = Themed()
    private let snapshot: Snapshot
    private let today: Day
    private let actions: MonthActions

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected: Day
    @State private var open = true
    @State private var position = 0

    public init(snapshot: Snapshot, today: Day, actions: MonthActions) {
        self.snapshot = snapshot
        self.today = today
        self.actions = actions
        self._selected = State(initialValue: today)
    }

    public var body: some View {
        let month = MonthGrid.firstOfMonth(selected)
        let weeks = MonthGrid.weeks(of: month)
        let days = MonthGrid.days(snapshot, in: weeks.flatMap { $0 })
        let day = days[selected] ?? MonthDay()
        return VStack(spacing: 8) {
            header(month)
            calendar(month, weeks: weeks, days: days)
            if open {
                panel(day)
                    .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
            } else {
                Button("Ver " + MonthText.short(selected)) { setOpen(true) }
                    .buttonStyle(.plain)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(TLColor.muted)
                    .frame(minHeight: MonthMetrics.button)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .foregroundStyle(TLColor.text)
        .onAppear { actions.select(selected) }
    }

    private func setOpen(_ value: Bool) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { open = value }
    }

    private func choose(_ day: Day) {
        selected = day
        position = 0
        actions.select(day)
        setOpen(true)
    }

    private func move(months: Int) {
        let target = MonthGrid.adding(months: months, to: selected)
        choose(MonthGrid.firstOfMonth(today) == target ? today : target)
    }

    private func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.footnote.weight(.bold))
                .frame(width: MonthMetrics.button, height: MonthMetrics.button)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(TLColor.muted)
        .accessibilityLabel(label)
        .help(label)
    }

    private func header(_ month: Day) -> some View {
        HStack(spacing: 4) {
            Text(MonthText.month(month) + " " + String(MonthText.parts(month).year))
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Button("Hoje") { choose(today) }
                .buttonStyle(.plain)
                .font(.footnote.weight(.bold))
                .foregroundStyle(TLColor.muted)
                .padding(.horizontal, 8)
                .frame(minHeight: MonthMetrics.button)
            icon("chevron.left", "Mês anterior") { move(months: -1) }
            icon("chevron.right", "Próximo mês") { move(months: 1) }
        }
        .padding(.horizontal, MonthMetrics.inset)
    }

    private func calendar(_ month: Day, weeks: [[Day]], days: [Day: MonthDay]) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 2) {
                ForEach(Array(["S", "T", "Q", "Q", "S", "S", "D"].enumerated()), id: \.offset) { _, name in
                    Text(name).font(.caption2.weight(.bold)).foregroundStyle(TLColor.muted).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(weeks, id: \.first) { week in
                HStack(spacing: 2) {
                    ForEach(week, id: \.self) { day in
                        cell(day, out: MonthGrid.firstOfMonth(day) != month, colors: days[day]?.colors ?? [],
                             count: days[day]?.entries.count ?? 0)
                    }
                }
            }
        }
        .padding(6)
        .background(TLColor.card, in: RoundedRectangle(cornerRadius: TLShape.card, style: .continuous))
        .padding(.horizontal, MonthMetrics.mac ? 0 : 10)
        .frame(maxHeight: .infinity)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { choose(selected.adding(days: -1)); return .handled }
        .onKeyPress(.rightArrow) { choose(selected.adding(days: 1)); return .handled }
        .onKeyPress(.upArrow) { choose(selected.adding(days: -7)); return .handled }
        .onKeyPress(.downArrow) { choose(selected.adding(days: 7)); return .handled }
        .onKeyPress(.escape) { setOpen(false); return .handled }
    }

    private func cell(_ day: Day, out: Bool, colors: [String], count: Int) -> some View {
        let isSelected = day == selected
        let limit = MonthMetrics.mac ? 5 : (colors.count > 3 ? 2 : 3)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { choose(day) } label: {
            VStack(alignment: MonthMetrics.mac ? .leading : .center, spacing: 3) {
                Text("\(MonthText.parts(day).day)").font(.subheadline.weight(.bold))
                HStack(spacing: 3) {
                    ForEach(colors.prefix(limit), id: \.self) { name in
                        Circle().fill(TLColor.project(name))
                            .overlay(Circle().strokeBorder(TLColor.text.opacity(0.2)))
                            .frame(width: MonthMetrics.mac ? 9 : 7, height: MonthMetrics.mac ? 9 : 7)
                    }
                    if colors.count > limit { Text("+\(colors.count - limit)").font(.system(size: 9, weight: .bold)) }
                }
                .frame(height: 9)
            }
            .padding(.horizontal, MonthMetrics.mac ? 10 : 0)
            .padding(.vertical, MonthMetrics.mac ? 4 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: MonthMetrics.mac ? .topLeading : .center)
            .foregroundStyle(out && !isSelected ? TLColor.muted.opacity(0.6) : TLColor.text)
            .background(isSelected ? TLColor.card2 : Color.clear, in: shape)
            .overlay(shape.strokeBorder(isSelected ? TLColor.text.opacity(0.5) : (day == today ? TLColor.edge : Color.clear), lineWidth: isSelected ? 1 : 2))
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken(day, count: count))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func spoken(_ day: Day, count: Int) -> String {
        let date = "\(MonthText.weekday(day)), \(MonthText.parts(day).day) de \(MonthText.month(day))"
        let items = count == 1 ? "1 item" : "\(count) itens"
        return date + ", " + items + (day == today ? ", hoje" : "")
    }

    private func meta(_ day: MonthDay) -> String {
        let count = day.entries.count
        if count == 0 { return "" }
        var parts = [count == 1 ? "1 item" : "\(count) itens"]
        let busy = day.busyMinutes(on: selected)
        if busy > 0 { parts.append(MonthText.duration(busy) + (MonthMetrics.mac ? " ocupadas" : "")) }
        let conflicts = day.conflicts
        if conflicts > 0 { parts.append(conflicts == 1 ? "1 conflito" : "\(conflicts) conflitos") }
        return parts.joined(separator: " · ")
    }

    private func panel(_ day: MonthDay) -> some View {
        let groups = day.groups
        let name = MonthText.weekday(selected)
        return ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text((MonthMetrics.mac ? name : String(name.prefix(3))) + ", " + MonthText.short(selected))
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                        .fixedSize()
                    Text(meta(day)).font(.caption).foregroundStyle(TLColor.muted).lineLimit(1)
                    Spacer(minLength: 4)
                    if MonthMetrics.mac, groups.count > 1 {
                        icon("chevron.left", "Cards anteriores") { scroll(proxy, by: -2, count: groups.count) }
                        icon("chevron.right", "Próximos cards") { scroll(proxy, by: 2, count: groups.count) }
                    }
                    icon("xmark", "Fechar lista do dia") { setOpen(false) }
                }
                .padding(.horizontal, MonthMetrics.inset)
                if groups.isEmpty {
                    Text("Nada marcado neste dia.")
                        .font(.footnote)
                        .foregroundStyle(TLColor.muted)
                        .frame(maxWidth: .infinity, minHeight: MonthMetrics.cardHeight + 4)
                        .overlay(RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(TLColor.edge, style: StrokeStyle(lineWidth: 1, dash: [5])))
                        .padding(.horizontal, MonthMetrics.inset)
                } else {
                    ScrollView(.horizontal, showsIndicators: MonthMetrics.mac) {
                        LazyHStack(spacing: 8) {
                            ForEach(groups.indices, id: \.self) { group(groups[$0]).id($0) }
                        }
                        .padding(.horizontal, MonthMetrics.inset)
                        .padding(.vertical, 2)
                    }
                    .frame(height: MonthMetrics.cardHeight + 12)
                    .modifier(WheelScrollsSideways())
                    .id(selected)
                }
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, by step: Int, count: Int) {
        position = min(max(position + step, 0), count - 1)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { proxy.scrollTo(position, anchor: .leading) }
    }

    @ViewBuilder private func group(_ entries: [MonthEntry]) -> some View {
        if entries.count == 1 {
            card(entries[0], conflict: false)
        } else {
            HStack(spacing: 4) {
                ForEach(entries) { card($0, conflict: $0.id == entries.first?.id) }
            }
            .padding(2)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(TLColor.edge, style: StrokeStyle(lineWidth: 2, dash: [6])))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Conflito de horário")
        }
    }

    private func card(_ entry: MonthEntry, conflict: Bool) -> some View {
        let link = entry.isMeeting ? actions.link(entry.id) : nil
        let kind = conflict ? " · Conflito" : (entry.isMeeting ? " · Reunião" : "")
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(MonthText.range(entry) + kind).font(.system(size: 11, weight: .bold)).lineLimit(1)
                    Text(entry.title)
                        .font(.system(size: 14, weight: .bold))
                        .strikethrough(entry.done)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                if let id = entry.taskID {
                    Button { actions.toggle(id) } label: {
                        Image(systemName: entry.done ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel((entry.done ? "Reabrir " : "Concluir ") + entry.title)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Text(entry.isMeeting ? "Calendário" : entry.projectName ?? "Sem projeto")
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let link { chip("Entrar", filled: true) { actions.join(link) } }
                chip("Detalhes") { show(entry) }
                .accessibilityLabel("Detalhes de " + entry.title)
            }
        }
        .padding(10)
        .frame(width: MonthMetrics.card, height: MonthMetrics.cardHeight)
        .foregroundStyle(TLColor.text)
        .projectSurface(TLColor.project(entry.color), radius: 16)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture { show(entry) }
    }

    private func show(_ entry: MonthEntry) {
        if let id = entry.taskID { actions.open(id) } else { actions.details(entry.id) }
    }

    private func chip(_ title: String, filled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(minHeight: MonthMetrics.mac ? 26 : 34)
                .foregroundStyle(TLColor.text)
                .background(TLColor.card2, in: Capsule())
                .overlay(Capsule().strokeBorder(filled ? TLColor.edge : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// No Mac, a roda comum do mouse (só vertical) move o carrossel para o lado.
private struct WheelScrollsSideways: ViewModifier {
    var themed = Themed()
    #if os(macOS)
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                if inside { start() } else { stop() }
            }
            .onDisappear { stop() }
    }

    private func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            // trackpad já rola de lado sozinho
            guard !event.hasPreciseScrollingDeltas, abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
                  let hit = event.window?.contentView?.hitTest(event.locationInWindow),
                  let scroll = hit as? NSScrollView ?? hit.enclosingScrollView,
                  let width = scroll.documentView?.frame.width else { return event }
            let clip = scroll.contentView
            let limit = max(width - clip.bounds.width, 0)
            let x = min(max(clip.bounds.origin.x - event.scrollingDeltaY * 24, 0), limit)
            clip.scroll(to: NSPoint(x: x, y: clip.bounds.origin.y))
            scroll.reflectScrolledClipView(clip)
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
    #else
    func body(content: Content) -> some View { content }
    #endif
}
#endif
