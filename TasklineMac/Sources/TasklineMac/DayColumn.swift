import SwiftUI
import TasklineCore

/// Agenda proporcional de um dia: até 3 lado a lado em conflito e "+N".
struct DayColumn: View {
    @EnvironmentObject private var model: AppModel
    let day: Day
    let startHour: Int
    let endHour: Int
    let points: CGFloat
    var gutter: CGFloat = 52
    var suggestions: [Planner.Suggestion] = []

    private var height: CGFloat { CGFloat((endHour - startHour) * 60) * points }
    private var window: DateInterval { Planner.workday(day, from: startHour * 60, to: endHour * 60) }

    private var clusters: [OverlapLayout.Cluster] {
        let inside = model.display.agenda(on: day).filter { $0.start < window.end && $0.end > window.start }
        return OverlapLayout.clusters(inside)
    }

    private func y(_ date: Date) -> CGFloat {
        let clamped = min(max(date, window.start), window.end)
        return CGFloat(clamped.timeIntervalSince(window.start) / 60) * points
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                hourLines(width: geo.size.width)
                ForEach(clusters.indices, id: \.self) { index in
                    clusterView(clusters[index], width: geo.size.width - gutter)
                }
                ForEach(suggestions) { suggestion in
                    ghost(suggestion, width: geo.size.width - gutter)
                }
                nowMarker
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

    private func hourLines(width: CGFloat) -> some View {
        ForEach(startHour...endHour, id: \.self) { hour in
            HStack(spacing: 6) {
                Text(gutter > 30 ? String(format: "%02d:00", hour) : "")
                    .font(.system(size: 10))
                    .foregroundStyle(TLColor.muted)
                    .frame(width: max(gutter - 8, 0), alignment: .trailing)
                Rectangle().fill(TLColor.line).frame(height: 1)
            }
            .frame(width: width, height: 12)
            .offset(y: CGFloat((hour - startHour) * 60) * points - 6)
        }
    }

    private func clusterView(_ cluster: OverlapLayout.Cluster, width: CGFloat) -> some View {
        let extra: CGFloat = cluster.hiddenCount > 0 ? 40 : 0
        let columnWidth = max((width - extra) / CGFloat(max(cluster.visibleColumnCount, 1)), 10)
        let top = y(cluster.items.first?.item.start ?? window.start)
        return ZStack(alignment: .topLeading) {
            ForEach(cluster.visible, id: \.item.id) { placed in
                AgendaBlock(item: placed.item, conflict: cluster.isConflict)
                    .frame(width: columnWidth - 6,
                           height: max(y(placed.item.end) - y(placed.item.start) - TLLayout.blockGap, 20))
                    .offset(x: gutter + CGFloat(placed.columnIndex) * columnWidth,
                            y: y(placed.item.start) + TLLayout.blockGap / 2)
            }
            if cluster.hiddenCount > 0 {
                MoreButton(cluster: cluster).offset(x: gutter + width - extra + 2, y: top + 4)
            }
        }
    }

    private func ghost(_ suggestion: Planner.Suggestion, width: CGFloat) -> some View {
        let end = suggestion.start.addingTimeInterval(Double(suggestion.minutes) * 60)
        return Text(suggestion.title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(TLColor.text)
            .padding(6)
            .frame(width: width - 6, height: max(y(end) - y(suggestion.start) - TLLayout.blockGap, 20), alignment: .topLeading)
            .background(TLColor.butter.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(TLColor.butter, style: StrokeStyle(lineWidth: 2, dash: [5])))
            .offset(x: gutter, y: y(suggestion.start) + TLLayout.blockGap / 2)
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
    @EnvironmentObject private var model: AppModel
    let item: AgendaItem
    let conflict: Bool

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

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(Format.time(item.start) + " – " + Format.time(item.end)).lineLimit(1)
                if conflict { Text("Conflito").fontWeight(.bold) }
            }
            .font(.system(size: 10))
            Text(item.title).font(.system(size: 12, weight: .bold)).lineLimit(2)
            if let link, !link.isEmpty {
                Button("Entrar") { Open.web(link) }.buttonStyle(PillStyle(onPastel: true))
            }
            if let place = model.localEvent(for: item)?.location, !place.isEmpty, model.livingCards {
                Button { Open.maps(place) } label: { Label(place, systemImage: "mappin").lineLimit(1) }
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(TLColor.ink)
        .background(fill, in: shape)
        .clipShape(shape)
        .opacity(task?.status == .done ? 0.55 : 1)
        .onTapGesture { if let task { model.inspected = task.id } }
        .modifier(DragTask(id: task?.id))
    }
}

private struct DragTask: ViewModifier {
    let id: UUID?
    @ViewBuilder func body(content: Content) -> some View {
        if let id { content.draggable("task:" + id.uuidString) } else { content }
    }
}

struct MoreButton: View {
    let cluster: OverlapLayout.Cluster
    @State private var open = false

    var body: some View {
        Button("+\(cluster.hiddenCount)") { open = true }
            .buttonStyle(PillStyle())
            .popover(isPresented: $open) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(cluster.items, id: \.item.id) { placed in
                        Text(Format.time(placed.item.start) + "  " + placed.item.title).font(.system(size: 13))
                    }
                }
                .padding(14)
            }
    }
}
