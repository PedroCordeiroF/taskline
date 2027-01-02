import AppKit
import SwiftUI
import TasklineCalendar
import TasklineCore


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
    let github = GitHubSync()
    /// Sugestões de hábito recusadas neste aparelho.
    @Published var habitDismissed = HabitDismissals.load() {
        didSet { HabitDismissals.save(habitDismissed) }
    }
    @Published var snapshot = Snapshot() { didSet { rebuildDisplay() } }
    @Published var inspected: UUID?
    /// Evento do Calendário com a ficha aberta (`event:<chave>`).
    @Published var openedMeeting: String?
    @Published var toast: Toast?
    @Published var isDemo = true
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
    @Published var calendarError: String?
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
    private let calendar = EventKitSource()
    /// Só a leitura de eventos mais recente vale.
    private var eventsRead = 0
    private let hotKeyCenter = HotKey()
    private var themeCombo = ShortcutAction.toggleScheme.standard
    private var shortcutWatch: NSObjectProtocol?
    private let capturePanel = CapturePanelController()
    private var timer: Timer?
    private var keyMonitor: Any?
    private var started = false

    private var store: FileStore { FileStore(studio.vault) }

    var today: Day { Day(date: now) }

    /// Com acesso ao Calendário, as reuniões vêm do próprio Mac (nada de detalhe sai do aparelho).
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
        isDemo = Library.startsInDemo(Vault(root: StudioModel.root(demo: false)))
        openLibrary()
        studio.onFilesChanged = { [weak self] in
            self?.readFiles()
            self?.github.changed()
        }
        github.onPulled = { [weak self] in self?.studio.reload() }
        github.onHeld = { [weak self] in self?.studio.message = $0 }
        registerHotKey()
        shortcutWatch = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, ShortcutMap.load().combo(.toggleScheme) != self.themeCombo else { return }
                self.registerHotKey()
            }
        }
        installKeyMonitor()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        Task {
            if !SmokeHarness.active {
                await Notifications.requestPermission()
                await setUpCalendar()
            }
            refresh()
            guard SmokeHarness.active else { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            var deferred = false
            if let ref = SmokeHarness.string("smokeTask") {
                inspected = snapshot.tasks.first { $0.externalRef == ref }?.id
                deferred = true
            }
            if SmokeHarness.string("smokeDest") == "changes" { go(.changes); deferred = true }
            if SmokeHarness.bool("smokeThemes") { studio.openThemeHud("", host: self); deferred = true }
            if SmokeHarness.bool("smokeCapture") { openCapture(); deferred = true }
            if deferred { SmokeHarness.markReady(after: 0.7) }
        }
    }

    private func tick() {
        let before = lastDay
        now = Date()
        lastDay = today
        readCalendar()
        // reler e redesenhar tudo a cada minuto travava o clique e a rolagem: só quando um arquivo mudou
        let mark = studio.vault.fingerprint()
        if today != before || mark != filesMark {
            filesMark = mark
            refresh()
        } else {
            runHabitAutoComplete()
            Task { await github.syncNow() }
        }
    }

    private var filesMark: Int?
    private var lastDay: Day?

    /// Abre a pasta (Demo ou a sua) e lê tudo dos arquivos.
    private func openLibrary() {
        // pasta nova: a marca da outra (Demo ou a sua) não vale aqui
        filesMark = nil
        studio.configure(demo: isDemo, today: today)
        do {
            snapshot = try Library.open(studio.vault, demo: isDemo, today: today)
            status = ""
        } catch {
            status = "Não consegui abrir os seus arquivos."
        }
        studio.reload()
        studio.sync(snapshot, demo: isDemo)
        runHabitAutoComplete()
        github.attach(root: isDemo ? nil : studio.vault.root)
    }

    private func readFiles() {
        snapshot = store.load()
    }

    func habitToast(_ text: String, undo: [Mutation]) {
        toast = Toast(text: text, undo: undo)
    }

    // MARK: mudanças e sincronização

    /// Vale na tela na hora e vai para os arquivos `.md`.
    func perform(_ mutations: [Mutation]) {
        let old = snapshot
        for mutation in mutations { snapshot.apply(mutation) }
        do {
            try store.commit(from: old, to: snapshot)
            status = ""
        } catch {
            status = "Não consegui salvar no arquivo."
        }
        studio.sync(snapshot, demo: isDemo)
        github.changed()
        Notifications.schedule(snapshot)
    }

    /// Relê os arquivos (podem ter mudado por fora).
    func refresh() {
        // o `reload` já relê as tarefas (`onFilesChanged`)
        studio.reload()
        runHabitAutoComplete()
        Notifications.schedule(snapshot)
        Task { await github.syncNow() }
    }

    // MARK: modo

    func useMyFiles() { switchLibrary(demo: false) }

    func useDemo() { switchLibrary(demo: true) }

    private func switchLibrary(demo: Bool) {
        Library.remember(demo: demo)
        isDemo = demo
        inspected = nil
        openLibrary()
    }

    // MARK: calendário

    private func setUpCalendar() async {
        calendarError = nil
        do {
            let granted = try await calendar.requestAccess()
            calendarDenied = !granted
        } catch {
            calendarDenied = true
            calendarError = "Não consegui pedir acesso ao calendário: \(error.localizedDescription)"
        }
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

    // MARK: ações

    func go(_ section: AeliraSection, agenda: AgendaTab? = nil) {
        studio.section = section
        if let agenda { studio.agendaTab = agenda }
        studio.paletteOpen = false
        inspected = nil
        openedMeeting = nil
    }

    /// Sempre a mesma janelinha, no topo e no centro da tela, com ou sem o app à frente.
    func openCapture() {
        capturePanel.show(model: self)
    }

    private func registerHotKey() {
        hotKeyCenter.register(hotKey) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.openCapture()
            }
        }
        // claro ↔ escuro vale no Mac inteiro
        themeCombo = ShortcutMap.load().combo(.toggleScheme)
        hotKeyCenter.registerThemeToggle(themeCombo) { [weak self] in
            Task { @MainActor in self?.toggleScheme() }
        }
    }

    // MARK: Estúdio

    var syncStatus: String { !status.isEmpty ? status : isDemo ? "Modo Demo: dados de exemplo." : "Salvo neste Mac." }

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

    func startNewTask() { openCapture() }

    /// N abre a captura, Esc fecha os Detalhes (no popup, mesmo digitando), Espaço abre/fecha.
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !self.studio.paletteOpen, !(NSApp.keyWindow is NSPanel), self.openedMeeting == nil,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            let popupOpen = self.inspected != nil && self.detailPresentation == .popup
            let editor = NSApp.keyWindow?.firstResponder as? NSTextView
            if event.keyCode == 53, popupOpen, editor?.hasMarkedText() != true {
                self.inspected = nil
                return nil
            }
            guard !(NSApp.keyWindow?.firstResponder is NSText), !popupOpen else { return event }
            if event.charactersIgnoringModifiers?.lowercased() == "n" {
                self.openCapture()
                return nil
            }
            // 1–4: visões da Agenda; 5: Hábitos
            if self.studio.section == .agenda || self.studio.section == .habits {
                let key = event.charactersIgnoringModifiers ?? ""
                if let index = ["1", "2", "3", "4"].firstIndex(of: key) {
                    self.studio.section = .agenda
                    self.studio.agendaTab = AgendaTab.allCases[index]
                    return nil
                }
                if key == "5" {
                    self.studio.showHabits()
                    return nil
                }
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
        if done, let next = snapshot.nextOccurrence(of: task, today: today), let add = Mutation.add(.tasks, next) {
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
