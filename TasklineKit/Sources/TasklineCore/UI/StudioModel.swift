#if canImport(SwiftUI)
import SwiftUI

public enum AeliraSection: String, CaseIterable, Identifiable, Sendable {
    case home, agenda, studio, tasks, map, changes
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .home: return "Início"
        case .agenda: return "Agenda"
        case .studio: return "Estúdio"
        case .tasks: return "Tarefas"
        case .map: return "Mapa Geral"
        case .changes: return "Changes"
        }
    }
    public var symbol: String {
        switch self {
        case .home: return "house"
        case .agenda: return "calendar"
        case .studio: return "folder"
        case .tasks: return "checklist"
        case .map: return "point.3.connected.trianglepath.dotted"
        case .changes: return "plus.forwardslash.minus"
        }
    }
}

public enum AgendaTab: String, CaseIterable, Identifiable, Sendable {
    case today = "Hoje", week = "Semana", month = "Mês", habits = "Hábitos"
    public var id: String { rawValue }
}

/// O que cada app (Mac e iPhone) oferece ao Estúdio. Tarefas continuam nos AppModels.
@MainActor
public protocol StudioHost: HabitHost, ObservableObject {
    var isDemo: Bool { get }
    var syncStatus: String { get }
    /// "Sistema", "Claro" ou "Escuro".
    var schemeName: String { get set }
    func toggleDone(_ task: TaskItem)
    func showTask(_ id: UUID)
    func startNewTask()
    /// Claro ↔ Escuro na hora.
    func toggleScheme()
    /// Sai do Demo e passa a usar a sua pasta.
    func useMyFiles()
    func useDemo()
    var github: GitHubSync { get }
}

/// Estado do Estúdio e da navegação, igual no Mac e no iPhone.
@MainActor
public final class StudioModel: ObservableObject {
    @Published public var section: AeliraSection = .home
    @Published public var agendaTab: AgendaTab = .today
    @Published public private(set) var docs: [StudioDoc] = []
    @Published public private(set) var proposals: [Proposal] = []
    /// O que cada arquivo de tarefa cita com `[[…]]`.
    @Published public private(set) var taskRefs: [UUID: [String]] = [:]
    /// Documento aberto no Estúdio.
    @Published public var openDoc: String? {
        didSet { if let openDoc { tabs.open(openDoc, after: oldValue) } }
    }
    /// Notas abertas em abas.
    @Published public private(set) var tabs = NoteTabs()
    /// Pasta ou projeto aberto como coleção, quando não há documento aberto.
    @Published public var openFolder: String?
    @Published public var collectionLens: CollectionLens = .list
    /// Abrir o ⌘K com o painel de temas na tela desfaz a prévia.
    @Published public var paletteOpen = false { didSet { if paletteOpen, themeHudOpen { closeThemeHud(apply: false) } } }
    /// Fechar as Configurações (fora do Esc) guarda o que está na tela.
    @Published public var settingsOpen = false { didSet { if !settingsOpen { applyLook() } } }
    @Published public var themeHudOpen = false
    @Published public var themeQuery = ""
    @Published public var deckFront: String?
    @Published public var lookBefore: ThemeLook?
    @Published public var showProperties = false
    @Published public var graphMode: GraphMode = .xray
    @Published public var graphSelection: String?
    @Published public var pinned: Set<String> = []
    @Published public var expanded: Set<String> = Set(StudioFolder.allCases.map(\.rawValue))
    @Published public var message = ""
    /// Muda quando tema ou vidro mudam; a raiz usa como identidade.
    @Published public private(set) var stamp = Appearance.stamp
    /// Abertas há pouco (para o ⌘K), mais recente primeiro.
    @Published public private(set) var recents: [String] = UserDefaults.standard.stringArray(forKey: "aelira.recents") ?? []
    /// "Fixar no Início".
    @Published public private(set) var favorites: [String] = UserDefaults.standard.stringArray(forKey: "aelira.favorites") ?? []
    /// Subpastas do Estúdio, inclusive as vazias.
    @Published public private(set) var folders: [String] = []
    /// A lista única de projetos: uma por pasta em `projects/`.
    @Published public private(set) var projectFolders: [StudioProject] = []
    /// Projeto pedido ao Mapa Geral por "Ver no Mapa Geral".
    @Published public var mapProject: String?
    /// Aba aberta nas Configurações (`aparencia`, `sync`, `agentes`, `calendarios`, `atalhos`).
    @Published public var settingsTab = "aparencia"
    @Published public var onboardingOpen = false

    public private(set) var vault: Vault
    /// Os arquivos mudaram: quem guarda as tarefas em memória relê.
    public var onFilesChanged: (() -> Void)?

    public static func root(demo: Bool) -> URL {
        #if os(iOS)
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        #else
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("taskline", isDirectory: true)
        #endif
        return base.appendingPathComponent(demo ? "Estudio-demo" : "Estudio", isDirectory: true)
    }

    public init() {
        vault = Vault(root: Self.root(demo: true))
    }

    /// Chamado ao abrir o app e quando entra ou sai do modo Demo.
    public func configure(demo: Bool, today: Day) {
        vault = Vault(root: Self.root(demo: demo))
        do {
            if demo {
                try StudioDemo.seed(vault, today: today)
            } else if vault.docs().isEmpty {
                for (path, text) in StudioDemo.files(today: today) where path.hasPrefix("templates/") {
                    try vault.write(path, text + "\n")
                }
            }
        } catch {
            message = "Não consegui preparar a pasta do Estúdio."
        }
        openDoc = nil
        openFolder = nil
        tabs = NoteTabs()
        reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.smoke() }
    }

    private func smoke() {
        let d = UserDefaults.standard
        if let v = d.string(forKey: "smokeSection").flatMap(AeliraSection.init(rawValue:)) { section = v }
        if let v = d.string(forKey: "smokeAgenda").flatMap(AgendaTab.init(rawValue:)) { section = .agenda; agendaTab = v }
        if d.bool(forKey: "smokeExpand") { expanded.insert("projects"); expanded.insert("projects/kuroe") }
        if let v = d.string(forKey: "smokeFolder") { show(folder: v) }
        if let v = d.string(forKey: "smokeLens").flatMap(CollectionLens.init(rawValue:)) { collectionLens = v }
        if let v = d.string(forKey: "smokeTabs") { v.split(separator: ",").forEach { open(String($0)) } }
        if let v = d.string(forKey: "smokeDoc") { open(v) }
        if d.bool(forKey: "smokeImage"), let id = openDoc, let png = Data(base64Encoded: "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") {
            let note = "projects/kuroe/nota-com-imagem.md"
            if let link = try? vault.addImage(png, ext: "png", for: note) {
                try? vault.write(note, "# Fluxo da entrega\n\nImagem colada direto na nota:\n\n![](\(link))\n\nO texto continua depois dela.\n")
                reload()
                closeTab(id)
                open(note)
            }
        }
        // só nas capturas: várias abas e uma imagem colada de exemplo
        if d.bool(forKey: "smokeTabs") {
            open("projects/kuroe/diagrama-de-release.md")
            open("projects/kuroe/atualizacao-mac-e-iphone.md")
        }
        if d.bool(forKey: "smokeImage"), let data = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAeAAAADICAIAAAC/PqUtAAAElUlEQVR4nO3ay00rQRCG0eGKEBwDpAOREo9jgCDuwpLFwzbGnsdf1eesYaZ686lo5uHp5X0CIM+/rQcA4DSBBggl0AChBBoglEADhBJogFACDRBKoAFCCTRAKIEGCCXQAKEEGiCUQAOEEmiAUAINEEqgAUIJNEAogQYIJdAAoQQaIJRAA4QSaIBQAg0QSqABQgk0QCiBBggl0AChBBoglEADhHpc7tH7t91yDwfI8fz6scRjbdAAoQQaIJRAA4QSaIBQAg0QasGvOH5a6B+dAGta7RM1GzRAKIEGCCXQAKEEGiCUQAOEEmiAUAINEEqgAUIJNEAogQYIJdAAoQQaIJRAA4QSaIBQAg0QSqABQgk0QCiBBggl0AChBBoglEADhBJogFACDRDqcesBcu3fdtf82PPrx9KTAGMS6C+ujPK5XxFrYEYCPU03dfnyc5QauN/QgZ6ryxeerNTAzQYN9HJpPvkimQZuMFygV0vzz5fKNPAnY31mt0mdQ94OlDPKBh0SR6s0cL0hNuiQOh+lzQNk6h/ozBpmTgVE6XzFER5B1x3AZW036PA6H1WZE1hfz0DXql6taYHVNAx0xd5VnBlYWsNAA/TQLdB1V9G6kwMLaRXo6o2rPj8wrz6B7lG3HqcAZtEn0ADNNAl0p8Wz01mAe3QIdL+i9TsRcIMOgQZoqXyguy6bXc8FXK98oAG6qh3o3mtm79MBv6odaIDGBBogVOFAj3ADMMIZgXMKBxqgN4EGCFU10OP87T/OSYFvqgYaoD2BBggl0AChSgZ6tGvZ0c4LHJQMNMAIBBoglEADhBJogFACDRBKoAFCCTRAKIEGCCXQAKEEGiCUQAOEEmiAUCUD/fz6sfUIqxrtvMBByUADjECgAUIJNECoqoEe51p2nJMC31QNNEB7Ag0QqnCgR/jbf4QzAucUDjRAbwINEKp2oHvfAPQ+HfCr2oEGaKx8oLuumV3PBVyvfKABuuoQ6H7LZr8TATfoEOipV9E6nQW4R5NAA/TTJ9A9Fs8epwBm0SfQU/26VZ8fmFerQE+VG1d3cmAh3QIN0EbDQFdcRSvODCytYaCnar2rNS2wmp6BnupUr8qcwPoetx5gQYf27d92Ww9ymjQDl7XdoI8yO5g5FRClf6CnvBqmzQNk6nzF8VnIdYc0A9cbYoM+2raP6gz8ySgb9NEmq7Q0AzcYLtAHq2VamoGbDRrog2M9Zy+1LgP3GzrQR3OVWpeBGQn0F58Le2WsRRlYiECfpbzAtsb6zA6gEIEGCCXQAKEEGiCUQAOEEmiAUAINEEqgAUIJNEAogQYIJdAAoQQaIJRAA4QSaIBQAg0QSqABQgk0QCiBBggl0AChBBoglEADhBJogFACDRDqcc2X7d92a74OoDQbNEAogQYIJdAAoQQaIJRAA4R6eHp533oGAE6wQQOEEmiAUAINEEqgAUIJNEAogQYIJdAAoQQaIJRAA4QSaIBQAg0QSqABQgk0QCiBBggl0AChBBoglEADhBJogFACDRBKoAFCCTRAKIEGCCXQAKEEGiCUQAOEEmiAUAINEEqgAUL9BwKcr3c9DFRRAAAAAElFTkSuQmCC"),
           var note = self.doc("projects/kuroe/diagrama-de-release.md"),
           let link = try? vault.addImage(data, ext: "png", for: note.id) {
            note.body = "![](\(link))\n\n" + note.body
            save(note)
            open(note.id)
        }
        if d.bool(forKey: "smokeProps") { showProperties = true }
        if let v = d.string(forKey: "smokeGraph").flatMap(GraphMode.init(rawValue:)) { graphMode = v }
        if let v = d.string(forKey: "smokeSelect") { graphSelection = v }
        if d.bool(forKey: "smokePalette") { paletteOpen = true }
        if let v = d.string(forKey: "smokeTab") { settingsTab = v; settingsOpen = true }
    }

    public func reload() {
        docs = vault.docs()
        tabs.prune(Set(docs.map(\.id)))
        folders = vault.directories()
        projectFolders = vault.projects()
        proposals = vault.proposals()
        taskRefs = vault.taskReferences()
        onFilesChanged?()
    }

    /// Projetos não arquivados, para Início, Mapa, busca e coleções.
    public var projects: [Project] { projectFolders.map(\.project).filter { $0.archivedAt == nil } }

    public func project(folder path: String) -> StudioProject? { projectFolders.first { $0.folder == path } }

    public func folderTitle(_ path: String) -> String {
        project(folder: path)?.project.name ?? String(path.split(separator: "/").last ?? "")
    }

    /// Tarefas citadas em notas aparecem iguais nas notas.
    public func sync(_ snapshot: Snapshot, demo: Bool) {
        guard vault.root == Self.root(demo: demo) else { return }
        let refs = vault.taskReferences()
        if refs != taskRefs { taskRefs = refs }
        mirror(snapshot.tasks)
    }

    public func doc(_ id: String?) -> StudioDoc? { docs.first { $0.id == id } }

    public func doc(titled title: String) -> StudioDoc? {
        let wanted = StudioDoc.slug(title)
        return docs.first { StudioDoc.slug($0.title) == wanted || StudioDoc.slug($0.stem) == wanted }
    }

    public func open(_ id: String) {
        if let openFolder, !id.hasPrefix(openFolder + "/") { self.openFolder = nil }
        openDoc = id
        section = .studio
        paletteOpen = false
        remember([id] + recents.filter { $0 != id })
    }

    /// Gancho para `kuroe://open?note=…` (atalhos e, no futuro, App Intents).
    public func open(link url: URL) {
        guard let note = DeepLink.note(url), let found = doc(note) ?? doc(titled: note) else { return }
        open(found.id)
    }

    // MARK: abas

    public func closeTab(_ id: String) {
        let next = tabs.close(id)
        if openDoc == id { openDoc = next }
    }

    public func closeOtherTabs() {
        if let openDoc { tabs.keep(only: openDoc) }
    }

    public func stepTab(_ step: Int) {
        if let openDoc, let next = tabs.next(after: openDoc, by: step) { open(next) }
    }

    private func remember(_ list: [String]) {
        recents = Array(list.prefix(8))
        UserDefaults.standard.set(recents, forKey: "aelira.recents")
    }

    private func keepFavorites(_ list: [String]) {
        favorites = list
        UserDefaults.standard.set(list, forKey: "aelira.favorites")
    }

    public func toggleFavorite(_ id: String) {
        keepFavorites(favorites.contains(id) ? favorites.filter { $0 != id } : favorites + [id])
    }

    // MARK: organizar notas e pastas

    /// Leva aberto, recentes e fixados para o caminho novo.
    public func show(folder path: String) {
        openDoc = nil
        openFolder = path
        section = .studio
        expanded.insert(path)
    }

    private func moved(_ old: String, _ new: String) {
        guard old != new else { return }
        tabs.rename(old, new)
        if openDoc == old { openDoc = new }
        if graphSelection == old { graphSelection = new }
        remember(recents.map { $0 == old ? new : $0 })
        keepFavorites(favorites.map { $0 == old ? new : $0 })
    }

    private func attempt(_ failure: String, _ change: () throws -> Void) {
        do { try change() } catch Vault.VaultError.conflict {
            message = "Já existe algo com esse nome."
        } catch {
            message = failure
        }
        reload()
    }

    public func rename(_ id: String, to title: String) {
        attempt("Não consegui renomear.") {
            let new = try vault.rename(id, to: title)
            docs = vault.docs()
            moved(id, new)
        }
    }

    public func duplicate(_ id: String) {
        var copy: String?
        attempt("Não consegui duplicar.") { copy = try vault.duplicate(id) }
        if let copy { open(copy) }
    }

    public func move(_ id: String, to directory: String) {
        attempt("Não consegui mover.") {
            let new = try vault.move(id, to: directory)
            docs = vault.docs()
            moved(id, new)
        }
    }

    public func delete(_ id: String) {
        attempt("Não consegui excluir.") {
            try remove(docs.first { $0.id == id } ?? StudioDoc(id: id))
            remember(recents.filter { $0 != id })
            keepFavorites(favorites.filter { $0 != id })
        }
    }

    public func newFolder(in parent: String, name: String) {
        attempt("Não consegui criar a pasta.") {
            let path = try parent == "projects" ? vault.newProject(name: name) : vault.newFolder(in: parent, name: name)
            expanded.insert(parent)
            expanded.insert(path)
        }
    }

    public func renameFolder(_ path: String, to name: String) {
        if project(folder: path) != nil {
            attempt("Não consegui renomear o projeto.") { try vault.renameProject(path, to: name) }
            return
        }
        attempt("Não consegui renomear a pasta.") {
            let new = try vault.renameFolder(path, to: name)
            for id in docs.map(\.id) where id.hasPrefix(path + "/") { moved(id, new + id.dropFirst(path.count)) }
            expanded.insert(new)
            if let open = openFolder, open == path || open.hasPrefix(path + "/") { openFolder = new + open.dropFirst(path.count) }
        }
    }

    public func removeFolder(_ path: String) {
        attempt("Não consegui excluir a pasta.") {
            if let open = openDoc, open.hasPrefix(path + "/") { openDoc = nil }
            try vault.removeFolder(path)
            if let open = openFolder, open == path || open.hasPrefix(path + "/") { openFolder = nil }
            remember(recents.filter { !$0.hasPrefix(path + "/") })
            keepFavorites(favorites.filter { !$0.hasPrefix(path + "/") })
        }
    }

    public func showOnMap(project: String?) {
        mapProject = project
        graphSelection = project.map { StudioGraph.projectID($0) }
        section = .map
    }

    public func xray(_ id: String) {
        graphMode = .xray
        graphSelection = id
        section = .map
    }

    public func save(_ doc: StudioDoc) {
        do {
            try vault.write(doc)
            if let i = docs.firstIndex(where: { $0.id == doc.id }) { docs[i] = doc } else { reload() }
        } catch {
            message = "Não consegui salvar \(doc.title)."
        }
    }

    public func newNote(in folder: String = "human", title: String = "Nova nota", template: StudioDoc? = nil,
                        today: Day) {
        let path = vault.newPath(in: folder, title: title)
        var meta = template?.meta ?? Frontmatter()
        meta["type"] = meta["type"] ?? .text("note")
        meta["title"] = .text(title)
        meta["created"] = .text(today.value)
        let body = template?.body.replacingOccurrences(of: "{{data}}", with: today.value) ?? "# \(title)\n\n"
        save(StudioDoc(id: path, meta: meta, body: body))
        reload()
        open(path)
    }

    /// Nota do dia, privada, em Minha área. Abre a de hoje ou cria pelo modelo.
    public func openDaily(today: Day, habits: [String], agenda: [String]) {
        let path = "human/diario/\(today.value).md"
        if vault.source(path) == nil {
            var meta = Frontmatter()
            meta["type"] = .text("note")
            meta["title"] = .text("Diário \(today.value)")
            meta["tags"] = .list(["diário"])
            var body = doc("templates/diario.md")?.body.replacingOccurrences(of: "{{data}}", with: today.value)
                ?? "# Diário de \(today.value)\n"
            if !habits.isEmpty { body += "\n## Hábitos de hoje\n\n" + habits.map { "- [ ] \($0)" }.joined(separator: "\n") + "\n" }
            if !agenda.isEmpty { body += "\n## Agenda do dia\n\n" + agenda.map { "- \($0)" }.joined(separator: "\n") + "\n" }
            save(StudioDoc(id: path, meta: meta, body: body))
            reload()
        }
        open(path)
    }

    /// `[[…]]` tocado: abre a nota ou, se não houver, a tarefa com esse título.
    public func follow<H: StudioHost>(_ name: String, host: H) {
        if name.hasPrefix("task:") {
            if let task = task(slug: String(name.dropFirst(5)), host: host) { host.showTask(task.id) }
        } else if let target = Wikilink.resolve(name, in: Wikilink.index(docs)).flatMap(doc) {
            open(target.id)
        } else {
            let key = Wikilink.key(name)
            let found = host.snapshot.tasks.filter { $0.deletedAt == nil && $0.archivedAt == nil && StudioDoc.slug($0.title) == key }
            if let task = found.first(where: \.isOpen) ?? found.first {
                host.showTask(task.id)
            } else if let template = doc(titled: name) {
                open(template.id)
            }
        }
    }

    /// Tarefas ligadas à nota por `[[…]]`, de um lado ou de outro. As promovidas do checklist ficam de fora.
    public func linkedTasks<H: StudioHost>(_ doc: StudioDoc, host: H) -> [TaskItem] {
        let promoted = Set(Markdown.taskLinks(doc.body).map(\.slug))
        // o que a nota cita e não é outra nota
        let index = Wikilink.index(docs)
        let named = Set(Markdown.links(doc.body).filter { Wikilink.resolve($0, in: index) == nil }.compactMap(Wikilink.key))
        return host.snapshot.liveTasks.filter { task in
            guard task.archivedAt == nil, task.externalRef.map(promoted.contains) != true else { return false }
            return named.contains(StudioDoc.slug(task.title))
                || Wikilink.notes(of: task, refs: taskRefs[task.id] ?? [], docs: docs).contains { $0.id == doc.id }
        }
    }

    // MARK: tarefas promovidas

    public func task<H: StudioHost>(slug: String, host: H) -> TaskItem? {
        host.snapshot.tasks.first { $0.externalRef == slug && $0.deletedAt == nil }
    }

    /// Item local da nota vira tarefa de verdade, no projeto da nota.
    public func promote<H: StudioHost>(_ doc: StudioDoc, line: Int, host: H) {
        guard let block = Markdown.blocks(doc.body).first(where: { $0.id == line }), case .check(let done) = block.kind else { return }
        let slug = StudioDoc.slug(block.text) + "-" + String(UUID().uuidString.prefix(4)).lowercased()
        var task = TaskItem(title: block.text, status: done ? .done : .todo)
        task.source = "note"
        task.externalRef = slug
        task.createdAt = host.now
        task.projectID = projects.first { p in doc.project.map(StudioDoc.slug) == StudioDoc.slug(p.name) }?.id
        guard let add = Mutation.add(.tasks, task) else { return }
        host.perform([add])
        var changed = doc
        changed.body = Markdown.promote(doc.body, line: line, slug: slug)
        save(changed)
    }

    public func toggle<H: StudioHost>(_ doc: StudioDoc, block: Markdown.Block, host: H) {
        if case .task(let slug, _) = block.kind, let task = task(slug: slug, host: host) {
            host.toggleDone(task)
            mirror(host.snapshot.tasks)
        } else {
            var changed = doc
            changed.body = Markdown.toggle(doc.body, line: block.id)
            save(changed)
        }
    }

    /// O estado da tarefa aparece igual em toda nota que a cita.
    public func mirror(_ tasks: [TaskItem]) {
        var done: [String: Bool] = [:]
        for task in tasks where task.source == "note" {
            if let ref = task.externalRef { done[ref] = task.status == .done }
        }
        guard !done.isEmpty else { return }
        for doc in docs {
            let body = Markdown.mirror(doc.body, done: done)
            if body != doc.body {
                var changed = doc
                changed.body = body
                save(changed)
            }
        }
    }

    // MARK: propostas e outputs

    public func accept(_ proposal: Proposal, edited: String? = nil, force: Bool = false) {
        do {
            try vault.accept(proposal, edited: edited, force: force)
            message = "Mudança aceita. A versão anterior está no histórico."
        } catch Vault.VaultError.conflict {
            message = "Você mexeu neste texto depois da IA. Revise antes de aceitar."
        } catch {
            message = "Não consegui aplicar a mudança."
        }
        reload()
    }

    public func discard(_ proposal: Proposal) {
        vault.discard(proposal)
        reload()
    }

    /// Rascunho de IA sugerido para dentro de um documento: vira proposta, nada muda sem OK.
    public func suggest(_ output: StudioDoc, into target: StudioDoc) {
        guard let base = vault.source(target.id) else { return }
        var changed = target
        changed.body = target.body.trimmingCharacters(in: .newlines) + "\n\n" + output.body
        do {
            try vault.save(Proposal(target: target.id, author: output.author, reason: "Incluir \(output.title)",
                                    base: base, proposed: changed.source))
            reload()
            open(target.id)
        } catch {
            message = "Não consegui criar a sugestão."
        }
    }

    /// Rascunho aceito vai para o projeto dele.
    public func keep(_ output: StudioDoc) {
        let folder = output.project.map { "projects/" + StudioDoc.slug($0) } ?? "human"
        let path = vault.newPath(in: folder, title: output.title)
        do {
            try vault.write(path, output.source)
            try remove(output)
            reload()
            open(path)
        } catch {
            message = "Não consegui mover o rascunho."
        }
    }

    /// Descartar não apaga: vai para `.aelira/history`.
    public func remove(_ doc: StudioDoc) throws {
        try vault.remove(doc.id)
        if openDoc == doc.id { openDoc = nil }
        reload()
    }

    public func send(subject: String, request: String, pack: ContextPack) {
        do {
            _ = try vault.send(subject: subject, request: request, pack: pack)
            message = "Guardado na caixa de saída (simulado: nenhum agente foi chamado)."
        } catch Vault.VaultError.privateNote {
            message = "Nota privada não vai para agentes."
        } catch {
            message = "Não consegui montar o pedido."
        }
    }

    // MARK: aparência

    /// Tema que valia antes da prévia; nil quando não há prévia aberta.
    @Published public private(set) var themeBeforePreview: String?

    public func setTheme(_ id: String) {
        themeBeforePreview = nil
        Appearance.themeID = id
        stamp = Appearance.stamp
    }

    /// Mostra o tema no app inteiro sem gravar a escolha como definitiva.
    public func previewTheme(_ id: String) {
        let original = themeBeforePreview ?? Appearance.themeID
        Appearance.themeID = id
        themeBeforePreview = id == original ? nil : original
        stamp = Appearance.stamp
    }

    public func applyTheme() { themeBeforePreview = nil }

    public func setSurface(_ surface: SurfaceStyle) {
        Appearance.surface = surface
        stamp = Appearance.stamp
    }

    // MARK: ⌘K

    public func run<H: StudioHost>(_ action: PaletteItem.Action, host: H) {
        paletteOpen = false
        switch action {
        case .open(let doc): open(doc)
        case .task(let id): host.showTask(id)
        case .project(let name):
            graphSelection = StudioGraph.projectID(name)
            graphMode = .pulse
            section = .map
        case .tag: break
        case .theme(let id): setTheme(id)
        case .command(let id):
            switch id {
            case "newNote": newNote(today: host.today)
            case "newTask": host.startNewTask()
            case "daily": daily(host: host)
            case "map": section = .map
            case "theme": host.toggleScheme()
            case "home": section = .home
            case "agenda": section = .agenda
            case "tasks": section = .tasks
            case "habits": section = .agenda; agendaTab = .habits
            case "settings": settingsTab = "aparencia"; settingsOpen = true
            default: break
            }
        }
    }

    public func daily<H: StudioHost>(host: H) {
        let habits = host.habitData?.active.filter { host.habitData?.isDue($0, host.today) == true }.map(\.name) ?? []
        let agenda = host.display.agenda(on: host.today).map { host.habitTime($0.start) + " " + $0.title }
        openDaily(today: host.today, habits: habits, agenda: agenda)
    }
}
#endif
