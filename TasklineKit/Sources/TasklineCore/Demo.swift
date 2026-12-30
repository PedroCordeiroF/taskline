import Foundation

/// Dados inventados para usar e testar as telas sem servidor.
public enum Demo {
    static func demoID(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))! }

    public static func snapshot(today: Day = Day(date: Date())) -> Snapshot {
        var s = Snapshot()
        let site = Project(id: demoID(1), name: "Site novo", color: "blue")
        let product = Project(id: demoID(2), name: "Produto Aurora", color: "lilac")
        let home = Project(id: demoID(3), name: "Casa", color: "mint")
        let sales = Project(id: demoID(4), name: "Vendas", color: "peach")
        let support = Project(id: demoID(5), name: "Atendimento", color: "coral")
        let study = Project(id: demoID(6), name: "Estudos", color: "slate")
        let app = Project(id: demoID(7), name: "Kuroe", color: "aqua")
        s.projects = [app, site, product, home, sales, support, study]

        func task(_ title: String, _ project: Project?, priority: Priority = .medium, due: Int? = nil,
                  at: Int? = nil, minutes: Int? = nil, pinned: Bool = false) -> TaskItem {
            var t = TaskItem(title: title, priority: priority, pinned: pinned,
                             dueDate: due.map { today.adding(days: $0) }, projectID: project?.id)
            t.scheduledAt = at.map { today.date(minute: $0) }
            t.durationMin = minutes
            t.createdAt = today.date(minute: 420)
            return t
        }

        var backlog = task("Priorizar pendências da semana", product, at: 615, minutes: 45)
        backlog.status = .doing
        let terms = task("Revisar proposta de exemplo", site, due: 0, minutes: 60)
        let tickets = task("Responder chamados abertos", support, minutes: 30, pinned: true)
        var supplier = task("Responder fornecedor fictício", sales, priority: .high, minutes: 20)
        supplier.agentName = "assistente"
        supplier.agentState = .awaitingOK
        var certificate = task("Renovar documento", home, minutes: 20)
        certificate.location = "Praça Central"
        let send = task("Enviar orçamento de exemplo", sales, due: 0, at: 780, minutes: 60)
        var finished = task("Organizar a mesa", home, minutes: 15)
        finished.status = .done
        finished.completedAt = today.date(minute: 480)
        // as duas tarefas citadas na nota "Atualização de versão" do Estúdio
        var account = task("Confirmar conta Apple Developer", app, priority: .high, due: 3)
        account.source = "note"
        account.externalRef = "apple-developer"
        account.description = "Bloqueio: decisão sobre a assinatura anual de exemplo"
        var build = task("Script de build assinado para o Mac", app, due: 5)
        build.source = "note"
        build.externalRef = "build-mac"
        var onboarding = task("Revisar textos de boas-vindas", app)
        onboarding.agentName = "assistente"
        onboarding.agentState = .awaitingOK
        // uma tarefa com cor própria, para mostrar o destaque no cartão
        backlog.color = "lilac"
        account.assignee = Assignee.me
        onboarding.assignee = Assignee.me
        build.assignee = "assistente"
        s.tasks = [backlog, terms, tickets, supplier, certificate, send, finished,
                   task("Retornar contato", sales, minutes: 15),
                   task("Ler um capítulo", study, due: 2),
                   account, build, onboarding]
        for i in s.tasks.indices { s.tasks[i].position = Double(i + 1) }

        s.checklist = [
            ChecklistItem(taskID: backlog.id, title: "Juntar pedidos", done: true, position: 1),
            ChecklistItem(taskID: backlog.id, title: "Estimar esforço", position: 2),
            ChecklistItem(taskID: backlog.id, title: "Fechar com o time", position: 3),
        ]
        s.attachments = [TaskAttachment(taskID: terms.id, name: "Documento", url: "https://example.com/documento")]

        func meeting(_ key: String, _ title: String, _ from: Int, _ to: Int) -> CalendarEvent {
            CalendarEvent(eventKey: key, title: title, startsAt: today.date(minute: from), endsAt: today.date(minute: to))
        }
        s.events = [
            meeting("demo-1", "Reunião diária", 570, 600),
            meeting("demo-2", "Alinhamento do site", 660, 720),
            meeting("demo-3", "Marcos do produto", 660, 720),
            meeting("demo-4", "Almoço", 720, 780),
            meeting("demo-5", "Ocupado", 900, 960),
        ]
        s.proposals = [
            AgentProposal(agent: "assistente", kind: .schedule,
                          payload: ["scheduled_at": .date(today.date(minute: 840)), "duration_min": .number(30)],
                          reason: "Há um buraco livre às 14:00.", taskID: tickets.id),
            AgentProposal(agent: "assistente", kind: .create, payload: ["title": .string("Preparar pauta")],
                          reason: "Pedido numa conversa de exemplo."),
        ]
        s.briefings = [DailyBriefing(date: today, payload: .init(
            summary: "2 pendências de agentes · 3 notícias · 2 vencem hoje",
            agentPending: [
                .init(agent: "assistente", ref: "demo-a", title: "Confirmar data da entrega", status: "Aguardando você",
                      nextStep: "Responder com a data"),
                .init(agent: "pesquisa", ref: "demo-b", title: "Aprovar resumo", status: "Rascunho pronto", nextStep: "Ler e aprovar"),
            ],
            news: [
                .init(category: "IA", title: "Notícia de exemplo sobre modelos", summary: "Texto fictício.",
                      source: "Exemplo", url: "https://example.com/1"),
                .init(category: "Apple", title: "Notícia de exemplo sobre SwiftUI", summary: "Texto fictício.",
                      source: "Exemplo", url: "https://example.com/2"),
                .init(category: "Web", title: "Notícia de exemplo sobre bancos de dados", summary: "Texto fictício.",
                      source: "Exemplo", url: "https://example.com/3"),
            ]))]
        // hábitos inventados, com um mês de registros
        var water = Habit(name: "Beber água", color: "aqua", createdAt: today.adding(days: -40).date(minute: 420))
        water.kind = .count
        water.target = 8
        water.unit = "copos"
        water.position = 1
        var reading = Habit(name: "Ler 20 minutos", color: "lilac", createdAt: water.createdAt)
        reading.position = 2
        var training = Habit(name: "Treino", color: "peach", createdAt: water.createdAt)
        training.frequency = .weekly
        training.timesPerWeek = 3
        training.suggestedMin = 45
        training.position = 3
        var stretch = Habit(name: "Alongar", color: "mint", createdAt: water.createdAt)
        stretch.frequency = .days
        stretch.weekdays = [1, 3, 5]
        stretch.suggestedMin = 15
        stretch.position = 4
        var logs: [HabitLog] = []
        for back in 1...35 {
            let day = today.adding(days: -back)
            logs.append(HabitLog(habitID: water.id, date: day, value: back % 5 == 0 ? 5 : 8, target: 8))
            if back % 4 != 0 { logs.append(HabitLog(habitID: reading.id, date: day, value: 1)) }
            if back % 2 == 0 { logs.append(HabitLog(habitID: training.id, date: day, value: 1)) }
            if back % 3 != 0 { logs.append(HabitLog(habitID: stretch.id, date: day, value: 1)) }
        }
        logs.append(HabitLog(habitID: water.id, date: today, value: 3, target: 8))
        s.habitData = HabitData(habits: [water, reading, training, stretch], logs: logs)
        return s
    }
}
