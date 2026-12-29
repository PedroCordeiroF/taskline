import Foundation

/// O que a busca ⌘K mostra. Uma coluna, com prefixos.
public struct PaletteItem: Identifiable, Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case command(String)
        case open(doc: String)
        case task(UUID)
        case project(String)
        case tag(String)
        case theme(String)
    }
    public var id: String
    public var title: String
    public var detail: String
    public var symbol: String
    public var action: Action
    /// Só notas e rascunhos têm espiada (Tab ou →).
    public var canPeek: Bool {
        if case .open = action { return true }
        return false
    }
}

public enum Palette {
    public static let prefixes: [(Character, String)] = [(">", "ações"), ("@", "projetos e agentes"), ("#", "tags"), ("/", "aparência")]

    public static let commands: [(id: String, title: String, symbol: String, shortcut: String)] = [
        ("newNote", "Nova nota", "doc.badge.plus", ""),
        ("newTask", "Nova tarefa", "plus.circle", "⌘N"),
        ("daily", "Diário de hoje", "calendar.badge.clock", "⌘⇧D"),
        ("map", "Mapa Geral", "point.3.connected.trianglepath.dotted", "⌘4"),
        ("theme", "Trocar claro e escuro", "circle.lefthalf.filled", "⌘⇧L"),
        ("home", "Ir para Início", "house", "⌘1"),
        ("agenda", "Ir para Agenda", "calendar", "⌘2"),
        ("tasks", "Ir para Tarefas", "checklist", "⌘3"),
        ("habits", "Ir para Hábitos", "flame", ""),
        ("settings", "Configurações", "gearshape", "⌘,"),
    ]

    private static func norm(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
    }

    public static func results(_ query: String, docs: [StudioDoc], tasks: [TaskItem], projects: [Project], limit: Int = 30) -> [PaletteItem] {
        var text = query.trimmingCharacters(in: .whitespaces)
        var prefix: Character?
        if let first = text.first, prefixes.contains(where: { $0.0 == first }) {
            prefix = first
            text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        let words = norm(text).split(separator: " ")
        func match(_ value: String) -> Bool {
            let v = norm(value)
            return words.allSatisfy { v.contains($0) }
        }
        let cmds = commands.filter { match($0.title) }.map {
            PaletteItem(id: "cmd:" + $0.id, title: $0.title, detail: $0.shortcut, symbol: $0.symbol, action: .command($0.id))
        }
        let projectItems = projects.filter { $0.archivedAt == nil && match($0.name) }.map {
            PaletteItem(id: "project:" + $0.name, title: $0.name, detail: "Projeto", symbol: "folder", action: .project($0.name))
        }
        func docItem(_ doc: StudioDoc) -> PaletteItem {
            PaletteItem(id: "doc:" + doc.id, title: doc.title, detail: doc.folder.title, symbol: doc.kind.symbol, action: .open(doc: doc.id))
        }
        var out: [PaletteItem] = []
        switch prefix {
        case ">": out = cmds
        case "@":
            let agents = Set(tasks.compactMap(\.agentName)).union(docs.filter { $0.folder == .outputs }.map(\.author))
            out = projectItems + agents.sorted().filter(match).map {
                PaletteItem(id: "agent:" + $0, title: $0, detail: "Agente", symbol: "sparkles", action: .tag($0))
            }
        case "#":
            let tags = Set(docs.flatMap(\.tags))
            out = tags.sorted().filter(match).map { tag in
                PaletteItem(id: "tag:" + tag, title: "#" + tag, detail: "\(docs.filter { $0.tags.contains(tag) }.count) itens",
                            symbol: "number", action: .tag(tag))
            }
        case "/":
            out = ThemeCatalog.all.filter { match($0.name) }.map {
                PaletteItem(id: "theme:" + $0.id, title: $0.name, detail: $0.subtitle, symbol: "paintpalette", action: .theme($0.id))
            }
        default:
            if words.isEmpty { return docs.filter { $0.folder != .templates }.prefix(6).map(docItem) }
            if text.hasPrefix("#") { return [] }
            out = docs.filter { match($0.title + " " + $0.tags.joined(separator: " ") + " " + $0.body) }.map(docItem)
            out += tasks.filter { $0.deletedAt == nil && $0.archivedAt == nil && match($0.title) }.map {
                PaletteItem(id: "task:" + $0.id.uuidString, title: $0.title, detail: "Tarefa", symbol: "checkmark.circle", action: .task($0.id))
            }
            out += projectItems + cmds
            // quem bate no título vem primeiro
            out = out.enumerated().sorted { a, b in
                let x = match(a.element.title), y = match(b.element.title)
                return x == y ? a.offset < b.offset : x
            }.map(\.element)
        }
        return Array(out.prefix(limit))
    }

    /// Depois de filtrar por tag, o que tem a tag.
    public static func tagged(_ tag: String, docs: [StudioDoc], tasks: [TaskItem] = [], matching query: String = "") -> [PaletteItem] {
        let words = norm(query).split(separator: " ")
        func match(_ title: String) -> Bool { words.allSatisfy { norm(title).contains($0) } }
        let notes = docs.filter { ($0.tags.contains(tag) || $0.author == tag) && match($0.title) }.map {
            PaletteItem(id: "doc:" + $0.id, title: $0.title, detail: $0.folder.title, symbol: $0.kind.symbol, action: .open(doc: $0.id))
        }
        let own = tasks.filter { $0.agentName == tag && $0.deletedAt == nil && $0.archivedAt == nil && match($0.title) }.map {
            PaletteItem(id: "task:" + $0.id.uuidString, title: $0.title, detail: "Tarefa", symbol: "checkmark.circle", action: .task($0.id))
        }
        return notes + own
    }
}
