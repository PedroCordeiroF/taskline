import SwiftUI
import TasklineCore

struct BriefingView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button("← Voltar") { model.showBriefing = false }.buttonStyle(PillStyle())
                Text("Briefing 07:00").font(.system(size: 30, weight: .heavy))
                if let briefing = model.snapshot.briefing(model.today) {
                    pulse(briefing)
                    pending(briefing)
                    news(briefing)
                    Button("Marcar como lido e voltar") {
                        model.perform([.markBriefingRead(date: model.today, at: Date())])
                        model.showBriefing = false
                    }
                    .buttonStyle(PillStyle(filled: true))
                } else {
                    EmptyNote(text: "O briefing de hoje ainda não chegou.")
                }
            }
            .foregroundStyle(TLColor.text)
            .frame(maxWidth: 720, alignment: .leading)
            .padding(28)
            .padding(.trailing, TLLayout.scrollGutter)
            .frame(maxWidth: .infinity)
        }
    }

    private func pulse(_ briefing: DailyBriefing) -> some View {
        let agenda = model.display.agenda(on: model.today)
        let meetings = agenda.filter { $0.kind == .meeting }.count
        let free = IntervalUnion.minutes(IntervalUnion.free(agenda, in: Planner.workday(model.today)))
        let line = "\(meetings) reuniões · \(OverlapLayout.conflictCount(agenda)) conflitos · \(Format.hours(free)) livres"
        return VStack(alignment: .leading, spacing: 8) {
            Text("Pulso do dia").font(.headline)
            Text(line)
            if let habits = model.habitData?.briefingLine(model.today) { Text(habits) }
            if let summary = briefing.payload.summary { Text(summary) }
            ForEach(briefing.payload.warnings ?? [], id: \.self) { Text("⚠︎ " + $0) }
        }
        .foregroundStyle(TLColor.ink)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TLColor.butter, in: RoundedRectangle(cornerRadius: TLLayout.cardRadius))
    }

    private func pending(_ briefing: DailyBriefing) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pendências dos agentes").font(.headline)
            let list = briefing.payload.agentPending ?? []
            if list.isEmpty { EmptyNote(text: "Nenhuma pendência.") }
            ForEach(list, id: \.ref) { item in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.system(size: 14, weight: .bold))
                        Text([item.agent, item.status].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 11)).foregroundStyle(TLColor.muted)
                        if let step = item.nextStep { Text(step).font(.system(size: 12)) }
                    }
                    Spacer()
                    if model.snapshot.briefingTask(ref: item.ref) == nil {
                        Button("Virar tarefa") { model.turnIntoTask(item.ref) }.buttonStyle(PillStyle())
                    } else {
                        Text("Em Urgentes").font(.system(size: 12, weight: .semibold)).foregroundStyle(TLColor.muted)
                    }
                }
                .padding(14)
                .panel(TLLayout.blockRadius)
            }
        }
    }

    private func news(_ briefing: DailyBriefing) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Top 5 tech").font(.headline)
            let list = Array((briefing.payload.news ?? []).prefix(5))
            if list.isEmpty { EmptyNote(text: "Sem notícias hoje.") }
            ForEach(list.indices, id: \.self) { index in
                let item = list[index]
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.category ?? "Tecnologia")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .foregroundStyle(TLColor.ink)
                        .background(TLColor.project(TLPalette.names[index % TLPalette.names.count]), in: Capsule())
                    Button(item.title) { Open.web(item.url) }.buttonStyle(.link).font(.system(size: 14, weight: .semibold))
                    if let summary = item.summary { Text(summary).font(.system(size: 12)) }
                    if let source = item.source { Text(source).font(.system(size: 11)).foregroundStyle(TLColor.muted) }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .panel(TLLayout.blockRadius)
            }
        }
    }
}
