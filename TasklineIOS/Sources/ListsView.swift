import SwiftUI
import TasklineCore

struct ListsView: View {
    enum Mode: String, CaseIterable { case card = "Card", simple = "Simples", table = "Tabela" }

    @EnvironmentObject private var model: AppModel
    @State private var mode: Mode = .card
    @State private var project: UUID?
    @State private var onlyUrgent = false
    @State private var onlyAgent = false

    private var tasks: [TaskItem] {
        let archive = model.listTab == .archive
        return model.snapshot.liveTasks.filter { task in
            guard archive ? !task.isOpen : task.isOpen else { return false }
            if let project, task.projectID != project { return false }
            if onlyUrgent && !Urgency.isUrgent(task, today: model.today) { return false }
            if onlyAgent && task.agentName == nil { return false }
            return true
        }
        .sorted { ($0.dueDate?.value ?? "9999", $0.title) < ($1.dueDate?.value ?? "9999", $1.title) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lista").font(.title3.weight(.heavy)).padding(.horizontal, 16).padding(.top, 8)
            Picker("Lista", selection: $model.listTab) {
                ForEach(ListTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            if model.listTab != .proposals { filters }
            TrackedScroll {
                LazyVStack(spacing: 10) {
                    if model.listTab == .proposals {
                        proposals
                    } else {
                        rows
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .foregroundStyle(TLColor.text)
    }

    private var filters: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        Button("Todos os projetos") { project = nil }
                        ForEach(model.snapshot.projects) { item in
                            Button(item.name) { project = item.id }
                        }
                    } label: {
                        Text(model.snapshot.project(project)?.name ?? "Todos os projetos")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .overlay(Capsule().strokeBorder(TLColor.edge))
                    }
                    Button("Urgentes") { onlyUrgent.toggle() }.buttonStyle(PillStyle(filled: onlyUrgent))
                    Button("Com agente") { onlyAgent.toggle() }.buttonStyle(PillStyle(filled: onlyAgent))
                }
                .padding(.horizontal, 16)
            }
            Picker("Modo", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var rows: some View {
        let list = tasks
        if list.isEmpty {
            EmptyNote(text: model.listTab == .archive ? "O que você concluir aparece aqui." : "Nenhuma tarefa com esses filtros.")
        }
        if mode == .table, !list.isEmpty { tableHeader }
        ForEach(list) { task in
            VStack(alignment: .leading, spacing: 4) {
                if mode == .table {
                    tableRow(task)
                } else {
                    TaskCard(task: task, forceSimple: mode == .simple)
                }
                if model.listTab == .archive { restore(task) }
            }
        }
    }

    private var tableHeader: some View {
        HStack {
            Text("Título").frame(maxWidth: .infinity, alignment: .leading)
            Text("Prazo").frame(width: 52, alignment: .leading)
            Text("Prior.").frame(width: 52, alignment: .leading)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(TLColor.muted)
    }

    private func tableRow(_ task: TaskItem) -> some View {
        Button { model.inspected = task.id } label: {
            HStack {
                Circle().fill(TLColor.project(model.snapshot.project(task.projectID)?.color)).frame(width: 8, height: 8)
                Text(task.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(task.dueDate.map { Format.short($0) } ?? "—").frame(width: 52, alignment: .leading)
                Text(PriorityName.of(task.priority)).frame(width: 52, alignment: .leading)
            }
            .font(.footnote)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { TaskActions(task: task) }
    }

    private func restore(_ task: TaskItem) -> some View {
        Button("Restaurar") {
            var fields: JSONObject = ["archived_at": .null]
            if task.status == .done || task.status == .canceled { fields["status"] = .string("todo") }
            model.patch(task.id, fields)
        }
        .buttonStyle(PillStyle())
    }

    @ViewBuilder private var proposals: some View {
        if model.snapshot.proposals.isEmpty { EmptyNote(text: "Nenhuma proposta.") }
        ForEach(model.snapshot.proposals) { ProposalRow(proposal: $0) }
    }
}

struct ProposalRow: View {
    @EnvironmentObject private var model: AppModel
    let proposal: AgentProposal
    @State private var editing = false
    @State private var date = Date()

    private var title: String {
        model.snapshot.task(proposal.taskID)?.title ?? proposal.payload["title"]?.stringValue ?? "Nova tarefa"
    }

    private var kind: String {
        switch proposal.kind {
        case .schedule: return "Agendar"
        case .create: return "Criar"
        case .deadline: return "Prazo"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kind + " · " + title).font(.subheadline.weight(.bold))
            Text(proposal.reason).font(.footnote)
            Text("Proposta de " + proposal.agent).font(.caption2).foregroundStyle(TLColor.muted)
            HStack(spacing: 8) {
                if proposal.status == .pending {
                    Button("Aceitar") { decide(true) }.buttonStyle(PillStyle(filled: true))
                    Button("Editar") { editing = true }.buttonStyle(PillStyle())
                    Button("Descartar") { decide(false) }.buttonStyle(PillStyle())
                } else {
                    Text(proposal.status == .discarded ? "Descartada" : "Aceita").foregroundStyle(TLColor.muted)
                    Spacer()
                    Button("Desfazer") { model.perform([.undoProposal(id: proposal.id)]) }.buttonStyle(PillStyle())
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(TLMetrics.blockRadius)
        .sheet(isPresented: $editing) { editor }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 14) {
            DatePicker(proposal.kind == .deadline ? "Prazo" : "Horário", selection: $date,
                       displayedComponents: proposal.kind == .deadline ? [.date] : [.date, .hourAndMinute])
            Button("Aceitar assim") {
                let edit: JSONObject = proposal.kind == .deadline
                    ? ["due_date": .day(Day(date: date))]
                    : ["scheduled_at": .date(date)]
                decide(true, edit: edit)
                editing = false
            }
            .buttonStyle(PillStyle(filled: true))
        }
        .padding(20)
        .environment(\.timeZone, .app)
        .presentationDetents([.medium])
    }

    private func decide(_ accept: Bool, edit: JSONObject? = nil) {
        model.perform([.decideProposal(id: proposal.id, accept: accept, edit: edit, localTaskID: UUID())])
    }
}
