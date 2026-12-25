import AppKit
import SwiftUI
import TasklineCalendar
import TasklineCore

enum Screen: String { case today, week, list, metrics }
enum ListTab: String, CaseIterable { case open = "Abertas", proposals = "Propostas", archive = "Arquivo" }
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
final class AppModel: ObservableObject {
    @Published var snapshot = Snapshot()
    @Published var screen: Screen = .today
    @Published var listTab: ListTab = .open
    @Published var showBriefing = false
    @Published var inspected: UUID?
    @Published var capture: CaptureOrigin?
    @Published var toast: Toast?
    @Published var isDemo = true
    @Published var needsLogin = false
    @Published var status = ""
    @Published var now = Date()
    @Published var localEvents: [LocalEvent] = []
    @Published var calendars: [CalendarInfo] = []
    @Published var calendarDenied = false
    @Published var livingCards = UserDefaults.standard.object(forKey: "livingCards") as? Bool ?? true {
        didSet { UserDefaults.standard.set(livingCards, forKey: "livingCards") }
    }
    @Published var theme = ThemeChoice(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .system {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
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
    private let hotKeyCenter = HotKey()
    private let capturePanel = CapturePanelController()
    private var chain: Task<Void, Never>?
    private var reloadTask: Task<Void, Never>?
    private var timer: Timer?
    private var keyMonitor: Any?
    private var started = false

    private var configFile: URL { folder.appendingPathComponent("config.json") }
    private var cacheFile: URL { folder.appendingPathComponent(isDemo ? "demo.json" : "cache.json") }

    var today: Day { Day(date: now) }

    /// Com acesso ao Calendário, as reuniões vêm do próprio Mac (nada de detalhe vai à nuvem).
    var display: Snapshot {
        var copy = snapshot
        if !localEvents.isEmpty {
            copy.events = localEvents.map {
                CalendarEvent(eventKey: $0.key, title: $0.title, startsAt: $0.start, endsAt: $0.end, allDay: $0.allDay)
            }
        }
        return copy
    }

    func localEvent(for item: AgendaItem) -> LocalEvent? {
        localEvents.first { "event:" + $0.key == item.id }
    }

    // MARK: início

    func start() {
        if started { return }
        started = true
        if let config = SupabaseConfig.load(from: configFile) {
            client = SupabaseClient(config: config, storage: KeychainSessionStorage())
            isDemo = false
        }
        loadCache()
        registerHotKey()
        installKeyMonitor()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        Task {
            await Notifications.requestPermission()
            await setUpCalendar()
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
    }

    private func saveCache() {
        if let data = try? TLJSON.encoder.encode(snapshot) { PrivateFile.write(data, to: cacheFile) }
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
        case .unauthorized?: needsLogin = true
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
            for mutation in await engine.pending { fresh.apply(mutation) }
            snapshot = fresh
            saveCache()
            needsLogin = false
            status = ""
            Notifications.schedule(snapshot)
        } catch SendError.unauthorized {
            needsLogin = true
        } catch SendError.rejected(let message) {
            status = "Erro do servidor: " + message
        } catch {
            status = "Sem conexão. Mudanças guardadas neste Mac."
        }
    }

    // MARK: conexão

    /// Devolve a mensagem de erro, ou nil quando conectou.
    func connect(url: String, key: String, email: String, password: String) async -> String? {
        guard let config = SupabaseConfig(url: url, key: key) else {
            return "Confira o endereço (https) e use a chave publicável, nunca a secreta."
        }
        let candidate = SupabaseClient(config: config, storage: KeychainSessionStorage())
        do {
            try await candidate.signIn(email: email, password: password)
        } catch SendError.unauthorized {
            return "E-mail ou senha não aceitos."
        } catch {
            return "Não consegui falar com o servidor."
        }
        config.save(to: configFile)
        client = candidate
        isDemo = false
        needsLogin = false
        loadCache()
        refresh()
        return nil
    }

    func useDemo() {
        let old = client
        client = nil
        Task {
            await old?.signOut()
            await engine.clear()
        }
        try? FileManager.default.removeItem(at: configFile)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("cache.json"))
        isDemo = true
        needsLogin = false
        status = ""
        inspected = nil
        loadCache()
    }

    // MARK: calendário

    private func setUpCalendar() async {
        let granted = (try? await calendar.requestAccess()) ?? false
        calendarDenied = !granted
        calendars = calendar.calendars()
        readCalendar()
    }

    func readCalendar() {
        let ids = Set(snapshot.calendarPrefs.map(\.calendarKey))
        let from = today.adding(days: -7).date(), to = today.adding(days: 21).date()
        localEvents = calendar.events(calendarIDs: ids, from: from, to: to) ?? []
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
        guard let events = calendar.events(calendarIDs: Set(modes.keys), from: from, to: to) else { return }
        try? await client.replaceCalendarWindow(from: from, to: to, events: CalendarMirror.events(from: events, modes: modes))
    }

    // MARK: ações

    func go(_ screen: Screen) {
        self.screen = screen
        showBriefing = false
        inspected = nil
    }

    func openCapture(_ origin: CaptureOrigin) {
        capture = origin
    }

    private func registerHotKey() {
        hotKeyCenter.register(hotKey) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.capturePanel.show(model: self)
            }
        }
    }

    /// N abre a captura, Esc fecha o inspetor, Espaço abre/fecha. Nunca enquanto se digita.
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !(NSApp.keyWindow?.firstResponder is NSText), !(NSApp.keyWindow is NSPanel),
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            if event.charactersIgnoringModifiers?.lowercased() == "n" {
                self.openCapture(.center)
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
