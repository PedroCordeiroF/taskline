import Foundation

/// Dados inventados para usar e testar as telas sem servidor.
public enum Demo {
    public static func snapshot(today: Day = Day(date: Date())) -> Snapshot {
        var s = Snapshot()
        let site = Project(name: "Site novo", color: "blue")
        let product = Project(name: "Produto Aurora", color: "lilac")
        let home = Project(name: "Casa", color: "mint")
        let sales = Project(name: "Vendas", color: "peach")
        let support = Project(name: "Atendimento", color: "coral")
        let study = Project(name: "Estudos", color: "slate")
        s.projects = [site, product, home, sales, support, study]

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
        s.tasks = [backlog, terms, tickets, supplier, certificate, send, finished,
                   task("Retornar contato", sales, minutes: 15),
                   task("Ler um capítulo", study, due: 2)]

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
        return s
    }
}
