#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#endif

public enum AeliraSection: String, CaseIterable, Identifiable, Sendable {
    case home, agenda, habits, studio, tasks, map, changes
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .home: return "Início"
        case .agenda: return "Agenda"
        case .habits: return "Hábitos"
        case .studio: return "Estúdio"
        case .tasks: return "Tarefas"
        case .map: return "Mapa Geral"
        case .changes: return "Alterações"
        }
    }
    public var symbol: String {
        switch self {
        case .home: return "house"
        case .agenda: return "calendar"
        case .habits: return "checkmark.circle"
        case .studio: return "folder"
        case .tasks: return "checklist"
        case .map: return "point.3.connected.trianglepath.dotted"
        case .changes: return "plus.forwardslash.minus"
        }
    }
}

/// As mesmas visões no Mac e no iPhone (TL-80). Hábitos são um destino próprio.
public enum AgendaTab: String, CaseIterable, Identifiable, Sendable {
    case today, week, month, list
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .today: return "Dia"
        case .week: return "Semana"
        case .month: return "Mês"
        case .list: return "Tarefas"
        }
    }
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
    /// Mac e iPad têm o mapa; no iPhone as ligações aparecem em lista, dentro da nota e da tarefa.
    public nonisolated static var hasMap: Bool { DeviceKind.current.hasMap }
    @Published public var section: AeliraSection = .home {
        didSet {
            // "Tarefas" é um destino (atalho, busca, link), não uma tela: abre a lista da Agenda (TL-43)
            if section == .tasks {
                section = .agenda
                agendaTab = .list
                return
            }
            // trocar de tela com o leque aberto desfaz a prévia, como clicar fora
            if themeHudOpen, section != oldValue { closeThemeHud(apply: false) }
            guard section == .map, oldValue != .map else { return }
            if !Self.hasMap {
                section = .studio
            } else if mapProject == nil, oldValue == .studio {
                // abrindo de dentro de um projeto, o mapa já começa nele
                mapProject = contextProject
            }
        }
    }
    @Published public var agendaTab: AgendaTab = .today

    /// Hábitos têm destino próprio, fora da Agenda (TL-80).
    public func showHabits() { section = .habits }
    @Published public private(set) var docs: [StudioDoc] = [] {
        didSet {
            guard docs != oldValue else { return }
            linkCache = nil
            graphCache = nil
            graphScenes = [:]
            staleCache = nil
            linkedCache = [:]
            treeCache = nil
            warm()
            indexForSearch()
        }
    }
    private var linkedCache: [String: [StudioDoc]] = [:]
    private var treeCache: FolderIndex?
    private var warming: Task<Void, Never>?
    private func warm() {
        warming?.cancel()
        let docs = docs
        warming = Task.detached(priority: .utility) { StudioCollection.prewarm(docs) }
    }
    /// Pastas e notas por pasta, para a árvore da lateral.
    var tree: FolderIndex {
        if let treeCache { return treeCache }
        let made = FolderIndex(docs: docs, folders: folders)
        treeCache = made
        return made
    }
    /// "Notas linkadas" do projeto: só é refeito quando alguma nota muda.
    func linked(to folder: String, project: String) -> [StudioDoc] {
        let key = folder + "\n" + project
        if let found = linkedCache[key] { return found }
        let made = StudioCollection.linked(to: folder, project: project, docs)
        linkedCache[key] = made
        return made
    }
    private var searchTasks: [TaskItem] = []
    private var searchPass: Task<Void, Never>?
    private var linkCache: LinkIndex?
    private var taskLinkCache: TaskLinkTable?
    private var refFiles: [String: Vault.TaskRefEntry] = [:]
    private var graphCache: (projects: [Project], tasks: [TaskItem], refs: [UUID: [String]], graph: StudioGraph)?

    var links: LinkIndex {
        if let linkCache { return linkCache }
        let made = LinkIndex(docs)
        linkCache = made
        return made
    }

    /// O mapa das ligações. Só é refeito quando nota, tarefa ou projeto muda: a tela o pede a cada tecla.
    func graph(tasks: [TaskItem]) -> StudioGraph {
        let projects = projects
        if let graphCache, graphCache.tasks == tasks, graphCache.projects == projects, graphCache.refs == taskRefs {
            return graphCache.graph
        }
        let graph = StudioGraph(docs: docs, projects: projects, tasks: tasks, refs: taskRefs)
        graphCache = (projects, tasks, taskRefs, graph)
        graphVersion += 1
        graphScenes = [:]
        return graph
    }
    private var staleCache: [(doc: StudioDoc, source: StudioDoc, used: Int)]?
    /// Notas que declararam usar uma versão antiga.
    var stale: [(doc: StudioDoc, source: StudioDoc, used: Int)] {
        if let staleCache { return staleCache }
        let made = StudioGraph.stale(docs)
        staleCache = made
        return made
    }
    /// Muda a cada vez que o mapa é refeito (nota, tarefa ou projeto alterado).
    private(set) var graphVersion = 0
    /// Desenhos prontos desta versão: reabrir o mapa não recalcula posições.
    private(set) var graphScenes: [String: GraphScene] = [:]
    func keepScene(_ scene: GraphScene, for key: String) {
        guard graphScenes[key] == nil else { return }
        if graphScenes.count >= 8 { graphScenes = [:] }
        graphScenes[key] = scene
    }
    /// Item pedido de fora do mapa (Raio-X, Impacto): não pode ficar dentro de um "+N".
    @Published var graphPinned: String?
    /// Itens arrastados à mão, por recorte do mapa.
    @Published var graphMoved: [String: [String: GraphLayout.Point]] = [:]
    /// Projeto em que se está no Estúdio (pasta aberta ou documento aberto).
    var contextProject: String? {
        guard let path = openDoc ?? openFolder, path.hasPrefix("projects/") else { return nil }
        let slug = path.split(separator: "/").dropFirst().first.map(String.init) ?? ""
        return projects.first { StudioDoc.slug($0.name) == StudioDoc.slug(slug) }?.name
    }
    /// Notas que citam a tarefa, para a lista de ligações dos Detalhes.
    public func notes(citing task: UUID, tasks: [TaskItem]) -> [StudioDoc] {
        graph(tasks: tasks).connections(of: StudioGraph.taskID(task)).citedBy.compactMap { doc($0.id) }
    }
    private var promoted: [(task: UUID, doc: String, slug: String)] = []
    /// ⌘Z ainda desfaz a promoção (ninguém escreveu depois).
    private var undoArmed = false
    @Published public private(set) var proposals: [Proposal] = []
    /// O que cada arquivo de tarefa cita com `[[…]]`.
    @Published public private(set) var taskRefs: [UUID: [String]] = [:]
    /// Documento aberto no Estúdio.
    @Published public var openDoc: String? {
        didSet {
            guard let openDoc else { return }
            openPage = nil
            arrive(openDoc)
        }
    }
    /// Tarefa aberta como página inteira na aba (TL-50). O pop-up não passa por aqui.
    @Published public private(set) var openPage: UUID?
    /// De onde a página foi aberta, para o "‹ voltar".
    public private(set) var pageOrigin: AeliraSection = .agenda
    /// A última aba que esteve na frente: é nela que o clique simples navega.
    private var front: String? {
        didSet { UserDefaults.standard.set(front, forKey: Self.tabsKey(demo: vault.root == Self.root(demo: true)) + ".front") }
    }
    /// "+" e "Abrir em nova aba": o próximo destino ganha uma aba só dele.
    private var wantsNewTab = false
    /// Notas, tarefas e projetos abertos em abas; ficam guardadas só neste aparelho.
    @Published public private(set) var tabs = NoteTabs() {
        didSet { if tabs != oldValue { keepTabs() } }
    }
    /// Pasta ou projeto aberto como coleção, quando não há documento aberto.
    @Published public var openFolder: String? {
        didSet {
            guard let openFolder else { return }
            openPage = nil
            guard project(folder: openFolder) != nil else { return }
            arrive(TabTarget.folder(openFolder).id)
        }
    }
    @Published public var collectionLens: CollectionLens = .list
    @Published public private(set) var colors = PropertyColors()
    @Published public private(set) var propertyRules = PropertyRules()
    /// Abrir o ⌘K com o painel de temas na tela desfaz a prévia.
    @Published public var paletteOpen = false {
        didSet {
            if paletteOpen, themeHudOpen { closeThemeHud(apply: false) }
            // fechar a busca sem escolher desfaz a prévia de tema
            if !paletteOpen, !themeHudOpen { cancelLook() }
            // fechou sem escolher: o "+" não vale para o clique seguinte
            if !paletteOpen { DispatchQueue.main.async { [weak self] in self?.wantsNewTab = false } }
        }
    }
    /// Fechar as Configurações (fora do Esc) guarda o que está na tela.
    @Published public var settingsOpen = false { didSet { if !settingsOpen { applyLook() } } }
    @Published public var themeHudOpen = false
    @Published public var themeQuery = ""
    @Published public var deckFront: String?
    @Published public var lookBefore: ThemeLook?
    @Published public var showProperties = false
    @Published public var graphMode: GraphMode = .xray
    @Published public var graphSelection: String?
    @Published public var expanded: Set<String> = Set(StudioFolder.allCases.map(\.rawValue))
    @Published public var message = ""
    /// Ligação esperando a pessoa decidir se os agentes podem ver o nome.
    struct PendingLink: Identifiable {
        let id = UUID()
        /// A nota onde se escreve: só a tela dela pergunta.
        let note: String
        let title: String
        let insert: () -> Void
    }
    @Published var linkWarning: PendingLink?

    /// Ligar `title` a partir de `note` mostra aos agentes o nome de uma nota privada.
    func exposesName(_ title: String, from note: String) -> Bool {
        var areas = AreaMap(vault: vault)
        func secret(_ path: String) -> Bool {
            guard let data = vault.data(path) else { return Area.of(path: path) == .humana }
            areas.claim(from: path, data: data, vault: vault)
            return areas.of(path, data: data) == .humana
        }
        return !secret(note) && docs.first { $0.title == title }.map { secret($0.id) } == true
    }
    /// Muda quando tema ou vidro mudam; a raiz usa como identidade.
    @Published public private(set) var stamp = Appearance.stamp
    /// Abertas há pouco (para o ⌘K), mais recente primeiro.
    @Published public private(set) var recents: [String] = UserDefaults.standard.stringArray(forKey: "aelira.recents") ?? []
    /// "Fixar no Início".
    @Published public private(set) var favorites: [String] = UserDefaults.standard.stringArray(forKey: "aelira.favorites") ?? []
    /// Subpastas do Estúdio, inclusive as vazias.
    @Published public private(set) var folders: [String] = [] {
        didSet { if folders != oldValue { treeCache = nil } }
    }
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
        searchTasks = []
        openPage = nil
        tabs = Self.storedTabs(demo: demo)
        front = UserDefaults.standard.string(forKey: Self.tabsKey(demo: demo) + ".front")
        loadColors()
        loadRules()
        reload()
        if demo && SmokeHarness.active {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.smoke() }
        }
    }

    private func smoke() {
        try? vault.write("projects/kuroe/smoke-tabela.md", "---\ntype: note\ntitle: Plano da entrega\n---\n\n# Plano da entrega\n\n| Etapa | Responsável | O que falta | Dias |\n| :--- | :---: | --- | ---: |\n| Desenho | Ana | Conferir cores nos temas claros e escuros antes de fechar a direção | 2 |\n| Código | Bruno | Tabelas e abas | 5 |\n| Teste | Carla | Passar no Mac e no iPhone | 1 |\n\nDepois disso, publicar.\n")
        try? vault.write("projects/kuroe/smoke-sumiu.md", "---\ntype: note\ntitle: Ideias de interface\n---\n\n# Ideias de interface\n\nTela de ajustes com mais respiro:\n\n![](assets/tela-ajustes.png)\n\nO texto continua.\n")
        if let link = try? vault.addImage(SmokeSample.png, ext: "png", for: "human/smoke-privada.md") {
            try? vault.write("human/smoke-privada.md", "---\ntype: note\ntitle: Ideias de interface\n---\n\n# Ideias de interface\n\n![](\(link))\n")
        }
        try? vault.write("projects/kuroe/smoke-leitura.md", "---\ntype: note\ntitle: Revisão da semana\n---\n\n# Revisão da semana\n\nO que ~~ficou para depois~~ entrou nesta versão. =={a}Destaque== é o padrão, =={w}atenção==, =={p}positivo== e =={n}nota== seguem como no Mac, e ==sem cor escolhida== também.\n\n- Revisar as telas\n- Testar no iPhone\n- Publicar quando aprovado\n\nFim.\n")
        try? vault.write("projects/kuroe/smoke-multi.md", "---\ntype: note\ntitle: Próximos passos\n---\n\n# Próximos passos\n\n- [ ] Revisar as telas\n- [ ] Testar no iPhone\n- [ ] Publicar quando aprovado\n\nFim.\n")
        try? vault.write("projects/kuroe/smoke-auto.md", "---\ntype: note\ntitle: Roteiro do lançamento\n---\n\n# Roteiro do lançamento\n\nLigar este roteiro ao material certo.\n")
        func note(_ name: String, _ title: String, _ body: String, extra: String = "") {
            try? vault.write("projects/kuroe/\(name).md",
                             "---\ntype: note\ntitle: \(title)\n\(extra)---\n\n# \(title)\n\n\(body)\n")
        }
        if SmokeHarness.bool("smokeLinks") {
            note("smoke-ligacoes", "Ideias para a semana", "Seguir o [[Plano da entrega]] e o [[Roteiro do lançamento]], no [[Tom de voz]].")
            note("smoke-ata", "Ata de segunda", "Partimos das [[Ideias para a semana]].")
        }
        if SmokeHarness.bool("smokeStale") {
            note("smoke-fonte", "Tom de voz", "Direto e simples.", extra: "rev: 3\n")
            note("smoke-guia", "Texto do convite", "Escrito a partir do tom de voz.", extra: "uses: [Tom de voz@1]\n")
        }
        reload()
        if SmokeHarness.string("smokeTabs") != nil { tabs = NoteTabs() }
        if let v = SmokeHarness.string("smokeFolder") { show(folder: v) }
        if let v = SmokeHarness.string("smokeTabs") { v.split(separator: ",").forEach { openInNewTab(String($0)) } }
        let size = SmokeHarness.bool("smokeCollapse") ? 3 : SmokeHarness.bool("smokeGroup") ? 2 : 0
        if size > 0, tabs.ids.count >= size {
            let chosen = Array(tabs.ids.prefix(size))
            editTabs { tabs in
                let group = tabs.newGroup(for: chosen[0], name: "Release")
                chosen.dropFirst().forEach { tabs.add($0, to: group) }
                if size == 3 { tabs.update(group) { $0.collapsed = true } }
            }
        }
        if let v = SmokeHarness.string("smokeDoc") { open(v) }
        if SmokeHarness.bool("smokeProps") { showProperties = true }
        if let v = SmokeHarness.string("smokeSection"), let wanted = AeliraSection(rawValue: v) {
            section = wanted
            mapProject = SmokeHarness.string("smokeProject")
        }
        if let v = SmokeHarness.string("smokeAgenda"), let wanted = AgendaTab(rawValue: v) {
            section = .agenda
            agendaTab = wanted
        }
        if let v = SmokeHarness.string("smokeNode") { graphSelection = v }
        if let v = SmokeHarness.string("smokePage"), let task = searchTasks.first(where: { $0.externalRef == v }) {
            section = .agenda
            showPage(task: task.id)
        }
        if let v = SmokeHarness.string("smokeTab") { settingsTab = v; settingsOpen = true }
        if !SmokeHarness.hasDeferredAction {
            SmokeHarness.markReady(after: 0.9)
        }
    }

    public func reload() {
        let read = vault.docs()
        if read != docs { docs = read }
        // @Published avisa a tela mesmo quando o valor é igual: só troca o que mudou
        let directories = vault.directories()
        if directories != folders { folders = directories }
        let found = vault.projects()
        if found != projectFolders { projectFolders = found }
        pruneTabs()
        let pending = vault.proposals()
        if pending != proposals { proposals = pending }
        let refs = vault.taskReferences(cache: &refFiles)
        if refs != taskRefs { taskRefs = refs }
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
        let refs = vault.taskReferences(cache: &refFiles)
        if refs != taskRefs { taskRefs = refs }
        revertUndone(snapshot.tasks)
        mirror(snapshot.tasks)
        searchTasks = snapshot.tasks
        let live = Set(snapshot.tasks.filter { $0.deletedAt == nil }.map(\.id))
        tabs.prune { id in
            if case .task(let task) = TabTarget(id) { return live.contains(task) }
            return true
        }
        if let page = openPage, !live.contains(page) { leavePage() }
        indexForSearch()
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

    /// Destino dos links `kuroe://today`, `daily` e `task/<id>`.
    public func open<H: StudioHost>(link: DeepLink, host: H) {
        paletteOpen = false
        settingsOpen = false
        switch link {
        case .today:
            section = .agenda
            agendaTab = .today
        case .tasks:
            section = .tasks
        case .habits:
            showHabits()
        case .daily:
            daily(host: host)
        case .task(let id):
            if host.snapshot.tasks.contains(where: { $0.id == id && $0.deletedAt == nil }) { host.showTask(id) }
        }
    }

    /// Toque num resultado da busca do sistema.
    public func open<H: StudioHost>(spotlight id: String, host: H) {
        if id.hasPrefix("task:"), let task = UUID(uuidString: String(id.dropFirst(5))) {
            open(link: .task(task), host: host)
        } else if id.hasPrefix("doc:"), let found = doc(String(id.dropFirst(4))) {
            open(found.id)
        }
    }

    /// Demo nunca vai para a busca do sistema.
    /// Lê o arquivo de cada tarefa: espera a pessoa parar, em vez de repetir a cada salvamento.
    private func indexForSearch() {
        #if canImport(CoreSpotlight)
        searchPass?.cancel()
        searchPass = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self else { return }
            let real = vault.root == Self.root(demo: false)
            let vault = vault, docs = docs, tasks = searchTasks
            // lê todos os arquivos de tarefa: fora da linha principal, para não engasgar a tela
            let entries = await Task.detached(priority: .utility) {
                real ? SpotlightIndex.entries(vault: vault, docs: docs, tasks: tasks) : []
            }.value
            guard !Task.isCancelled else { return }
            SpotlightSync.shared.update(entries)
        }
        #endif
    }

    // MARK: abas

    private static func tabsKey(demo: Bool) -> String { demo ? "kuroe.tabs.demo" : "kuroe.tabs" }

    private static func storedTabs(demo: Bool) -> NoteTabs {
        UserDefaults.standard.data(forKey: tabsKey(demo: demo))
            .flatMap { try? JSONDecoder().decode(NoteTabs.self, from: $0) } ?? NoteTabs()
    }

    // MARK: cores, favoritas e preferências de projeto

    private var isDemoVault: Bool { vault.root == Self.root(demo: true) }

    func loadColors() {
        let saved = UserDefaults.standard.dictionary(forKey: isDemoVault ? "kuroe.colors.demo" : "kuroe.colors")
        // a Demo já vem com as tags coloridas; o que a pessoa escolher por cima vale mais
        let seed = isDemoVault ? ["tag:release": "blue", "tag:mac": "coral", "tag:ci": "aqua", "tag:apple": "lilac",
                                  "tag:decisões": "pink"] : [:]
        colors = PropertyColors(seed.merging(saved as? [String: String] ?? [:]) { _, chosen in chosen })
    }

    private var rulesKey: String { isDemoVault ? "kuroe.propertyRules.demo" : "kuroe.propertyRules" }

    /// Regras de ocultar propriedades: só neste aparelho, nada vai para o arquivo.
    private func loadRules() {
        propertyRules = UserDefaults.standard.data(forKey: rulesKey)
            .flatMap { try? JSONDecoder().decode(PropertyRules.self, from: $0) } ?? PropertyRules()
    }

    public func setRule(_ visibility: PropertyVisibility, key: String, type: String) {
        propertyRules.set(visibility, key, type: type)
        if let data = try? JSONEncoder().encode(propertyRules) { UserDefaults.standard.set(data, forKey: rulesKey) }
    }

    public func setColor(_ color: String?, property: String, value: String) {
        colors.set(color, property, value)
        UserDefaults.standard.set(colors.values, forKey: isDemoVault ? "kuroe.colors.demo" : "kuroe.colors")
    }

    public func toggleStar(_ id: String) {
        guard var changed = doc(id) else { return }
        changed.meta["favorite"] = changed.isFavorite ? nil : .text("true")
        save(changed)
    }

    private func prefsKey(_ folder: String) -> String {
        (isDemoVault ? "kuroe.collection.demo." : "kuroe.collection.") + folder
    }

    public func prefs(_ folder: String) -> CollectionPrefs {
        UserDefaults.standard.data(forKey: prefsKey(folder))
            .flatMap { try? JSONDecoder().decode(CollectionPrefs.self, from: $0) } ?? CollectionPrefs()
    }

    public func setPrefs(_ prefs: CollectionPrefs, _ folder: String) {
        if let data = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(data, forKey: prefsKey(folder)) }
    }

    private func keepTabs() {
        let demo = vault.root == Self.root(demo: true)
        if let data = try? JSONEncoder().encode(tabs) {
            UserDefaults.standard.set(data, forKey: Self.tabsKey(demo: demo))
        }
    }

    /// Tarefas só saem quando o app manda o retrato delas (`sync`).
    private func pruneTabs() {
        let existing = Set(docs.map(\.id))
        tabs.prune { id in
            switch TabTarget(id) {
            case .note(let path): return existing.contains(path)
            case .folder(let folder): return project(folder: folder) != nil
            case .task: return true
            }
        }
    }

    private func arrive(_ tab: String) {
        let current = front.flatMap { tabs.ids.contains($0) ? $0 : nil } ?? tabs.ids.last
        if wantsNewTab || Self.commandClick {
            tabs.open(tab, after: current, inGroup: joins(tab))
        } else {
            tabs.navigate(to: tab, from: current)
        }
        wantsNewTab = false
        front = tab
    }

    /// ⌘-clique: abre em outra aba. Só conta clique; atalho com ⌘ não.
    public static var commandClick: Bool {
        #if os(macOS)
        guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type) else { return false }
        return event.modifierFlags.contains(.command)
        #else
        return false
        #endif
    }

    /// "Abrir em nova aba", para nota ou pasta.
    public func openInNewTab(_ id: String) {
        wantsNewTab = true
        switch TabTarget(id) {
        case .note(let path): open(path)
        case .folder(let folder): show(folder: folder)
        case .task(let task): showPage(task: task, newTab: true)
        }
        wantsNewTab = false
    }

    /// O "+" da faixa: escolhe no ⌘K o que vai na aba nova.
    public func newTab() {
        paletteOpen = true
        wantsNewTab = true
    }

    /// "Abrir como página" (TL-50): a aba atual passa a ser a tarefa.
    public func showPage(task: UUID, newTab: Bool = false) {
        let tab = TabTarget.task(task).id
        if openPage == nil { pageOrigin = section }
        if newTab { wantsNewTab = true }
        openDoc = nil
        openFolder = nil
        arrive(tab)
        openPage = task
        section = .studio
        paletteOpen = false
    }

    /// "‹ voltar" da página da tarefa.
    public func leavePage() {
        guard let page = openPage else { return }
        let existing = Set(docs.map(\.id))
        let previous = tabs.back(from: TabTarget.task(page).id) { id in
            switch TabTarget(id) {
            case .note(let path): return existing.contains(path)
            case .folder(let folder): return project(folder: folder) != nil
            case .task: return false
            }
        }
        openPage = nil
        if let previous { front = previous }
        if pageOrigin != .studio {
            section = pageOrigin
        } else if let previous {
            switch TabTarget(previous) {
            case .note(let path): open(path)
            case .folder(let folder): show(folder: folder)
            case .task: break
            }
        } else {
            section = .agenda
        }
    }

    /// A aba que está na frente.
    public func currentTab(task: UUID?) -> String? {
        if let task { return TabTarget.task(task).id }
        guard section == .studio else { return nil }
        if let openPage { return TabTarget.task(openPage).id }
        return openDoc ?? openFolder.map { TabTarget.folder($0).id }
    }

    /// De onde a página veio, para o rótulo do "‹ voltar".
    public var pageBackTitle: String {
        switch pageOrigin {
        case .home: return "Início"
        case .habits: return "Hábitos"
        case .agenda, .tasks:
            return agendaTab == .list ? "Tarefas" : "Agenda"
        case .map: return "Mapa"
        default: return "Voltar"
        }
    }

    public func tabTitle(_ id: String) -> String {
        switch TabTarget(id) {
        case .note(let path): return doc(path)?.title ?? path
        case .folder(let folder): return folderTitle(folder)
        case .task(let task): return searchTasks.first { $0.id == task }?.title ?? "Tarefa"
        }
    }

    public func activate(_ id: String, showTask: (UUID) -> Void) {
        switch TabTarget(id) {
        case .note(let path): open(path)
        case .folder(let folder): show(folder: folder)
        case .task(let task):
            // no iPhone não há página: a tarefa sobe na folha
            #if os(macOS)
            showPage(task: task)
            #else
            showTask(task)
            #endif
        }
    }

    /// Fecha a aba; se era a da frente, passa para a vizinha.
    public func closeTab(_ id: String, showTask: (UUID) -> Void = { _ in }) {
        let wasFront = currentTab(task: nil) == id
        let next = tabs.close(id)
        guard wasFront else { return }
        front = nil
        if case .task = TabTarget(id) { openPage = nil } else if openDoc == id { openDoc = nil } else { openFolder = nil }
        if let next { activate(next, showTask: showTask) }
    }

    public func editTabs(_ change: (inout NoteTabs) -> Void) {
        change(&tabs)
    }

    /// Aba aberta por um link de dentro da nota: fica no grupo de onde a pessoa saiu.
    public func stayInGroup(_ tab: String) { linkedTab = tab }

    private var linkedTab: String?

    private func joins(_ tab: String) -> Bool {
        defer { linkedTab = nil }
        return linkedTab == tab
    }

    public func closeOtherTabs() {
        if let front = currentTab(task: nil) { tabs.keep(only: front) }
    }

    public func stepTab(_ step: Int, showTask: (UUID) -> Void = { _ in }) {
        if let front = currentTab(task: nil), let next = tabs.next(after: front, by: step) {
            activate(next, showTask: showTask)
        }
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

    public func move(_ id: String, to directory: String, includingPrivateImages: Bool = false) {
        attempt("Não consegui mover.") {
            let new = try vault.move(id, to: directory, includingPrivateImages: includingPrivateImages)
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
        graphPinned = id
        graphSelection = id
        mapProject = doc(id)?.project
        section = .map
    }

    /// "Copiar para assets/": só vale pelo clique da pessoa.
    public func bringImages(_ id: String) {
        attempt("Não consegui copiar as imagens.") { try vault.bringImages(id) }
    }

    public func save(_ doc: StudioDoc) {
        do {
            let wasPrivate = vault.read(doc.id)?.isPrivate
            try vault.write(doc)
            var saved = doc
            // virou privada: as imagens vão junto para `human/assets/`. O caminho inverso pede confirmação.
            if wasPrivate == false, doc.isPrivate {
                try vault.relinkImages(doc.id, was: doc.id, wasPrivate: false, exposing: false)
                saved.body = vault.read(doc.id)?.body ?? doc.body
            }
            if let i = docs.firstIndex(where: { $0.id == doc.id }) { docs[i] = saved } else { reload() }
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
        guard let path = try? vault.ensureDaily(today: today, habits: habits, agenda: agenda) else {
            message = "Não consegui criar o Diário."
            return
        }
        if doc(path) == nil { reload() }
        open(path)
    }

    /// Guarda um print numa nota (nil: Diário de hoje). Numa nota privada a imagem vai para `human/assets/`.
    func keep<H: StudioHost>(print data: Data, text: String?, into destination: String?, host: H) -> Bool {
        if let refusal = PrintCapture.refusal(demo: host.isDemo) {
            message = refusal
            return false
        }
        if destination == nil { daily(host: host) }
        guard let id = destination ?? openDoc, doc(id) != nil,
              let prepared = NoteAssets.prepare(data),
              let link = try? vault.addImage(prepared.data, ext: prepared.ext, for: id),
              var fresh = vault.read(id) else {
            message = "Não consegui guardar o print."
            return false
        }
        fresh.body = PrintCapture.appending(to: fresh.body, link: link, text: text)
        save(fresh)
        reload()
        open(id)
        return true
    }

    /// `[[…]]` tocado: abre a nota ou, se não houver, a tarefa com esse título.
    public func follow<H: StudioHost>(_ name: String, host: H) {
        if name.hasPrefix("task:") {
            if let task = task(slug: String(name.dropFirst(5)), host: host) {
                host.showTask(task.id)
            }
        } else if let target = Wikilink.resolve(name, in: links.names).flatMap(doc) {
            stayInGroup(target.id)
            open(target.id)
        } else {
            let key = Wikilink.key(name)
            let found = host.snapshot.tasks.filter { $0.deletedAt == nil && $0.archivedAt == nil && StudioDoc.slug($0.title) == key }
            if let task = found.first(where: \.isOpen) ?? found.first {
                host.showTask(task.id)
            } else if let template = doc(titled: name) {
                stayInGroup(template.id)
                open(template.id)
            } else if let folder = projectFolders.first(where: { StudioDoc.slug($0.project.name) == key }) {
                stayInGroup(TabTarget.folder(folder.folder).id)
                openFolder = folder.folder
            }
        }
    }

    /// Tarefas ligadas à nota por `[[…]]`, de um lado ou de outro. As promovidas do checklist ficam de fora.
    public func linkedTasks<H: StudioHost>(_ doc: StudioDoc, host: H) -> [TaskItem] {
        let promoted = Set(Markdown.taskLinks(doc.body).map(\.slug))
        // o que a nota cita e não é outra nota
        let index = links
        let named = Set(Markdown.links(doc.body).filter { Wikilink.resolve($0, in: index.names) == nil }.compactMap(Wikilink.key))
        let tasks = host.snapshot.tasks, refs = taskRefs
        let table = taskLinkCache.flatMap { $0.isCurrent(index, tasks: tasks, refs: refs) ? $0 : nil }
            ?? TaskLinkTable(index, tasks: tasks, refs: refs)
        taskLinkCache = table
        return table.linked(note: doc.id, named: named).filter { $0.externalRef.map(promoted.contains) != true }
    }

    // MARK: tarefas promovidas

    public func task<H: StudioHost>(slug: String, host: H) -> TaskItem? {
        host.snapshot.tasks.first { $0.externalRef == slug && $0.deletedAt == nil }
    }

    /// Item local da nota vira tarefa de verdade, no projeto da nota.
    public func promote<H: StudioHost>(_ doc: StudioDoc, line: Int, host: H) {
        promote(doc, lines: [line], host: host)
    }

    /// Várias linhas de uma vez, com um só "Desfazer". `announce` mostra o aviso.
    public func promote<H: StudioHost>(_ doc: StudioDoc, lines: [Int], host: H, announce: Bool = true) {
        let blocks = Markdown.blocks(doc.body)
        let project = projects.first { p in doc.project.map(StudioDoc.slug) == StudioDoc.slug(p.name) }?.id
        var changed = doc
        var adds: [Mutation] = []
        var made: [TaskItem] = []
        for line in lines {
            guard let block = blocks.first(where: { $0.id == line }), case .check(let done) = block.kind,
                  !block.text.isEmpty else { continue }
            let slug = StudioDoc.slug(block.text) + "-" + String(UUID().uuidString.prefix(4)).lowercased()
            var task = TaskItem(title: block.text, status: done ? .done : .todo)
            task.source = "note"
            task.assignee = Assignee.me
            task.externalRef = slug
            task.createdAt = host.now
            task.projectID = project
            guard let add = Mutation.add(.tasks, task) else { continue }
            adds.append(add)
            made.append(task)
            changed.body = Markdown.promote(changed.body, line: line, slug: slug)
        }
        guard !adds.isEmpty else { return }
        // o texto muda antes: o `sync` das tarefas já encontra a nota atualizada
        save(changed)
        host.perform(adds)
        promoted = made.compactMap { task in task.externalRef.map { (task.id, doc.id, $0) } }
        undoArmed = true
        guard announce else { return }
        let text = made.count == 1 ? "1 tarefa criada" : "\(made.count) tarefas criadas"
        host.habitToast(text, undo: undoPromotion(now: host.now))
    }

    private func undoPromotion(now: Date) -> [Mutation] {
        promoted.map { .patch(.tasks, id: $0.task.uuidString.lowercased(), ["deleted_at": .date(now)]) }
    }

    /// ⌘Z logo depois de criar: apaga as tarefas e devolve as linhas. Falso se não há o que desfazer.
    public func undoLastPromotion<H: StudioHost>(host: H) -> Bool {
        guard undoArmed, !promoted.isEmpty else { return false }
        undoArmed = false
        host.perform(undoPromotion(now: host.now))
        return true
    }

    /// A pessoa voltou a escrever: o ⌘Z volta a ser do editor.
    public func forgetPromotion() { undoArmed = false }

    /// Tarefa recém-criada que foi desfeita: a linha volta a ser um item local.
    private func revertUndone(_ tasks: [TaskItem]) {
        let gone = promoted.filter { entry in tasks.contains { $0.externalRef == entry.slug && $0.deletedAt != nil } }
        guard !gone.isEmpty else { return }
        promoted.removeAll { entry in gone.contains { $0.slug == entry.slug } }
        for entry in gone {
            guard var doc = doc(entry.doc) else { continue }
            doc.body = Markdown.demote(doc.body, slug: entry.slug)
            save(doc)
        }
    }

    /// "Criar nota" do `[[`: nasce na pasta da nota atual, sem sair de onde se escreve.
    public func createNote(_ title: String, near id: String, today: Day) {
        let folder = doc(id)?.directory ?? "human"
        let path = vault.newPath(in: folder.isEmpty ? "human" : folder, title: title)
        var meta = Frontmatter()
        meta["type"] = .text("note")
        meta["title"] = .text(title)
        meta["created"] = .text(today.value)
        save(StudioDoc(id: path, meta: meta, body: "# \(title)\n\n"))
        reload()
    }

    public func linkSuggestions<H: StudioHost>(_ query: String, from id: String, host: H, limit: Int) -> [LinkSuggest.Item] {
        LinkSuggest.items(query, docs: docs, projects: projectFolders.map { ($0.project.name, $0.folder) },
                          tasks: host.snapshot.liveTasks.filter { $0.archivedAt == nil }.map(\.title),
                          current: id, demo: host.isDemo, limit: limit)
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
            try vault.relinkImages(path, was: output.id, wasPrivate: output.isPrivate, exposing: false)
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
        repaint()
    }

    /// Mostra o tema no app inteiro sem gravar a escolha como definitiva.
    public func previewTheme(_ id: String) {
        let original = themeBeforePreview ?? Appearance.themeID
        Appearance.themeID = id
        themeBeforePreview = id == original ? nil : original
        repaint()
    }

    public func applyTheme() { themeBeforePreview = nil }

    private func repaint() {
        stamp = Appearance.stamp
        LookSignal.shared.stamp = stamp
    }

    public func setSurface(_ surface: SurfaceStyle) {
        Appearance.surface = surface
        repaint()
    }

    // MARK: ⌘K

    public func run<H: StudioHost>(_ action: PaletteItem.Action, host: H) {
        paletteOpen = false
        switch action {
        case .open(let doc): open(doc)
        case .task(let id): host.showTask(id)
        case .project(let name):
            if Self.hasMap {
                graphSelection = StudioGraph.projectID(name)
                graphMode = .pulse
                mapProject = name
                section = .map
            } else if let folder = projectFolders.first(where: { $0.project.name == name })?.folder {
                show(folder: folder)
            }
        case .tag: break
        case .theme(let id): setTheme(id)
        case .command(let id):
            switch id {
            case "newNote": newNote(today: host.today)
            case "newTask": host.startNewTask()
            case "daily": daily(host: host)
            case "map": section = .map
            case "theme": host.toggleScheme()
            case "surface": setSurface(Appearance.surface == .glass ? .solid : .glass)
            case "themes": openThemeHud("", host: host)
            case "home": section = .home
            case "agenda": section = .agenda
            case "tasks": section = .tasks
            case "habits": showHabits()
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
