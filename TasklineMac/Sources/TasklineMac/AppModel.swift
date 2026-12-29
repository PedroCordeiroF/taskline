import AppKit
import SwiftUI
import TasklineCalendar
import TasklineCore

enum CaptureOrigin { case plus, center }

enum ThemeChoice: String, CaseIterable, Identifiable {
    case system = "Sistema", light = "Claro", dark = "Escuro"
    var id: String { rawValue }
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct Toast: Identifiable {
    let id = UUID()
    var text: String
    var undo: [Mutation] = []
}

@MainActor
final class AppModel: ObservableObject, StudioHost {
    /// Estúdio (.md) e navegação.
    let studio = StudioModel()
    /// Sugestões de hábito recusadas neste aparelho.
    @Published var habitDismissed = HabitDismissals.load() {
        didSet { HabitDismissals.save(habitDismissed) }
    }
    @Published var snapshot = Snapshot() { didSet { rebuildDisplay() } }
    @Published var inspected: UUID?
    /// Evento do Calendário com a ficha aberta (`event:<chave>`).
    @Published var openedMeeting: String?
    @Published var capture: CaptureOrigin?
    @Published var toast: Toast?
    @Published var isDemo = true
    @Published var needsLogin = false
    /// Tela de login aberta.
    @Published var showLogin = false
    /// Entrou, mas a conta não tem projeto nem tarefa.
    @Published var emptyAccount = false
    @Published var status = ""
    @Published var now = Date()
    @Published var localEvents: [LocalEvent] = [] {
        didSet {
            agendaCache = LocalAgenda(localEvents)
            rebuildDisplay()
        }
    }
    private var agendaCache = LocalAgenda()
    @Published var calendars: [CalendarInfo] = []
    @Published var calendarDenied = false
    /// Linha de diagnóstico: tipos de conta e quantidades.
    @Published var calendarSources: String?
    @Published var calendarAccess = CalendarAccess.notDetermined
    @Published var livingCards = UserDefaults.standard.object(forKey: "livingCards") as? Bool ?? true {
        didSet { UserDefaults.standard.set(livingCards, forKey: "livingCards") }
    }
    @Published var theme = ThemeChoice(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .system {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
    }
    @Published var detailPresentation = DetailPresentation(stored: UserDefaults.standard.string(forKey: "detailPresentation")) {
        didSet { UserDefaults.standard.set(detailPresentation.rawValue, forKey: "detailPresentation") }
    }
    @Published var hotKey = HotKeyChoice(rawValue: UserDefaults.standard.string(forKey: "hotKey") ?? "") ?? .controlOptionSpace {
        didSet {
            UserDefaults.standard.set(hotKey.rawValue, forKey: "hotKey")
            registerHotKey()
        }
    }

    private let folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("taskline", isDirectory: true)
    private lazy var engine = SyncEngine(file: folder.appendingPathComponent("queue.json"))
    private var client: SupabaseClient?
    private let calendar = EventKitSource()
    /// Só a leitura de eventos mais recente vale.
    private var eventsRead = 0
    private let hotKeyCenter = HotKey()
    private let capturePanel = CapturePanelController()
    private var chain: Task<Void, Never>?
    private var reloadTask: Task<Void, Never>?
    private var timer: Timer?
    private var keyMonitor: Any?
    private var started = false
    /// "Agora não": não reabrir o login sozinho.
    private var loginDismissed = false
    private var checkEmpty = false

    private var configFile: URL { folder.appendingPathComponent("config.json") }
    private var cacheFile: URL { folder.appendingPathComponent(isDemo ? "demo-aelira.json" : "cache.json") }

    var today: Day { Day(date: now) }

    /// Com acesso ao Calendário, as reuniões vêm do próprio Mac (nada de detalhe vai à nuvem).
    /// Guardado pronto: as telas leem isto muitas vezes por desenho.
    private(set) var display = Snapshot()

    private func rebuildDisplay() {
        display = agendaCache.display(snapshot, useLocal: !localEvents.isEmpty)
    }

    func localEvent(for item: AgendaItem) -> LocalEvent? {
        agendaCache.event(for: item.id)
    }

    func localEvent(forID itemID: String) -> LocalEvent? { agendaCache.event(for: itemID) }

    var meetingDetail: MeetingDetail? {
        guard let id = openedMeeting else { return nil }
        let event = localEvent(forID: id)
        let info = calendars.first { $0.id == event?.calendarKey }
        return MeetingDetail.make(itemID: id, display: display, event: event,
                                  calendarName: info.map { $0.name + " · " + $0.account })
    }

    // MARK: início

    func start() {
        if started { return }
        started = true
        restoreConnection()
        loadCache()
        studio.configure(demo: isDemo, today: today)
        studio.sync(snapshot, demo: isDemo)
        applyVelaIcon(studio.icon)
        registerHotKey()
        installKeyMonitor()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        Task {
            if false { await Notifications.requestPermission() }
            if false { await setUpCalendar() }
            refresh()
        }
    }

    private func tick() {
        now = Date()
        readCalendar()
        refresh()
    }

    private func loadCache() {
        if let data = try? Data(contentsOf: cacheFile), let saved = try? TLJSON.decoder.decode(Snapshot.self, from: data) {
            snapshot = saved
        } else {
            snapshot = isDemo ? Demo.snapshot() : Snapshot()
        }
        // demonstração salva antes dos Hábitos ganha os exemplos
        if isDemo, snapshot.habitData == nil { snapshot.habitData = Demo.snapshot().habitData }
    }

    private func saveCache() {
        if let data = try? TLJSON.encoder.encode(snapshot) { PrivateFile.write(data, to: cacheFile) }
    }

    func habitToast(_ text: String, undo: [Mutation]) {
        toast = Toast(text: text, undo: undo)
    }

    // MARK: mudanças e sincronização

    func perform(_ mutations: [Mutation]) {
        for mutation in mutations { snapshot.apply(mutation) }
        saveCache()
        studio.sync(snapshot, demo: isDemo)
        Notifications.schedule(snapshot)
        // banco sem a parte de Hábitos: eles ficam só no aparelho e não vão para a fila
        var outgoing = mutations
        if let habits = snapshot.habitData, habits.localOnly == true {
            HabitLocalStore.save(habits)
            outgoing = mutations.filter { !$0.isHabit }
        }
        guard client != nil, !outgoing.isEmpty else { return }
        let queued = outgoing
        let previous = chain
        chain = Task {
            await previous?.value
            for mutation in queued { await engine.enqueue(mutation) }
            await flush()
        }
    }

    private func flush() async {
        guard let client else { return }
        let result = await engine.flush(using: client)
        if let message = result.rejected.first { toast = Toast(text: "O servidor recusou: " + message) }
        switch result.stoppedBy {
        case .unauthorized?: askLogin()
        case .unavailable?: status = "Sem conexão. Mudanças guardadas neste Mac."
        default:
            status = ""
            if result.sent > 0 { scheduleReload() }
        }
    }

    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { await reload() }
        }
    }

    func refresh() {
        guard client != nil else {
            Notifications.schedule(snapshot)
            return
        }
        Task {
            await chain?.value
            await flush()
            await reload()
            await pushCalendar()
        }
    }

    private func reload() async {
        guard let client else { return }
        do {
            var fresh = try await client.load()
            if fresh.habitData == nil { fresh.habitData = HabitLocalStore.load() }
            for mutation in await engine.pending { fresh.apply(mutation) }
            snapshot = fresh
            runHabitAutoComplete()
            saveCache()
            studio.sync(snapshot, demo: isDemo)
            needsLogin = false
            status = ""
            let empty = fresh.projects.isEmpty && fresh.tasks.isEmpty
            if checkEmpty { emptyAccount = empty } else if !empty { emptyAccount = false }
            checkEmpty = false
            Notifications.schedule(snapshot)
        } catch SendError.unauthorized {
            askLogin()
        } catch SendError.rejected(let message) {
            status = "Erro do servidor: " + message
        } catch {
            status = "Sem conexão. Mudanças guardadas neste Mac."
        }
    }

    // MARK: conexão

    private func restoreConnection() {
        let saved = SupabaseConfig.load(from: configFile)
        let bundled = SupabaseConfig.bundled()
        let route = LaunchRoute.decide(hasSavedConfig: saved != nil, hasBundledConfig: bundled != nil,
                                       hasSession: KeychainSessionStorage().load() != nil,
                                       prefersDemo: UserDefaults.standard.bool(forKey: "prefersDemo"))
        if route == .welcome { showLogin = true }
        guard route == .connected || route == .sessionExpired, let config = saved ?? bundled else { return }
        client = SupabaseClient(config: config, storage: KeychainSessionStorage())
        isDemo = false
        if route == .sessionExpired {
            needsLogin = true
            showLogin = true
        }
    }

    var loginDraft: LoginDraft {
        LoginDraft(config: SupabaseConfig.load(from: configFile) ?? SupabaseConfig.bundled(),
                   email: UserDefaults.standard.string(forKey: LoginDraft.lastEmailKey) ?? "")
    }

    func openLogin() {
        showLogin = true
    }

    func dismissLogin() {
        loginDismissed = true
        showLogin = false
    }

    private func askLogin() {
        needsLogin = true
        if !loginDismissed { openLogin() }
    }

    /// Devolve a mensagem de erro, ou nil quando conectou.
    func connect(url: String, key: String, email: String, password: String) async -> String? {
        guard let config = SupabaseConfig(url: url, key: key) else {
            return ConfigPaste.containsSecret(key)
                ? AuthError.invalidAPIKey.localizedDescription
                : "Confira o endereço (precisa começar com https://) e a chave publicável."
        }
        let candidate = SupabaseClient(config: config, storage: KeychainSessionStorage())
        do {
            try await candidate.signIn(email: email, password: password)
        } catch {
            return error.localizedDescription
        }
        config.save(to: configFile)
        UserDefaults.standard.set(email.trimmingCharacters(in: .whitespacesAndNewlines), forKey: LoginDraft.lastEmailKey)
        UserDefaults.standard.set(false, forKey: "prefersDemo")
        client = candidate
        isDemo = false
        needsLogin = false
        showLogin = false
        loginDismissed = false
        emptyAccount = false
        checkEmpty = true
        status = ""
        inspected = nil
        loadCache()
        studio.configure(demo: false, today: today)
        studio.sync(snapshot, demo: isDemo)
        refresh()
        return nil
    }

    /// Guarda endereço e chave (são públicos) para voltar ao login sem digitar de novo.
    func useDemo() {
        let old = client
        client = nil
        Task {
            await old?.signOut()
            await engine.clear()
        }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("cache.json"))
        UserDefaults.standard.set(true, forKey: "prefersDemo")
        isDemo = true
        needsLogin = false
        showLogin = false
        loginDismissed = false
        emptyAccount = false
        checkEmpty = false
        status = ""
        inspected = nil
        loadCache()
        studio.configure(demo: true, today: today)
        studio.sync(snapshot, demo: isDemo)
    }

    // MARK: calendário

    private func setUpCalendar() async {
        let granted = (try? await calendar.requestAccess()) ?? false
        calendarDenied = !granted
        calendar.onChange { [weak self] in Task { await self?.loadCalendars() } }
        calendar.refreshSources()
        await loadCalendars()
    }

    /// Botão "Recarregar calendários".
    func reloadCalendars() {
        calendar.reload()
        Task { await loadCalendars() }
    }

    func allowCalendar() {
        Task { await setUpCalendar() }
    }

    private func loadCalendars() async {
        calendarAccess = calendar.access
        calendarDenied = calendar.isDenied
        let inventory = await calendar.inventory()
        calendars = inventory.calendars
        calendarSources = inventory.sources
        await loadEvents()
    }

    func readCalendar() {
        Task { await loadEvents() }
    }

    private func loadEvents() async {
        eventsRead += 1
        let current = eventsRead
        let ids = Set(snapshot.calendarPrefs.map(\.calendarKey))
        let from = today.adding(days: -7).date(), to = today.adding(days: 21).date()
        let events = await calendar.events(calendarIDs: ids, from: from, to: to) ?? []
        guard current == eventsRead else { return }
        localEvents = events
        runHabitAutoComplete()
    }

    func setCalendar(_ info: CalendarInfo, mode: CalendarMode?) {
        if let mode {
            let pref = CalendarPref(calendarKey: info.id, name: info.name, accountName: info.account, mode: mode)
            if let row = try? TLJSON.object(pref) { perform([.upsert(.calendarPrefs, row)]) }
        } else {
            perform([.delete(.calendarPrefs, id: info.id)])
        }
        readCalendar()
        refresh()
    }

    private func pushCalendar() async {
        guard let client, await engine.pending.isEmpty else { return }
        let modes = Dictionary(uniqueKeysWithValues: snapshot.calendarPrefs.map { ($0.calendarKey, $0.mode) })
        let from = today.adding(days: -1).date(), to = today.adding(days: 14).date()
        // nil = sem permissão ou calendário sumido: não mexe no espelho
        guard let events = await calendar.events(calendarIDs: Set(modes.keys), from: from, to: to) else { return }
        try? await client.replaceCalendarWindow(from: from, to: to, events: CalendarMirror.events(from: events, modes: modes))
    }

    // MARK: ações

    func go(_ section: AeliraSection, agenda: AgendaTab? = nil) {
        studio.section = section
        if let agenda { studio.agendaTab = agenda }
        studio.paletteOpen = false
        inspected = nil
        openedMeeting = nil
    }

    func openCapture(_ origin: CaptureOrigin) {
        if !showLogin { capture = origin }
    }

    private func registerHotKey() {
        hotKeyCenter.register(hotKey) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.capturePanel.show(model: self)
            }
        }
        // ⌘⇧L vale no Mac inteiro
        hotKeyCenter.registerThemeToggle { [weak self] in
            Task { @MainActor in self?.toggleScheme() }
        }
    }

    // MARK: Estúdio

    var syncStatus: String { status.isEmpty ? "Sincronizado com o seu Supabase." : status }

    var schemeName: String {
        get { theme.rawValue }
        set { theme = ThemeChoice(rawValue: newValue) ?? .system }
    }

    func toggleScheme() {
        let dark = theme.scheme.map { $0 == .dark }
            ?? (NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        theme = dark ? .light : .dark
    }

    func showTask(_ id: UUID) {
        studio.paletteOpen = false
        inspected = id
    }

    func startNewTask() { openCapture(.center) }

    func useVelaIcon(_ icon: VelaIcon) { applyVelaIcon(icon) }

    private func applyVelaIcon(_ icon: VelaIcon) {
        // nil volta ao ícone do pacote (Aurora)
        NSApp.applicationIconImage = icon.asset.flatMap { Bundle.main.url(forResource: $0, withExtension: "png") }
            .flatMap(NSImage.init(contentsOf:))
    }

    /// N abre a captura, Esc fecha os Detalhes (no popup, mesmo digitando), Espaço abre/fecha.
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !self.showLogin, !self.studio.paletteOpen, !(NSApp.keyWindow is NSPanel), self.openedMeeting == nil,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            let popupOpen = self.inspected != nil && self.detailPresentation == .popup
            let editor = NSApp.keyWindow?.firstResponder as? NSTextView
            if event.keyCode == 53, popupOpen, editor?.hasMarkedText() != true {
                self.inspected = nil
                return nil
            }
            guard !(NSApp.keyWindow?.firstResponder is NSText), !popupOpen else { return event }
            if event.charactersIgnoringModifiers?.lowercased() == "n" {
                self.openCapture(.center)
                return nil
            }
            if self.studio.section == .agenda,
               let index = ["1", "2", "3"].firstIndex(of: event.charactersIgnoringModifiers ?? "") {
                self.studio.agendaTab = AgendaTab.allCases[index]
                return nil
            }
            if event.keyCode == 53, self.inspected != nil {
                self.inspected = nil
                return nil
            }
            return event
        }
    }

    func create(_ result: QuickCapture.Result, open: Bool) {
        let task = result.task(today: today)
        guard !task.title.isEmpty, let mutation = Mutation.add(.tasks, task) else { return }
        perform([mutation])
        let place = snapshot.project(task.projectID)?.name ?? "Caixa de entrada"
        toast = Toast(text: "Criada em \(place)",
                      undo: [.patch(.tasks, id: key(task.id), ["deleted_at": .date(Date())])])
        if open { inspected = task.id }
    }

    func key(_ id: UUID) -> String { id.uuidString.lowercased() }

    func patch(_ id: UUID, _ fields: JSONObject) {
        perform([.patch(.tasks, id: key(id), fields)])
    }

    func toggleDone(_ task: TaskItem) {
        let done = task.status != .done
        var mutations: [Mutation] = [.patch(.tasks, id: key(task.id), ["status": .string(done ? "done" : "todo")])]
        // no modo Demo a próxima repetição é criada aqui; no Supabase, pelo banco
        if done, isDemo, let next = snapshot.nextOccurrence(of: task, today: today), let add = Mutation.add(.tasks, next) {
            mutations.append(add)
        }
        perform(mutations)
        if done {
            toast = Toast(text: "Concluída", undo: [.patch(.tasks, id: key(task.id), ["status": .string(task.status.rawValue)])])
        }
    }

    func archive(_ task: TaskItem) {
        patch(task.id, ["archived_at": .date(Date())])
        toast = Toast(text: "Arquivada", undo: [.patch(.tasks, id: key(task.id), ["archived_at": .null])])
    }

    func delete(_ task: TaskItem) {
        if inspected == task.id { inspected = nil }
        patch(task.id, ["deleted_at": .date(Date())])
        toast = Toast(text: "Excluída", undo: [.patch(.tasks, id: key(task.id), ["deleted_at": .null])])
    }

    func schedule(_ id: UUID, at date: Date) {
        let minutes = snapshot.task(id)?.durationMin ?? AgendaItem.defaultTaskMinutes
        patch(id, ["scheduled_at": .date(date), "duration_min": .int(minutes)])
    }

    func startNow(_ task: TaskItem) {
        let quarter = (now.timeIntervalSince1970 / 900).rounded(.down) * 900
        patch(task.id, ["scheduled_at": .date(Date(timeIntervalSince1970: quarter)), "duration_min": .int(30),
                        "status": .string("doing")])
    }

    /// Texto arrastado: "task:<id>".
    func draggedTask(_ items: [String]) -> UUID? {
        items.first.flatMap { $0.hasPrefix("task:") ? UUID(uuidString: String($0.dropFirst(5))) : nil }
    }

    func turnIntoTask(_ ref: String) {
        let local = UUID()
        perform([.taskFromBriefing(date: today, ref: ref, projectID: nil, localTaskID: local),
                 .patch(.tasks, id: key(local), ["pinned": .bool(true)])])
    }
}
