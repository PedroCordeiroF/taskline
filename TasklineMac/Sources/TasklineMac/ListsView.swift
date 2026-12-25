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
        VStack(alignment: .leading, spacing: 12) {
            tabs
            if model.listTab == .proposals {
                ProposalsView()
            } else {
                filters
                content
            }
        }
        .padding(20)
    }

    private var tabs: some View {
        Picker("", selection: $model.listTab) {
            ForEach(ListTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }

    private var filters: some View {
        HStack(spacing: 10) {
            Picker("Projeto", selection: $project) {
                Text("Todos").tag(UUID?.none)
                ForEach(model.snapshot.projects) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            .fixedSize()
            Toggle("Urgentes", isOn: $onlyUrgent)
            Toggle("Com agente", isOn: $onlyAgent)
            Spacer()
            Picker("", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }

    @ViewBuilder private var content: some View {
        if tasks.isEmpty {
            EmptyNote(text: model.listTab == .archive ? "O que você concluir aparece aqui." : "Nenhuma tarefa com esses filtros.")
            Spacer()
        } else if mode == .table {
            table
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: mode == .card ? 260 : 600), alignment: .top)], spacing: 10) {
                    ForEach(tasks) { task in
                        VStack(alignment: .leading, spacing: 4) {
                            TaskCard(task: task, forceSimple: mode == .simple)
                            if model.listTab == .archive { restore(task) }
                        }
                    }
                }
                .padding(.trailing, TLLayout.scrollGutter)
            }
        }
    }

    private func restore(_ task: TaskItem) -> some View {
        Button("Restaurar") {
            var fields: JSONObject = ["archived_at": .null]
            if task.status == .done || task.status == .canceled { fields["status"] = .string("todo") }
            model.patch(task.id, fields)
        }
        .buttonStyle(PillStyle())
    }

    private var table: some View {
        Table(tasks, selection: $model.inspected) {
            TableColumn("Título") { (task: TaskItem) in Text(task.title) }
            TableColumn("Projeto") { (task: TaskItem) in Text(model.snapshot.project(task.projectID)?.name ?? "—") }
            TableColumn("Prazo") { (task: TaskItem) in Text(task.dueDate.map { Format.short($0) } ?? "—") }
            TableColumn("Prioridade") { (task: TaskItem) in Text(PriorityName.of(task.priority)) }
        }
    }
}

enum PriorityName {
    static func of(_ priority: Priority) -> String {
        switch priority {
        case .low: return "Baixa"
        case .medium: return "Média"
        case .high: return "Alta"
        }
    }
}

struct ProposalsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if model.snapshot.proposals.isEmpty { EmptyNote(text: "Nenhuma proposta.") }
                ForEach(model.snapshot.proposals) { ProposalRow(proposal: $0) }
            }
            .padding(.trailing, TLLayout.scrollGutter)
        }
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
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(kind + " · " + title).font(.system(size: 14, weight: .bold))
                Text(proposal.reason).font(.system(size: 12))
                Text("Proposta de " + proposal.agent).font(.system(size: 11)).foregroundStyle(TLColor.muted)
            }
            Spacer()
            if proposal.status == .pending {
                Button("Descartar") { decide(false) }.buttonStyle(PillStyle())
                Button("Editar") { editing = true }.buttonStyle(PillStyle())
                    .popover(isPresented: $editing) { editor }
                Button("Aceitar") { decide(true) }.buttonStyle(PillStyle(filled: true))
            } else {
                Text(proposal.status == .discarded ? "Descartada" : "Aceita").foregroundStyle(TLColor.muted)
                Button("Desfazer") { model.perform([.undoProposal(id: proposal.id)]) }.buttonStyle(PillStyle())
            }
        }
        .padding(14)
        .panel(TLLayout.blockRadius)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker(proposal.kind == .deadline ? "Prazo" : "Horário", selection: $date,
                       displayedComponents: proposal.kind == .deadline ? [.date] : [.date, .hourAndMinute])
            Button("Aceitar assim") {
                let edit: JSONObject = proposal.kind == .deadline
                    ? ["due_date": .day(Day(date: date))]
                    : ["scheduled_at": .date(date)]
                decide(true, edit: edit)
                editing = false
            }
        }
        .padding(14)
        .environment(\.timeZone, .app)
    }

    private func decide(_ accept: Bool, edit: JSONObject? = nil) {
        model.perform([.decideProposal(id: proposal.id, accept: accept, edit: edit, localTaskID: UUID())])
    }
}
