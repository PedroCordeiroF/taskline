import SwiftUI
import TasklineCore

/// Card compacto no topo de Hoje.
struct BriefingCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let briefing = model.snapshot.briefing(model.today) {
            Button { model.showBriefing = true } label: {
                HStack(spacing: 8) {
                    Text("Briefing 07:00").font(.subheadline.weight(.bold))
                    Text(briefing.isNew ? "novo" : "lido")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(briefing.isNew ? TLColor.ink : TLColor.muted)
                        .background(briefing.isNew ? TLColor.butter : TLColor.card2, in: Capsule())
                    if briefing.isNew {
                        Text(briefing.payload.summary ?? "").font(.caption).foregroundStyle(TLColor.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text("Abrir →").font(.caption.weight(.semibold))
                }
                .foregroundStyle(TLColor.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(TLColor.butter.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(TLColor.butter.opacity(0.7)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

struct BriefingView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Briefing 07:00").font(.largeTitle.weight(.heavy))
                if let briefing = model.snapshot.briefing(model.today) {
                    pulse(briefing)
                    pending(briefing)
                    news(briefing)
                } else {
                    EmptyNote(text: "O briefing de hoje ainda não chegou.")
                }
            }
            .foregroundStyle(TLColor.text)
            .padding(16)
        }
        .background(TLColor.bg)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                model.perform([.markBriefingRead(date: model.today, at: Date())])
                model.showBriefing = false
            } label: {
                Text("Marcar como lido e voltar").frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(PillStyle(filled: true))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(TLColor.bg)
        }
    }

    private func pulse(_ briefing: DailyBriefing) -> some View {
        let agenda = model.display.agenda(on: model.today)
        let meetings = agenda.filter { $0.kind == .meeting }.count
        let free = IntervalUnion.minutes(IntervalUnion.free(agenda, in: Planner.workday(model.today)))
        return Button { model.showBriefing = false } label: {
            VStack(alignment: .leading, spacing: 10) {
                Text("Pulso do dia").font(.headline)
                HStack(spacing: 8) {
                    block("\(meetings)", "reuniões")
                    block("\(OverlapLayout.conflictCount(agenda))", "conflitos")
                    block(Format.hours(free), "livres")
                }
                if let habits = model.habitData?.briefingLine(model.today) { Text(habits).font(.footnote) }
                if let summary = briefing.payload.summary { Text(summary).font(.subheadline) }
                ForEach(briefing.payload.warnings ?? [], id: \.self) { Text("⚠︎ " + $0).font(.footnote) }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(TLColor.ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TLColor.butter, in: RoundedRectangle(cornerRadius: TLMetrics.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func block(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.heavy))
            Text(label).font(.caption2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
    }

    private func pending(_ briefing: DailyBriefing) -> some View {
        let list = briefing.payload.agentPending ?? []
        return VStack(alignment: .leading, spacing: 10) {
            Text("Pendências dos agentes").font(.headline)
            if list.isEmpty { EmptyNote(text: "Nenhuma pendência.") }
            ForEach(list, id: \.ref) { item in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.subheadline.weight(.bold))
                        Text([item.agent, item.status].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(TLColor.muted)
                        if let step = item.nextStep { Text(step).font(.footnote) }
                    }
                    Spacer(minLength: 6)
                    if model.snapshot.briefingTask(ref: item.ref) == nil {
                        Button("Virar tarefa") { model.turnIntoTask(item.ref) }.buttonStyle(PillStyle())
                    } else {
                        Text("Na bandeja").font(.caption.weight(.semibold)).foregroundStyle(TLColor.muted)
                    }
                }
                .padding(14)
                .panel(TLMetrics.blockRadius)
            }
        }
    }

    private func news(_ briefing: DailyBriefing) -> some View {
        let list = Array((briefing.payload.news ?? []).prefix(5))
        return VStack(alignment: .leading, spacing: 10) {
            Text("Top 5 tech").font(.headline)
            if list.isEmpty { EmptyNote(text: "Sem notícias hoje.") }
            ForEach(list.indices, id: \.self) { index in
                newsRow(list[index].category, list[index].title, list[index].summary, list[index].source,
                        list[index].url, color: TLPalette.names[index % TLPalette.names.count])
            }
        }
    }

    private func newsRow(_ category: String?, _ title: String, _ summary: String?, _ source: String?,
                         _ url: String, color: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(category ?? "Tecnologia")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .foregroundStyle(TLColor.ink)
                .background(TLColor.project(color), in: Capsule())
            Button { Links.web(url) } label: {
                Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            if let summary { Text(summary).font(.footnote) }
            if let source { Text(source).font(.caption2).foregroundStyle(TLColor.muted) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(TLMetrics.blockRadius)
    }
}
