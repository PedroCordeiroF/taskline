import SwiftUI
import TasklineCore

/// "Urgentes e sem hora", só no iPhone. Ao arrastar, ela desce e revela a agenda.
struct TrayView: View {
    enum Filter: String, CaseIterable { case all = "Todas", urgent = "Urgentes", noTime = "Sem hora" }

    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter: Filter = .all

    private var urgent: [TaskItem] {
        let found = Urgency.urgent(model.snapshot.tasks, today: model.today)
        return found.visible + found.hidden
    }

    private var noTime: [TaskItem] {
        let shown = Set(urgent.map(\.id))
        return model.snapshot.tasks.filter { task in
            task.isOpen && task.scheduledAt == nil && !shown.contains(task.id)
                && (task.dueDate == nil || task.dueDate == model.today)
        }
    }

    private var list: [TaskItem] {
        switch filter {
        case .all: return urgent + noTime
        case .urgent: return urgent
        case .noTime: return noTime
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.trayOpen { expanded }
        }
        .background(TLColor.dock, in: UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous).stroke(TLColor.line))
        .padding(.horizontal, model.barDocked ? 0 : 14)
        .padding(.bottom, model.barDocked ? 0 : 6)
        // desce sem sair da hierarquia, senão o gesto em andamento é cancelado
        .offset(y: model.drag == nil ? 0 : model.screen.height)
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.82), value: model.drag == nil)
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.82), value: model.trayOpen)
    }

    private var header: some View {
        let count = urgent.count + noTime.count
        return Button { model.trayOpen.toggle() } label: {
            VStack(spacing: 5) {
                Capsule().fill(TLColor.edge).frame(width: 40, height: 4)
                HStack(spacing: 8) {
                    Text("Urgentes e sem hora · \(count)").font(.subheadline.weight(.bold)).lineLimit(1)
                    if !model.trayOpen, let first = urgent.first {
                        Text(first.title).font(.caption).foregroundStyle(TLColor.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: model.trayOpen ? "chevron.down" : "chevron.up").font(.caption.weight(.bold))
                }
            }
            .foregroundStyle(TLColor.text)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var expanded: some View {
        VStack(spacing: 8) {
            Picker("Filtro", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            ScrollView {
                LazyVStack(spacing: 8) {
                    if list.isEmpty { EmptyNote(text: "Nada por aqui.") }
                    ForEach(list) { TrayRow(task: $0) }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .scrollDisabled(model.drag != nil)
        }
        .frame(height: model.screen.height * 0.46)
    }
}

/// Só a alça arrasta (segurar 0,28 s), para o resto do cartão rolar a lista. O botão + faz o mesmo sem arrastar.
private struct TrayRow: View {
    @EnvironmentObject private var model: AppModel
    let task: TaskItem
    @GestureState private var holding = false

    var body: some View {
        HStack(spacing: 4) {
            grip
            TaskCard(task: task, inTray: true)
        }
            .onChange(of: holding) { _, value in
                if value { return }
                // o sistema cancelou o gesto sem chamar onEnded
                Task { @MainActor in
                    if model.drag?.taskID == task.id { model.cancelDrag() }
                }
            }
            .accessibilityAction(named: "Agendar no próximo horário") {
                model.scheduleNext(task, on: model.today)
            }
    }

    private var grip: some View {
        Image(systemName: "line.3.horizontal")
            .font(.body.weight(.bold))
            .foregroundStyle(TLColor.muted)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .gesture(drag)
            .accessibilityLabel("Arrastar " + task.title + " para a agenda")
    }

    private var drag: some Gesture {
        LongPressGesture(minimumDuration: 0.28)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .updating($holding) { _, state, _ in state = true }
            .onChanged { value in
                guard case .second(true, let moved) = value else { return }
                // antes do primeiro movimento o dedo conta como "cancelar"
                let point = moved?.location ?? CGPoint(x: model.screen.width / 2, y: model.screen.height)
                if model.drag == nil {
                    model.beginDrag(task, at: point)
                }
                model.moveDrag(to: point)
            }
            .onEnded { _ in model.endDrag() }
    }
}

/// Régua do dia enquanto se arrasta: só as janelas livres aceitam a tarefa.
struct DragOverlay: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let drag = model.drag {
            layer(drag)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    private func layer(_ drag: DragState) -> some View {
        let ruler = model.ruler
        let agenda = model.display.agenda(on: drag.day)
        let width = model.screen.width
        return ZStack(alignment: .topLeading) {
            TLColor.bg.opacity(0.96)
            dayChips(drag, width: width)
            hours(ruler, width: width)
            busy(agenda, day: drag.day, ruler: ruler, width: width)
            if let start = drag.start { preview(drag, start: start, ruler: ruler, width: width) }
            footer(drag, width: width)
            ghost(drag)
        }
        .frame(width: width, height: model.screen.height, alignment: .topLeading)
    }

    private func dayChips(_ drag: DragState, width: CGFloat) -> some View {
        HStack(spacing: 6) {
            ForEach(model.dragDays, id: \.self) { day in
                VStack(spacing: 2) {
                    Text(Format.weekday(day)).font(.caption2)
                    Text(Format.number(day)).font(.headline)
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(day == drag.day ? TLColor.ink : TLColor.text)
                .background(day == drag.day ? TLColor.butter : TLColor.card, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(.horizontal, 8)
        .frame(width: width)
        .offset(y: CGFloat(model.ruler.top) - 72)
    }

    private func hours(_ ruler: DayRuler, width: CGFloat) -> some View {
        ForEach(ruler.startMinute / 60...ruler.endMinute / 60, id: \.self) { hour in
            HStack(spacing: 6) {
                Text(String(format: "%02d:00", hour))
                    .font(.system(size: 11))
                    .foregroundStyle(TLColor.muted)
                    .frame(width: 44, alignment: .trailing)
                Rectangle().fill(TLColor.line).frame(height: 1)
            }
            .frame(width: width - 12, height: 14)
            .offset(y: CGFloat(ruler.y(minute: hour * 60)) - 7)
        }
    }

    /// Altura sempre proporcional (sem mínimo) e colunas em conflito: nada cobre nada.
    private func busy(_ agenda: [AgendaItem], day: Day, ruler: DayRuler, width: CGFloat) -> some View {
        let window = DateInterval(start: day.date(minute: ruler.startMinute), end: day.date(minute: ruler.endMinute))
        let groups = BlockLayout.groups(agenda, window: window)
        let area = max(width - 76, 1)
        return ZStack(alignment: .topLeading) {
            ForEach(groups.indices, id: \.self) { index in
                busyGroup(groups[index], day: day, ruler: ruler, area: area)
            }
        }
    }

    private func busyGroup(_ group: BlockLayout.Group, day: Day, ruler: DayRuler, area: CGFloat) -> some View {
        let badge: CGFloat = group.hiddenCount > 0 ? 30 : 0
        let column = (area - badge) / CGFloat(max(group.columns, 1))
        return ZStack(alignment: .topLeading) {
            ForEach(group.blocks, id: \.item.id) { block in
                let top = y(block.start, day: day, ruler: ruler)
                busyBlock(block.item, height: max(y(block.end, day: day, ruler: ruler) - top - 1, 1))
                    .frame(width: max(column - 2, 1))
                    .offset(x: 62 + CGFloat(block.column) * column, y: top)
            }
            if group.hiddenCount > 0 {
                Text("+\(group.hiddenCount)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(TLColor.text)
                    .frame(width: badge)
                    .offset(x: 62 + area - badge, y: y(group.start, day: day, ruler: ruler))
            }
        }
    }

    private func y(_ date: Date, day: Day, ruler: DayRuler) -> CGFloat {
        CGFloat(ruler.y(minute: Int(date.timeIntervalSince(day.date()) / 60)))
    }

    private func busyBlock(_ item: AgendaItem, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(8, height / 3))
        return shape.fill(TLColor.card2)
            .overlay(alignment: .leading) {
                if height >= 8 {
                    Text(Format.time(item.start) + " " + item.title)
                        .font(.system(size: height >= 13 ? 11 : 8, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .foregroundStyle(TLColor.muted)
                }
            }
            .frame(height: height)
            .clipShape(shape)
    }

    /// Ocupa exatamente o horário escolhido; quando é curto demais para texto, o rodapé mostra.
    private func preview(_ drag: DragState, start: Date, ruler: DayRuler, width: CGFloat) -> some View {
        let from = Int(start.timeIntervalSince(drag.day.date()) / 60)
        let top = CGFloat(ruler.y(minute: from))
        let height = max(CGFloat(ruler.y(minute: from + drag.minutes)) - top - 1, 2)
        let shape = RoundedRectangle(cornerRadius: min(10, height / 3))
        return shape.fill(TLColor.project(drag.colorName))
            .overlay(alignment: .leading) {
                if height >= 13 {
                    Text(range(drag, start: start) + " · " + drag.title)
                        .font(.system(size: 11, weight: .bold))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .foregroundStyle(TLColor.ink)
                }
            }
            .overlay(shape.strokeBorder(TLColor.butter, lineWidth: min(2, height / 4)))
            .frame(width: max(width - 76, 1), height: height)
            .clipShape(shape)
            .offset(x: 62, y: top)
    }

    private func range(_ drag: DragState, start: Date) -> String {
        Format.time(start) + "–" + Format.time(start.addingTimeInterval(Double(drag.minutes) * 60))
    }

    private func footer(_ drag: DragState, width: CGFloat) -> some View {
        Text(model.dragCancels ? "Solte para cancelar" : (drag.start.map { "Solte para encaixar · " + range(drag, start: $0) } ?? "Ocupado. Procure um espaço livre."))
            .font(.footnote.weight(.bold))
            .foregroundStyle(model.dragCancels ? TLColor.red : TLColor.muted)
            .frame(width: width)
            .offset(y: CGFloat(model.ruler.bottom) + 40)
    }

    private func ghost(_ drag: DragState) -> some View {
        Text(drag.title)
            .font(.caption.weight(.bold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: 200)
            .foregroundStyle(TLColor.ink)
            .background(TLColor.project(drag.colorName), in: Capsule())
            .shadow(radius: 8)
            .position(x: drag.location.x, y: drag.location.y - 44)
            .opacity(drag.start == nil ? 1 : 0.55)
    }
}
