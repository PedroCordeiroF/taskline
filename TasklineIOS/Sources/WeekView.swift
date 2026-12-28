import SwiftUI
import TasklineCore

/// Faixa de dias e um fluxo contínuo, como a lista do Calendário.
struct WeekView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var days: [Day] {
        let monday = Planner.weekStart(model.today)
        return (0..<21).map { monday.adding(days: $0) }
    }

    var body: some View {
        // uma conta por dia e por desenho; a tira e a lista usam o mesmo resultado
        let agendas = Dictionary(uniqueKeysWithValues: days.map { ($0, model.display.agenda(on: $0)) })
        let nextID = AgendaItem.nextMeetingID(model.display.agenda(on: model.today), after: model.now)
        let done = Set(model.snapshot.tasks.filter { $0.status == .done }.map { "task:" + $0.id.uuidString })
        return ScrollViewReader { proxy in
            VStack(spacing: 8) {
                Text("Semana")
                    .font(.title3.weight(.heavy))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                strip(proxy, agendas: agendas)
                ScreenScroll {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(days, id: \.self) { day in
                            DaySection(day: day, agenda: agendas[day] ?? [], done: done, nextID: nextID).id(day)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .foregroundStyle(TLColor.text)
            .onAppear { proxy.scrollTo(model.weekDay, anchor: .top) }
        }
    }

    private func strip(_ proxy: ScrollViewProxy, agendas: [Day: [AgendaItem]]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(days, id: \.self) { day in chip(day, busy: !(agendas[day] ?? []).isEmpty, proxy: proxy) }
            }
            .padding(.horizontal, 16)
        }
    }
    private func chip(_ day: Day, busy: Bool, proxy: ScrollViewProxy) -> some View {
        let selected = day == model.weekDay
        return Button {
            model.weekDay = day
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { proxy.scrollTo(day, anchor: .top) }
        } label: {
            VStack(spacing: 3) {
                Text(Format.weekday(day)).font(.caption2)
                Text(Format.number(day)).font(.headline)
                Circle().fill(busy ? (selected ? TLColor.ink : TLColor.text) : Color.clear).frame(width: 5, height: 5)
            }
            .frame(width: 46, height: 60)
            .foregroundStyle(selected ? TLColor.ink : TLColor.text)
            .background(selected ? TLColor.butter : TLColor.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(day == model.today ? TLColor.butter : TLColor.line))
        }
        .buttonStyle(.plain)
    }
}

private struct DaySection: View {
    @EnvironmentObject private var model: AppModel
    let day: Day
    let agenda: [AgendaItem]
    let done: Set<String>
    let nextID: String?

    private var rows: [DayTimeline.Row] {
        DayTimeline.rows(agenda, window: Planner.workday(day), done: done)
            .filter { if case .free = $0 { return false } else { return true } }
    }

    private var allDay: [CalendarEvent] {
        model.display.events.filter { $0.allDay && Day(date: $0.startsAt) <= day && day.date() < $0.endsAt }
    }

    var body: some View {
        let list = rows
        return VStack(alignment: .leading, spacing: 8) {
            Text(Format.longDay(day))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(day == model.today ? TLColor.text : TLColor.muted)
                .padding(.top, 6)
            ForEach(allDay, id: \.eventKey) { event in
                Text("Dia inteiro · " + event.title)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(TLColor.card2, in: Capsule())
            }
            if list.isEmpty {
                Text("Dia livre").font(.footnote).foregroundStyle(TLColor.muted)
            }
            ForEach(list) { row in
                switch row {
                case .free: EmptyView()
                case .single(let item): AgendaItemView(item: item, nextID: nextID)
                case .conflict(let overlap, let items): ConflictGroup(overlap: overlap, items: items, nextID: nextID)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
