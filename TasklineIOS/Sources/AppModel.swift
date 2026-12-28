import SwiftUI
import TasklineCalendar
import TasklineCore

enum AppTab: String, CaseIterable { case today, week, list, metrics }
enum ListTab: String, CaseIterable { case open = "Abertas", proposals = "Propostas", archive = "Arquivo" }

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

/// Tarefa sendo arrastada da bandeja.
struct DragState {
    var taskID: UUID
    var title: String
    var minutes: Int
    var colorName: String?
    var location: CGPoint
    var day: Day
    var start: Date?
}

@MainActor
final class AppModel: ObservableObject, HabitHost {
    /// Sugestões de hábito recusadas neste aparelho.
    @Published var habitDismissed = HabitDismissals.load() {
        didSet { HabitDismissals.save(habitDismissed) }
    }
    @Published var snapshot = Snapshot() { didSet { rebuildDisplay() } }
    @Published var tab: AppTab = .today
    @Published var listTab: ListTab = .open
    @Published var showBriefing = false
    @Published var showSettings = false
    /// Tela Hábitos, aberta por "Ver todos".
    @Published var showHabits = false
    @Published var inspected: UUID?
    /// Evento do Calendário com a ficha aberta (`event:<chave>`).
    @Published var openedMeeting: String?
    @Published var captureOpen = false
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
    @Published var drag: DragState?
    @Published var trayOpen = false
    @Published var weekDay = Day(date: Date())
    @Published var createdCount = 0
    /// Calendários desligados neste iPhone. A escolha é local e não sobe.
    @Published var hiddenCalendars = Set(UserDefaults.standard.stringArray(forKey: "hiddenCalendars") ?? []) {
        didSet { UserDefaults.standard.set(Array(hiddenCalendars), forKey: "hiddenCalendars") }
    }
    @Published var livingCards = UserDefaults.standard.object(forKey: "livingCards") as? Bool ?? true {
        didSet { UserDefaults.standard.set(livingCards, forKey: "livingCards") }
    }
    @Published var theme = ThemeChoice(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .system {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
    }

    /// Tamanho da tela, para a régua do arrasto.
    var screen = CGSize(width: 390, height: 844)

    private let folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("taskline", isDirectory: true)
    private lazy var engine = SyncEngine(file: folder.appendingPathComponent("queue.json"))
    private var client: SupabaseClient?
    private let calendar = EventKitSource()
    /// Só a leitura de eventos mais recente vale.
    private var eventsRead = 0
    private var chain: Task<Void, Never>?
    private var reloadTask: Task<Void, Never>?
    private var timer: Timer?
    private var started = false
    /// "Agora não": não reabrir o login sozinho.
    private var loginDismissed = false
    private var checkEmpty = false

    private var configFile: URL { folder.appendingPathComponent("config.json") }
    private var cacheFile: URL { folder.appendingPathComponent(isDemo ? "demo.json" : "cache.json") }

    var today: Day { Day(date: now) }

    /// Com acesso ao Calendário, as reuniões vêm do próprio iPhone.
    /// Guardado pronto: as telas leem isto muitas vezes por desenho.
    private(set) var display = Snapshot()

    private func rebuildDisplay() {
        display = agendaCache.display(snapshot, useLocal: calendar.hasAccess)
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

    func task(for item: AgendaItem) -> TaskItem? {
        item.kind == .task ? snapshot.task(UUID(uuidString: String(item.id.dropFirst(5)))) : nil
    }

    // MARK: início

    func start() {
        if started { return }
        started = true
        restoreConnection()
        loadCache()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        Task {
            await Notifications.requestPermission()
            await setUpCalendar()
            refresh()
        }
    }

    func tick() {
        guard started else { return }
        let before = today
        now = Date()
        if today != before { weekDay = today }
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
        Notifications.schedule(snapshot)
        guard client != nil else { return }
        let previous = chain
        chain = Task {
            await previous?.value
            for mutation in mutations { await engine.enqueue(mutation) }
            await flush()
        }
    }

    private func flush() async {
        guard let client else { return }
        let result = await engine.flush(using: client)
        if let message = result.rejected.first { toast = Toast(text: "O servidor recusou: " + message) }
        switch result.stoppedBy {
        case .unauthorized?: askLogin()
        case .unavailable?: status = "Sem conexão. Mudanças guardadas neste iPhone."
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
        }
    }

    private func reload() async {
        guard let client else { return }
        do {
            var fresh = try await client.load()
            for mutation in await engine.pending { fresh.apply(mutation) }
            snapshot = fresh
            runHabitAutoComplete()
            saveCache()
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
            status = "Sem conexão. Mudanças guardadas neste iPhone."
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
        showSettings = false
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
    }

    // MARK: calendário (só leitura; o iPhone não envia eventos à nuvem)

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
        let ids = Set(calendars.map(\.id)).subtracting(hiddenCalendars)
        let from = today.adding(days: -7).date(), to = today.adding(days: 28).date()
        let events = await calendar.events(calendarIDs: ids, from: from, to: to) ?? []
        guard current == eventsRead else { return }
        localEvents = events
        runHabitAutoComplete()
    }

    func setCalendar(_ id: String, visible: Bool) {
        if visible { hiddenCalendars.remove(id) } else { hiddenCalendars.insert(id) }
        readCalendar()
    }

    // MARK: ações

    func go(_ tab: AppTab) {
        self.tab = tab
        showBriefing = false
        trayOpen = false
        captureOpen = false
        openedMeeting = nil
        cancelDrag()
    }

    func create(_ result: QuickCapture.Result) {
        let task = result.task(today: today)
        guard !task.title.isEmpty, let mutation = Mutation.add(.tasks, task) else { return }
        perform([mutation])
        createdCount += 1
        let place = snapshot.project(task.projectID)?.name ?? "Caixa de entrada"
        toast = Toast(text: "Criada em \(place)",
                      undo: [.patch(.tasks, id: key(task.id), ["deleted_at": .date(Date())])])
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

    func remind(_ task: TaskItem, at date: Date) {
        patch(task.id, ["remind_at": .date(date)])
        toast = Toast(text: "Lembrete às " + Format.time(date))
    }

    /// Encaixa a tarefa num horário, com "Desfazer".
    func schedule(_ id: UUID, at date: Date) {
        guard let task = snapshot.task(id) else { return }
        let minutes = task.durationMin ?? AgendaItem.defaultTaskMinutes
        let previous: JSONObject = [
            "scheduled_at": task.scheduledAt.map { JSONValue.date($0) } ?? .null,
            "duration_min": task.durationMin.map { JSONValue.int($0) } ?? .null,
        ]
        patch(id, ["scheduled_at": .date(date), "duration_min": .int(minutes)])
        toast = Toast(text: "Encaixada às " + Format.time(date), undo: [.patch(.tasks, id: key(id), previous)])
    }

    /// Alternativa sem arrastar: primeiro buraco livre do dia.
    func scheduleNext(_ task: TaskItem, on day: Day) {
        // uma tarefa que já tinha horário (atrasada, por exemplo) é remarcada
        var free = task
        free.scheduledAt = nil
        let agenda = display.agenda(on: day).filter { $0.id != "task:" + task.id.uuidString }
        let found = Planner.suggest(tasks: [free], agenda: agenda, day: day, notBefore: now, limit: 1)
        if let first = found.first {
            schedule(task.id, at: first.start)
        } else {
            toast = Toast(text: "Sem horário livre entre 08h e 19h nesse dia.")
        }
    }

    func startNow(_ task: TaskItem) {
        let quarter = (now.timeIntervalSince1970 / 900).rounded(.down) * 900
        patch(task.id, ["scheduled_at": .date(Date(timeIntervalSince1970: quarter)), "duration_min": .int(30),
                        "status": .string("doing")])
    }

    func turnIntoTask(_ ref: String) {
        let local = UUID()
        perform([.taskFromBriefing(date: today, ref: ref, projectID: nil, localTaskID: local),
                 .patch(.tasks, id: key(local), ["pinned": .bool(true)])])
    }

    // MARK: arrasto

    var ruler: DayRuler {
        DayRuler(top: 150, bottom: Double(screen.height) - 170)
    }

    /// Faixa de baixo: soltar ali cancela.
    var dragCancels: Bool {
        guard let drag else { return false }
        return Double(drag.location.y) > ruler.bottom + 20
    }

    var dragDays: [Day] {
        let first = tab == .week ? max(weekDay, today) : today
        return (0..<5).map { first.adding(days: $0) }
    }

    func beginDrag(_ task: TaskItem, at point: CGPoint) {
        let day = tab == .week ? max(weekDay, today) : today
        drag = DragState(taskID: task.id, title: task.title,
                         minutes: task.durationMin ?? AgendaItem.defaultTaskMinutes,
                         colorName: snapshot.project(task.projectID)?.color, location: point, day: day)
    }

    func moveDrag(to point: CGPoint) {
        guard var state = drag else { return }
        state.location = point
        // fileira de dias no topo: passar o dedo troca o dia
        let days = dragDays
        if point.y > 70, Double(point.y) < ruler.top - 8, screen.width > 0 {
            let index = Int(point.x / (screen.width / CGFloat(days.count)))
            state.day = days[min(max(index, 0), days.count - 1)]
        }
        state.start = nil
        if Double(point.y) >= ruler.top - 8, Double(point.y) <= ruler.bottom + 20 {
            let free = ruler.free(display.agenda(on: state.day), dayStart: state.day.date())
            if let minute = ruler.snap(minute: ruler.minute(y: Double(point.y)), duration: state.minutes, free: free) {
                state.start = state.day.date(minute: minute)
            }
        }
        drag = state
    }

    func endDrag() {
        guard let state = drag else { return }
        drag = nil
        if let start = state.start { schedule(state.taskID, at: start) }
    }

    func cancelDrag() { drag = nil }
}
