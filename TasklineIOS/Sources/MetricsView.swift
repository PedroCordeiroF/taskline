import SwiftUI
import TasklineCore

struct MetricsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var weeks = 4

    var body: some View {
        let metrics = Planner.metrics(tasks: model.snapshot.tasks, today: model.today, weeks: weeks)
        return ScreenScroll {
            VStack(alignment: .leading, spacing: 14) {
                Text("Métricas").font(.title3.weight(.heavy))
                PillSegments("Período", selection: $weeks, options: [4, 8, 12], expands: true) { "\($0) semanas" }
                rate(metrics)
                weekly(metrics)
                hours(metrics)
                byProject(metrics)
                if model.habitData?.active.isEmpty == false {
                    Text("Métricas · Hábitos").font(.headline)
                    HabitMonthCards(host: model)
                }
            }
            .foregroundStyle(TLColor.text)
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
    }

    private func box<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    private func arc(_ fraction: Double, color: Color) -> some View {
        Circle()
            .trim(from: 0, to: 0.75 * fraction)
            .stroke(color, style: StrokeStyle(lineWidth: 16, lineCap: .round))
            .rotationEffect(.degrees(135))
    }

    private func rate(_ m: Planner.Metrics) -> some View {
        box("Taxa de conclusão") {
            ZStack {
                arc(1, color: TLColor.line)
                arc(m.rate, color: TLColor.butter)
                Text("\(Int((m.rate * 100).rounded()))%").font(.largeTitle.weight(.heavy))
            }
            .frame(width: 140, height: 140)
            .frame(maxWidth: .infinity)
            Text("\(m.done) feitas · \(m.open) ainda abertas no período").font(.caption).foregroundStyle(TLColor.muted)
        }
    }

    private func weekly(_ m: Planner.Metrics) -> some View {
        let top = max(m.weekly.map(\.count).max() ?? 0, 1)
        return box("Entregas por semana") {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(m.weekly.indices, id: \.self) { index in
                    week(Format.short(m.weekly[index].weekStart), count: m.weekly[index].count, top: top)
                }
            }
        }
    }

    private func week(_ label: String, count: Int, top: Int) -> some View {
        VStack(spacing: 4) {
            Text("\(count)").font(.caption2)
            RoundedRectangle(cornerRadius: 5)
                .fill(TLColor.project("blue"))
                .frame(height: max(CGFloat(count) / CGFloat(top) * 110, 3))
            Text(label).font(.system(size: 9)).foregroundStyle(TLColor.muted).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    private func bar(_ label: String, value: Int, top: Int, color: Color, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.footnote)
                Spacer()
                Text(text).font(.footnote.weight(.bold))
            }
            GeometryReader { geo in
                Capsule().fill(color).frame(width: max(geo.size.width * CGFloat(value) / CGFloat(max(top, 1)), 3))
            }
            .frame(height: 10)
        }
    }

    private func hours(_ m: Planner.Metrics) -> some View {
        let top = max(m.plannedMinutes, m.completedMinutes)
        return box("Horas planejadas e concluídas") {
            bar("Planejadas", value: m.plannedMinutes, top: top, color: TLColor.project("slate"), text: Format.hours(m.plannedMinutes))
            bar("Concluídas", value: m.completedMinutes, top: top, color: TLColor.project("mint"), text: Format.hours(m.completedMinutes))
            if m.withoutDuration > 0 {
                Text("\(m.withoutDuration) entregas sem duração não entram nas horas.")
                    .font(.caption2).foregroundStyle(TLColor.muted)
            }
        }
    }

    private func byProject(_ m: Planner.Metrics) -> some View {
        let top = m.openByProject.first?.count ?? 1
        return box("Abertas por projeto") {
            ForEach(m.openByProject.indices, id: \.self) { index in
                projectBar(m.openByProject[index].projectID, count: m.openByProject[index].count, top: top)
            }
        }
    }

    private func projectBar(_ id: UUID?, count: Int, top: Int) -> some View {
        let project = model.snapshot.project(id)
        return bar(project?.name ?? "Sem projeto", value: count, top: top,
                   color: TLColor.project(project?.color), text: "\(count)")
    }
}
