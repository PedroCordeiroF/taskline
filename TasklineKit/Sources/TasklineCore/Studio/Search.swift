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
    /// Título do grupo na lista.
    public var section: String = ""
    /// Só notas e rascunhos têm espiada (Tab ou →).
    public var canPeek: Bool {
        if case .open = action { return true }
        return false
    }
}

public enum Palette {
    public static let prefixes: [(Character, String)] = [(">", "ações"), ("@", "projetos e agentes"), ("#", "tags"), ("/", "aparência")]

    /// O mapa não existe no iPhone: nem no ⌘K.
    public static var commands: [(id: String, title: String, symbol: String)] { commands(on: .current) }

    public static func commands(on device: DeviceKind) -> [(id: String, title: String, symbol: String)] {
        allCommands.filter { device.hasMap || $0.id != "map" }
    }

    private static let allCommands: [(id: String, title: String, symbol: String)] = [
        ("newNote", "Nova nota", "doc.badge.plus"),
        ("newTask", "Nova tarefa", "plus.circle"),
        ("daily", "Diário de hoje", "calendar.badge.clock"),
        ("map", "Mapa Geral", "point.3.connected.trianglepath.dotted"),
        ("theme", "Trocar claro e escuro", "circle.lefthalf.filled"),
        ("surface", "Alternar Vidro e Sólido", "square.on.square"),
        ("themes", "Tema do Kuroe", "paintpalette"),
        ("home", "Ir para Início", "house"),
        ("agenda", "Ir para Agenda", "calendar"),
        ("tasks", "Ir para Tarefas", "checklist"),
        ("habits", "Ir para Hábitos", "flame"),
        ("settings", "Configurações", "gearshape"),
    ]

    private static let titleMemo = KeyedMemo<String>(limit: 2_000_000)
    private static let bodyMemo = KeyedMemo<String>(limit: 24_000_000)

    /// O corpo pronto para buscar: limpo uma vez, não a cada letra digitada.
    static func searchable(_ body: String) -> String { bodyMemo.value(body) { fold(Markdown.plain($0)) } }

    private static func norm(_ text: String) -> String {
        text.utf8.count <= 200 ? titleMemo.value(text, fold) : fold(text)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
    }

    public static func results(_ query: String, docs: [StudioDoc], tasks: [TaskItem], projects: [Project],
                               recents: [String] = [], limit: Int = 30, shortcuts: ShortcutMap = ShortcutMap()) -> [PaletteItem] {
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
            PaletteItem(id: "cmd:" + $0.id, title: $0.title, detail: detail($0.id, shortcuts),
                               symbol: $0.symbol, action: .command($0.id))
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
            out = ThemeCatalog.all.filter { match($0.name) }.map(themeItem)
        default:
            if words.isEmpty { return start(docs: docs, tasks: tasks, recents: recents, shortcuts: shortcuts) }
            if text.hasPrefix("#") { return [] }
            let notes = docs.filter { doc in
                let head = norm(doc.title + " " + doc.tags.joined(separator: " ")), body = searchable(doc.body)
                // `literal`: os dois lados já estão sem acento e em minúsculas
                return words.allSatisfy { word in
                    head.range(of: word, options: .literal) != nil || body.range(of: word, options: .literal) != nil
                }
            }
                .map(docItem)
            let found = tasks.filter { $0.deletedAt == nil && $0.archivedAt == nil && match($0.title) }.map {
                PaletteItem(id: "task:" + $0.id.uuidString, title: $0.title, detail: "Tarefa", symbol: "checkmark.circle", action: .task($0.id))
            }
            // tema pelo nome, sem precisar da "/" (uma letra só traria quase todos)
            let looks = text.count < 2 ? [] : ThemeCatalog.all.filter { match($0.name) }.map(themeItem)
            // quem bate no título vem primeiro: dentro do grupo e entre os grupos
            let groups = [("Notas", notes), ("Tarefas", found), ("Projetos", projectItems), ("Ações", cmds), ("Temas", looks)].map { name, items in
                items.enumerated().sorted { a, b in
                    let x = match(a.element.title), y = match(b.element.title)
                    return x == y ? a.offset < b.offset : x
                }.map { section(name, $0.element) }
            }.filter { !$0.isEmpty }
            out = groups.enumerated().sorted { a, b in
                let x = a.element.contains { match($0.title) }, y = b.element.contains { match($0.title) }
                return x == y ? a.offset < b.offset : x
            }.flatMap(\.element)
        }
        return Array(out.prefix(limit))
    }

    private static func themeItem(_ theme: AeliraTheme) -> PaletteItem {
        PaletteItem(id: "theme:" + theme.id, title: theme.name, detail: theme.subtitle, symbol: "paintpalette", action: .theme(theme.id))
    }

    private static func section(_ name: String, _ item: PaletteItem) -> PaletteItem {
        var item = item
        item.section = name
        return item
    }

    private static func detail(_ id: String, _ shortcuts: ShortcutMap) -> String {
        ShortcutAction(rawValue: id == "theme" ? "toggleScheme" : id).map { shortcuts.combo($0).display } ?? ""
    }

    private static func command(_ id: String, _ group: String, _ shortcuts: ShortcutMap) -> PaletteItem? {
        commands.first { $0.id == id }.map {
            PaletteItem(id: "cmd:" + $0.id, title: $0.title, detail: detail($0.id, shortcuts), symbol: $0.symbol,
                        action: .command($0.id), section: group)
        }
    }

    /// Campo vazio: nunca fica sem nada, mesmo com o Estúdio vazio.
    private static func start(docs: [StudioDoc], tasks: [TaskItem], recents: [String], shortcuts: ShortcutMap) -> [PaletteItem] {
        func item(_ doc: StudioDoc, _ group: String) -> PaletteItem {
            PaletteItem(id: "doc:" + doc.id, title: doc.title, detail: doc.folder.title, symbol: doc.kind.symbol,
                        action: .open(doc: doc.id), section: group)
        }
        var out = ["newNote", "newTask", "daily", "themes", "theme", "surface"].compactMap { command($0, "Ações", shortcuts) }
        let recent = recents.compactMap { id in docs.first { $0.id == id } }.prefix(4)
        out += recent.map { item($0, "Recentes") }
        out += ["home", "agenda", "tasks", "map", "habits", "settings"].compactMap { command($0, "Ir para", shortcuts) }
        let shown = Set(recent.map(\.id))
        let rest = docs.filter { !shown.contains($0.id) }
        let notes = rest.filter { $0.folder != .templates }
        out += (notes.isEmpty ? rest : notes).prefix(8).map { item($0, "Notas e Skills") }
        return out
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
