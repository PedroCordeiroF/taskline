import Foundation

/// Os arquivos do vault são a fonte da verdade. A tela trabalha com um `Snapshot` em memória;
/// cada mudança grava só os arquivos que mudaram, e só as linhas que mudaram.
public struct FileStore: Sendable {
    public let vault: Vault
    public init(_ vault: Vault) { self.vault = vault }

    /// Vai para o repositório.
    public static let dataPath = ".aelira/data.json"
    /// Fica só no aparelho (chaves de calendário e eventos de exemplo).
    public static let devicePath = ".aelira/device.json"

    /// Texto das revisões do dia: é da pessoa, fica só no aparelho.
    static let notesPath = ".aelira/reviews.json"

    private struct Shared: Codable {
        var reviews: [DayReview] = []
        var briefings: [DailyBriefing] = []
        var proposals: [AgentProposal] = []
    }

    private struct Device: Codable {
        var events: [CalendarEvent] = []
        var eventPrefs: [EventPrefs] = []
        var calendarPrefs: [CalendarPref] = []
    }

    private func names(_ folder: String) -> [String] {
        vault.files(in: folder, deep: false).filter { $0.hasSuffix(".md") }
    }

    private func json<T: Decodable>(_ type: T.Type, _ path: String) -> T? {
        vault.source(path).flatMap { try? TLJSON.decoder.decode(T.self, from: Data($0.utf8)) }
    }

    private func taskFiles(_ projects: [StudioProject]) -> [(path: String, parsed: TaskFile.Parsed)] {
        names("tasks").compactMap { path in
            vault.source(path).flatMap { TaskFile.parse($0, projects: projects) }.map { (path, $0) }
        }
    }

    public var hasTasks: Bool { !names("tasks").isEmpty }

    // MARK: ler

    public func load() -> Snapshot {
        var s = Snapshot()
        let projects = vault.projects()
        s.projects = projects.map(\.project)
        var seen = Set<UUID>()
        var parsed = taskFiles(projects).map(\.parsed).filter { seen.insert($0.task.id).inserted }
        parsed.sort {
            ($0.task.position, $0.task.createdAt ?? .distantPast, $0.task.title)
                < ($1.task.position, $1.task.createdAt ?? .distantPast, $1.task.title)
        }
        s.tasks = parsed.map(\.task)
        s.checklist = parsed.flatMap(\.checklist)
        s.attachments = parsed.flatMap(\.links)

        let habits = names("habits").compactMap { vault.source($0).flatMap(HabitFile.parse) }
        let logs = names("habits/log").flatMap { vault.source($0).map(HabitFile.parseLogs) ?? [] }
        s.habitData = HabitData(habits: habits, logs: logs)

        let shared = json(Shared.self, Self.dataPath) ?? Shared()
        (s.reviews, s.briefings, s.proposals) = (shared.reviews, shared.briefings, shared.proposals)
        let notes = json([String: String].self, Self.notesPath) ?? [:]
        for i in s.reviews.indices where s.reviews[i].note.isEmpty {
            s.reviews[i].note = notes[s.reviews[i].date.value] ?? ""
        }
        let device = json(Device.self, Self.devicePath) ?? Device()
        (s.events, s.eventPrefs, s.calendarPrefs) = (device.events, device.eventPrefs, device.calendarPrefs)
        return s
    }

    // MARK: gravar

    private func write(_ path: String, _ text: String, now: Date) throws {
        if vault.source(path) != text { try vault.write(path, text, now: now) }
    }

    /// Aplica no cabeçalho só o que mudou. Chave que não existe e ficou vazia não é criada.
    private func changed(_ source: String, from old: [(String, String)], to new: [(String, String)]) -> String {
        let before = Dictionary(uniqueKeysWithValues: old)
        let (meta, _) = Frontmatter.parse(source)
        let changes = new.filter { before[$0.0] != $0.1 && ($0.1 != "null" || meta[$0.0] != nil) }
        return changes.isEmpty ? source : ProjectFile.replacing(source, changes)
    }

    public func commit(from old: Snapshot, to new: Snapshot, now: Date = Date()) throws {
        try commitProjects(old, new, now: now)
        try commitTasks(old, new, now: now)
        try commitHabits(old, new, now: now)
        if old.reviews != new.reviews || old.briefings != new.briefings || old.proposals != new.proposals {
            // texto que existia e foi apagado agora: sai também do arquivo local, senão volta ao recarregar
            let blank = Set(new.reviews.filter { $0.note.isEmpty }.map(\.date.value))
            let cleared = Set(old.reviews.filter { !$0.note.isEmpty }.map(\.date.value)).intersection(blank)
            try saveShared(Shared(reviews: new.reviews, briefings: new.briefings, proposals: new.proposals),
                           cleared: cleared, now: now)
        }
        if old.events != new.events || old.eventPrefs != new.eventPrefs || old.calendarPrefs != new.calendarPrefs {
            try writeJSON(Self.devicePath, Device(events: new.events, eventPrefs: new.eventPrefs,
                                                  calendarPrefs: new.calendarPrefs), now: now)
        }
    }

    /// O arquivo que vai para o repositório nunca leva o texto das revisões.
    private func saveShared(_ value: Shared, cleared: Set<String> = [], now: Date) throws {
        var value = value
        var notes = json([String: String].self, Self.notesPath) ?? [:]
        let before = notes
        for day in cleared { notes[day] = nil }
        for i in value.reviews.indices {
            let day = value.reviews[i].date.value
            if value.reviews[i].note.isEmpty { continue }
            notes[day] = value.reviews[i].note
            value.reviews[i].note = ""
        }
        if notes != before { try writeJSON(Self.notesPath, notes, now: now) }
        try writeJSON(Self.dataPath, value, now: now)
    }

    /// Tira do arquivo compartilhado o texto que versões anteriores gravaram ali.
    func separateReviewNotes(now: Date = Date()) throws {
        guard let shared = json(Shared.self, Self.dataPath), shared.reviews.contains(where: { !$0.note.isEmpty })
        else { return }
        try saveShared(shared, now: now)
    }

    private func writeJSON<T: Encodable>(_ path: String, _ value: T, now: Date) throws {
        let data = try TLJSON.encoder.encode(value)
        try write(path, String(decoding: data, as: UTF8.self), now: now)
    }

    private func commitProjects(_ old: Snapshot, _ new: Snapshot, now: Date) throws {
        let before = Dictionary(old.projects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for p in new.projects where before[p.id] != p {
            let existing = vault.projects()
            let slug = StudioDoc.slug(p.name)
            let found = existing.first { $0.id == p.id }
                ?? existing.first {
                    !$0.hasFile && (StudioDoc.slug(String($0.folder.dropFirst("projects/".count))) == slug)
                }
            if let found, found.hasFile, let text = vault.source(ProjectFile.path(found.folder)) {
                let previous = before[p.id] ?? found.project
                try write(ProjectFile.path(found.folder),
                          changed(text, from: ProjectFile.fields(previous), to: ProjectFile.fields(p)), now: now)
            } else {
                var folder = found?.folder ?? "projects/" + slug, n = 2
                while found == nil, existing.contains(where: { $0.folder == folder }) {
                    folder = "projects/\(slug)-\(n)"
                    n += 1
                }
                try write(ProjectFile.path(folder),
                          ProjectFile.render(p, slug: String(folder.dropFirst("projects/".count))), now: now)
            }
        }
    }

    private func commitTasks(_ old: Snapshot, _ new: Snapshot, now: Date) throws {
        let before = Dictionary(old.tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let oldChecks = Dictionary(grouping: old.checklist, by: \.taskID)
        let newChecks = Dictionary(grouping: new.checklist, by: \.taskID)
        let oldLinks = Dictionary(grouping: old.attachments, by: \.taskID)
        let newLinks = Dictionary(grouping: new.attachments, by: \.taskID)
        func ordered(_ list: [ChecklistItem]?) -> [ChecklistItem] {
            (list ?? []).sorted { ($0.position, $0.title) < ($1.position, $1.title) }
        }
        let dirty = new.tasks.filter {
            before[$0.id] != $0 || oldChecks[$0.id] != newChecks[$0.id] || oldLinks[$0.id] != newLinks[$0.id]
        }
        guard !dirty.isEmpty else { return }
        let projects = vault.projects()
        var index: [UUID: String]?
        for task in dirty {
            var path = TaskFile.path(task.id)
            if vault.source(path) == nil {
                // arquivo com outro nome (criado à mão): acha pelo id
                if index == nil {
                    index = Dictionary(taskFiles(projects).map { ($0.parsed.task.id, $0.path) },
                                       uniquingKeysWith: { a, _ in a })
                }
                path = index?[task.id] ?? path
            }
            let checks = ordered(newChecks[task.id]), links = newLinks[task.id] ?? []
            guard let source = vault.source(path), let disk = TaskFile.parse(source, projects: projects) else {
                try write(path, TaskFile.render(task, checklist: checks, links: links, projects: projects), now: now)
                continue
            }
            let previous = before[task.id] ?? disk.task
            var text = changed(source, from: TaskFile.fields(previous, projects: projects),
                               to: TaskFile.fields(task, projects: projects))
            let was = TaskFile.body(previous, checklist: ordered(oldChecks[task.id] ?? disk.checklist),
                                    links: oldLinks[task.id] ?? disk.links)
            let body = TaskFile.body(task, checklist: checks, links: links)
            if was != body { text = TaskFile.replacingBody(text, with: body) }
            if text != source, Frontmatter.parse(text).0["updated_at"] != nil {
                text = ProjectFile.replacing(text, [("updated_at", ProjectFile.yaml(TLJSON.string(from: now)))])
            }
            try write(path, text, now: now)
        }
    }

    private func commitHabits(_ old: Snapshot, _ new: Snapshot, now: Date) throws {
        let oldData = old.habitData ?? HabitData(), data = new.habitData ?? HabitData()
        let before = Dictionary(oldData.habits.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for habit in data.habits where before[habit.id] != habit {
            let path = HabitFile.path(habit.id)
            if let source = vault.source(path), let disk = HabitFile.parse(source) {
                try write(path, changed(source, from: HabitFile.fields(before[habit.id] ?? disk),
                                        to: HabitFile.fields(habit)), now: now)
            } else {
                try write(path, HabitFile.render(habit), now: now)
            }
        }
        func key(_ log: HabitLog) -> String { log.habitID.uuidString + "|" + log.date.value }
        let was = Dictionary(oldData.logs.map { (key($0), $0) }, uniquingKeysWith: { _, b in b })
        let dirty = data.logs.filter { was[key($0)] != $0 }
        for (month, logs) in Dictionary(grouping: dirty, by: { HabitFile.month($0.date) }) {
            let path = HabitFile.logPath(month)
            var disk = Dictionary((vault.source(path).map(HabitFile.parseLogs) ?? []).map { (key($0), $0) },
                                  uniquingKeysWith: { _, b in b })
            for log in logs { disk[key(log)] = log }
            try write(path, HabitFile.renderLogs(Array(disk.values), month: month), now: now)
        }
    }

    // MARK: trazer dados de uma versão antiga

    /// Grava o que está em `other` e ainda não existe em arquivo. Nunca sobrescreve.
    @discardableResult
    public func addMissing(_ other: Snapshot, now: Date = Date()) throws -> Int {
        let old = load()
        var new = old
        var added = 0
        func add<T>(_ list: inout [T], _ more: [T], _ same: (T, T) -> Bool) {
            for item in more where !list.contains(where: { same($0, item) }) {
                list.append(item)
                added += 1
            }
        }
        add(&new.projects, other.projects) {
            $0.id == $1.id || StudioDoc.slug($0.name) == StudioDoc.slug($1.name)
        }
        // tarefa que já tem arquivo mantém o checklist e os links do arquivo
        let known = Set(old.tasks.map(\.id))
        add(&new.tasks, other.tasks) { $0.id == $1.id }
        new.checklist += other.checklist.filter { !known.contains($0.taskID) }
        new.attachments += other.attachments.filter { !known.contains($0.taskID) }
        var data = new.habitData ?? HabitData()
        add(&data.habits, other.habitData?.habits ?? []) { $0.id == $1.id }
        add(&data.logs, other.habitData?.logs ?? []) { $0.habitID == $1.habitID && $0.date == $1.date }
        new.habitData = data
        add(&new.reviews, other.reviews) { $0.date == $1.date }
        add(&new.briefings, other.briefings) { $0.date == $1.date }
        add(&new.proposals, other.proposals) { $0.id == $1.id }
        add(&new.events, other.events) { $0.eventKey == $1.eventKey }
        add(&new.eventPrefs, other.eventPrefs) { $0.eventKey == $1.eventKey }
        add(&new.calendarPrefs, other.calendarPrefs) { $0.calendarKey == $1.calendarKey }
        try commit(from: old, to: new, now: now)
        return added
    }
}
