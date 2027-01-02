import SwiftUI
import TasklineCore

/// Âncora invisível na altura do horário atual, para a rolagem.
/// Usa espaço de verdade: `offset` não muda a posição que o `scrollTo` enxerga.
struct NowAnchor: View {
    var themed = Themed()
    static let id = "agora"
    static let startID = "inicio"
    /// Centro da rolagem: o marcador fica no terço de cima.
    static let unit = UnitPoint(x: 0.5, y: 0.25)
    let y: CGFloat
    var anchorID = NowAnchor.id

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(width: 1, height: max(y, 0))
            Color.clear.frame(width: 1, height: 1).id(anchorID)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Agenda proporcional de um dia: até 3 lado a lado em conflito e "+N".
struct DayColumn: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    let day: Day
    let startHour: Int
    let endHour: Int
    let points: CGFloat
    var gutter: CGFloat = 52
    var suggestions: [Planner.Suggestion] = []

    private var height: CGFloat { CGFloat((endHour - startHour) * 60) * points }
    private var window: DateInterval { Planner.workday(day, from: startHour * 60, to: endHour * 60) }

    /// Altura mínima legível de um bloco (15 min na escala simples).
    private var minimumMinutes: Int { max(15, Int((22 / points).rounded(.up))) }

    private var items: [AgendaItem] {
        model.display.agenda(on: day) + model.habitBlocks(on: day) + suggestions.map {
            AgendaItem(id: "ghost:" + $0.taskID.uuidString, kind: .task, title: $0.title,
                       start: $0.start, end: $0.start.addingTimeInterval(Double($0.minutes) * 60))
        }
    }

    private func y(_ date: Date) -> CGFloat {
        let clamped = min(max(date, window.start), window.end)
        return CGFloat(clamped.timeIntervalSince(window.start) / 60) * points
    }

    /// Uma hora antes de agora, em hora cheia, recuando até não cair no meio de um bloco.
    private var openingDate: Date {
        func floorHour(_ date: Date) -> Date {
            Calendar.current.dateInterval(of: .hour, for: date)?.start ?? date
        }
        let all = items
        let conflict = OverlapLayout.clusters(all).first { $0.isConflict }?.items.first?.item.start
        var start = floorHour(conflict ?? model.now.addingTimeInterval(-3600))
        while let cut = all.filter({ $0.start < start && start < $0.end && $0.start >= window.start })
            .map(\.start).min() {
            start = floorHour(cut)
        }
        return start
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                hourLines(width: geo.size.width)
                blocks(width: max(geo.size.width - gutter, 1))
                    .frame(width: max(geo.size.width - gutter, 1), height: height, alignment: .topLeading)
                    .clipped()
                    .offset(x: gutter)
                nowMarker
                if day == model.today, gutter > 30 {
                    NowAnchor(y: y(model.now))
                    NowAnchor(y: y(openingDate) - 8, anchorID: NowAnchor.startID)
                }
            }
            .frame(width: geo.size.width, height: height, alignment: .topLeading)
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { items, location in
                guard let id = model.draggedTask(items) else { return false }
                let raw = startHour * 60 + Int(location.y / points)
                let minute = min(max(raw / 15 * 15, startHour * 60), endHour * 60 - 15)
                model.schedule(id, at: day.date(minute: minute))
                return true
            }
        }
        .frame(height: height)
    }

    /// O selo da hora atual não pode ficar em cima do rótulo da hora cheia.
    private func underNow(_ hour: Int) -> Bool {
        guard day == model.today else { return false }
        return abs(y(model.now) - CGFloat((hour - startHour) * 60) * points) < 16
    }

    private func hourLines(width: CGFloat) -> some View {
        ForEach(startHour...endHour, id: \.self) { hour in
            HStack(spacing: 6) {
                Text(gutter > 30 && !underNow(hour) ? String(format: "%02d:00", hour) : "")
                    .font(.system(size: 10))
                    .foregroundStyle(TLColor.muted)
                    .frame(width: max(gutter - 8, 0), alignment: .trailing)
                Rectangle().fill(TLColor.line).frame(height: 1)
            }
            .frame(width: width, height: 12)
            .offset(y: CGFloat((hour - startHour) * 60) * points - 6)
        }
    }

    private func blocks(width: CGFloat) -> some View {
        let all = BlockLayout.groups(items, window: window, minimumMinutes: minimumMinutes)
        // o número de colunas depende da largura, por isso cada grupo é recalculado com o seu limite
        let groups = all.map { group -> BlockLayout.Group in
            let limit = BlockLayout.columnLimit(needed: group.items.count > group.blocks.count ? group.items.count : group.columns,
                                                width: Double(width))
            guard limit < group.columns else { return group }
            return BlockLayout.groups(group.items, window: window, minimumMinutes: minimumMinutes,
                                      maxColumns: limit).first ?? group
        }
        return ZStack(alignment: .topLeading) {
            ForEach(groups.indices, id: \.self) { index in
                groupView(groups[index], width: width)
            }
        }
    }

    private func groupView(_ group: BlockLayout.Group, width: CGFloat) -> some View {
        let badge: CGFloat = group.hiddenCount > 0 ? min(30, width / 2) : 0
        let columnWidth = max(width - badge, 1) / CGFloat(max(group.columns, 1))
        return ZStack(alignment: .topLeading) {
            ForEach(group.blocks, id: \.item.id) { block in
                let size = CGSize(width: max(columnWidth - 2, 1),
                                  height: max(y(block.end) - y(block.start) - TLLayout.blockGap, 1))
                Group {
                    if block.item.id.hasPrefix("ghost:") {
                        ghost(block.item.title, size: size)
                    } else if block.item.id.hasPrefix("habit:") {
                        HabitBlockView(host: model, item: block.item, compact: true)
                            .frame(width: size.width, height: size.height)
                    } else {
                        AgendaBlock(item: block.item, conflict: group.isConflict, width: size.width, height: size.height)
                    }
                }
                .offset(x: CGFloat(block.column) * columnWidth, y: y(block.start) + TLLayout.blockGap / 2)
            }
            if group.hiddenCount > 0 {
                MoreButton(group: group, width: badge)
                    .offset(x: width - badge, y: y(group.start) + TLLayout.blockGap / 2)
            }
        }
    }

    private func ghost(_ title: String, size: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(10, size.height / 3))
        return shape.fill(TLColor.butter.opacity(0.18))
            .overlay(alignment: .topLeading) {
                Text(title)
                    .font(.system(size: size.height < 34 ? 10 : 11, weight: .semibold))
                    .foregroundStyle(TLColor.text)
                    .padding(.horizontal, 6)
                    .padding(.vertical, size.height < 34 ? 2 : 6)
            }
            .overlay(shape.strokeBorder(TLColor.butter, style: StrokeStyle(lineWidth: 2, dash: [5])))
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
    }

    /// Fica só na margem das horas: não encosta nos cards.
    @ViewBuilder private var nowMarker: some View {
        if day == model.today, model.now >= window.start, model.now <= window.end, gutter > 30 {
            Text(Format.time(model.now))
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: gutter - 8, height: 16)
                .background(TLColor.nowMarker, in: Capsule())
                .offset(x: 0, y: y(model.now) - 8)
        }
    }
}

struct AgendaBlock: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    let item: AgendaItem
    let conflict: Bool
    var width: CGFloat?
    let height: CGFloat

    private var task: TaskItem? {
        guard item.kind == .task else { return nil }
        return model.snapshot.task(UUID(uuidString: String(item.id.dropFirst(5))))
    }

    private var link: String? {
        if let task { return task.meetingURL }
        return model.localEvent(for: item).flatMap { Open.meetingLink($0) }
    }

    private var fill: Color {
        if let task { return TLColor.project(model.snapshot.project(task.projectID)?.color) }
        return TLColor.project("slate")
    }

    /// Uma linha só: não há altura para duas.
    private var tiny: Bool { height < 34 }
    /// Sem botões nem local: só horário e título.
    private var compact: Bool { height < 42 || (width ?? .infinity) < 110 }
    private var range: String { Format.time(item.start) + " – " + Format.time(item.end) }

    /// O tamanho é fixo e o conteúdo vai por cima, recortado: texto ou botão nunca aumentam o card.
    /// Filete de 3 pt na cor do projeto e a mesma cor bem leve no fundo (TL-80).
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(8, height / 3), style: .continuous)
        let own = task?.color.map { TLColor.project($0) }
        return Color.clear
            .overlay(alignment: .topLeading) { content.padding(.leading, 3) }
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .background((own ?? fill).opacity(own != nil ? 0.24 : scheme == .dark ? 0.12 : 0.08))
            .background(TLColor.card)
            .overlay(alignment: .leading) {
                Rectangle().fill(own ?? fill).frame(width: own == nil ? 3 : 6).allowsHitTesting(false)
            }
            .clipShape(shape)
            .contentShape(shape)
            .opacity(task?.status == .done ? 0.55 : 1)
            .help(item.title + " · " + range + (conflict ? " · Conflito" : ""))
            .onTapGesture {
                if let task { model.inspected = task.id } else { model.openedMeeting = item.id }
            }
            .modifier(DragTask(id: task?.id))
    }
    @ViewBuilder private var content: some View {
        if tiny {
            Text(Format.time(item.start) + " " + item.title)
                .font(.system(size: height < 14 ? 8 : 10, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 5)
                .frame(maxHeight: .infinity, alignment: .center)
                .foregroundStyle(TLColor.text)
        } else {
            VStack(alignment: .leading, spacing: compact ? 1 : 3) {
                Text(item.title)
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .lineLimit(height >= 96 ? 2 : 1)
                Text(((width ?? .infinity) < 90 ? Format.time(item.start) : range) + (conflict ? " · conflito" : ""))
                    .font(.system(size: 10.5))
                    .foregroundStyle(TLColor.muted)
                    .lineLimit(1)
                if !compact, height >= 72, let link, !link.isEmpty {
                    Button("Entrar") { Open.web(link) }.buttonStyle(PillStyle())
                }
                if !compact, height >= 96, let place = PhysicalPlace.physical(model.localEvent(for: item)?.location),
                   model.livingCards {
                    if let address = PhysicalPlace.clean(place) {
                        Button { Open.maps(address) } label: { Label(place, systemImage: "mappin").lineLimit(1) }
                            .buttonStyle(.plain)
                            .font(.system(size: 10))
                    } else {
                        Label(place, systemImage: "door.left.hand.closed").lineLimit(1).font(.system(size: 10))
                    }
                }
            }
            .padding(.horizontal, compact ? 5 : 7)
            .padding(.vertical, compact ? 3 : 7)
            .foregroundStyle(TLColor.text)
        }
    }
}

private struct DragTask: ViewModifier {
    var themed = Themed()
    let id: UUID?
    @ViewBuilder func body(content: Content) -> some View {
        if let id { content.draggable("task:" + id.uuidString) } else { content }
    }
}

struct MoreButton: View {
    var themed = Themed()
    let group: BlockLayout.Group
    let width: CGFloat
    @State private var open = false
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Button { open = true } label: { badge }
            .buttonStyle(.plain)
            .popover(isPresented: $open) { hidden }
    }

    private var badge: some View {
        let count: String = "+\(group.hiddenCount)"
        let side: CGFloat = max(width - 2, 1)
        return Text(count)
            .font(.system(size: 10, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: side, height: 18)
            .foregroundStyle(TLColor.text)
            .overlay(Capsule().strokeBorder(TLColor.edge))
            .contentShape(Capsule())
    }

    private var hidden: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(group.items) { item in
                row(item)
            }
        }
        .padding(14)
    }

    private func row(_ item: AgendaItem) -> some View {
        let label: String = Format.time(item.start) + "  " + item.title
        return Button { pick(item) } label: {
            Text(label).font(.system(size: 13))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pick(_ item: AgendaItem) {
        open = false
        if item.id.hasPrefix("habit:") {
            model.go(.habits)
        } else if item.kind == .meeting {
            model.openedMeeting = item.id
        } else {
            model.inspected = UUID(uuidString: String(item.id.dropFirst(5)))
        }
    }
}
