import SwiftUI
import TasklineCore

struct MetricsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var weeks = 4

    var body: some View {
        let metrics = Planner.metrics(tasks: model.snapshot.tasks, today: model.today, weeks: weeks)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Métricas").font(.system(size: 22, weight: .heavy))
                    Spacer()
                    Picker("", selection: $weeks) {
                        Text("4 semanas").tag(4)
                        Text("8 semanas").tag(8)
                        Text("12 semanas").tag(12)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), alignment: .top)], spacing: 16) {
                    rate(metrics)
                    weekly(metrics)
                    hours(metrics)
                    byProject(metrics)
                }
            }
            .foregroundStyle(TLColor.text)
            .padding(20)
            .padding(.trailing, TLLayout.scrollGutter)
        }
    }

    private func box<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
        .panel()
    }

    private func rate(_ m: Planner.Metrics) -> some View {
        box("Taxa de conclusão") {
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(TLColor.line, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: 0.75 * m.rate).stroke(TLColor.butter, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Text("\(Int((m.rate * 100).rounded()))%").font(.system(size: 30, weight: .heavy))
            }
            .frame(width: 140, height: 140)
            .frame(maxWidth: .infinity)
            Text("\(m.done) feitas · \(m.open) ainda abertas no período").font(.system(size: 12)).foregroundStyle(TLColor.muted)
        }
    }

    private func weekly(_ m: Planner.Metrics) -> some View {
        let top = max(m.weekly.map(\.count).max() ?? 0, 1)
        return box("Entregas por semana") {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(m.weekly.indices, id: \.self) { index in
                    let week = m.weekly[index]
                    VStack(spacing: 4) {
                        Text("\(week.count)").font(.system(size: 10))
                        RoundedRectangle(cornerRadius: 5)
                            .fill(TLColor.project("blue"))
                            .frame(height: max(CGFloat(week.count) / CGFloat(top) * 120, 3))
                        Text(Format.short(week.weekStart)).font(.system(size: 9)).foregroundStyle(TLColor.muted).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func bar(_ label: String, value: Int, top: Int, color: Color, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.system(size: 12))
                Spacer()
                Text(text).font(.system(size: 12, weight: .bold))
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
                    .font(.system(size: 11)).foregroundStyle(TLColor.muted)
            }
        }
    }

    private func byProject(_ m: Planner.Metrics) -> some View {
        let top = m.openByProject.first?.count ?? 1
        return box("Abertas por projeto") {
            ForEach(m.openByProject.indices, id: \.self) { index in
                let row = m.openByProject[index]
                let project = model.snapshot.project(row.projectID)
                bar(project?.name ?? "Sem projeto", value: row.count, top: top,
                    color: TLColor.project(project?.color), text: "\(row.count)")
            }
        }
    }
}
