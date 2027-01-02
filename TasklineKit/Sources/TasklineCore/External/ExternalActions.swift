import Foundation

/// O que Atalhos e Siri fazem sem passar pela tela. Escreve nos mesmos arquivos que o app.
/// Quem chama só usa na pasta da pessoa, nunca no Demo.
@MainActor
public struct ExternalActions {
    public let vault: Vault
    public let now: Date
    public var today: Day { Day(date: now) }
    private var store: FileStore { FileStore(vault) }

    public init(vault: Vault, now: Date = Date()) {
        self.vault = vault
        self.now = now
    }

    public enum Failure: Error, Equatable, LocalizedError {
        case empty, noHabit, noNote, futureDay
        public var errorDescription: String? {
            switch self {
            case .empty: return "Não há nada para guardar."
            case .noHabit: return "Esse hábito não existe mais."
            case .noNote: return "Não achei essa nota."
            case .futureDay: return "Esse dia ainda não chegou."
            }
        }
    }

    /// Captura rápida: tarefa (padrão) ou nota. Sem projeto, a nota fica em Minha área, que é privada.
    @discardableResult
    public func capture(_ text: String, asNote: Bool = false) throws -> String {
        let old = store.load()
        let result = QuickCapture.parse(text, today: today, projects: old.projects)
        guard !result.title.isEmpty else { throw Failure.empty }
        let project = old.project(result.projectID)?.name
        if asNote {
            let folder = vault.projects().first { $0.project.id == result.projectID }?.folder ?? "human"
            let stem = StudioDoc.slug(result.title).isEmpty ? "nota" : StudioDoc.slug(result.title)
            var path = "\(folder)/\(stem).md", n = 2
            while vault.source(path) != nil {
                path = "\(folder)/\(stem)-\(n).md"
                n += 1
            }
            var meta = Frontmatter()
            meta["type"] = .text("note")
            meta["title"] = .text(result.title)
            try vault.write(StudioDoc(id: path, meta: meta, body: "# \(result.title)\n"), now: now)
        } else {
            guard let mutation = Mutation.add(.tasks, result.task(today: today, now: now)) else { throw Failure.empty }
            var new = old
            new.apply(mutation, now: now)
            try store.commit(from: old, to: new, now: now)
        }
        return (asNote ? "Nota criada" : "Tarefa criada") + (project.map { " em " + $0 } ?? "")
    }

    public func habits() -> [Habit] { store.load().habitData?.active ?? [] }

    /// Marca o hábito de hoje ou de um dia que já passou. Nunca desmarca: repetir o atalho não desfaz nada.
    public func checkIn(_ id: UUID, on day: Day? = nil) throws -> String {
        let host = HeadlessHabitHost(store: store, now: now)
        guard let data = host.snapshot.habitData, let habit = data.habit(id) else { throw Failure.noHabit }
        let day = day ?? today
        guard day <= today else { throw Failure.futureDay }
        let when = day == today ? "hoje" : "em " + HabitData.shortDay(day)
        if data.isDone(habit, day) { return "\(habit.name) já estava feito \(when)." }
        if day != today, !data.isDue(habit, day) { return "\(habit.name) não estava previsto \(when)." }
        host.tapHabit(habit, on: day)
        if let error = host.error { throw error }
        return host.message
    }

    /// Guarda a imagem na nota escolhida (pelo título) ou no Diário de hoje. Nota privada usa `human/assets/`.
    @discardableResult
    public func addImage(_ data: Data, ext: String, note title: String? = nil, text: String? = nil) throws -> String {
        guard !data.isEmpty else { throw Failure.empty }
        let path: String
        if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            guard let found = vault.docs().first(where: { $0.title.caseInsensitiveCompare(title) == .orderedSame })
            else { throw Failure.noNote }
            path = found.id
        } else {
            path = try vault.ensureDaily(today: today, now: now)
        }
        guard var doc = vault.read(path) else { throw Failure.noNote }
        let folder = NoteAssets.folder(isPrivate: doc.isPrivate)
        let name = NoteAssets.fileName(now: now, ext: ext)
        let stem = (name as NSString).deletingPathExtension
        var file = "\(folder)/\(name)", n = 2
        while vault.exists(file) {
            file = "\(folder)/\(stem)-\(n).\(ext)"
            n += 1
        }
        try vault.put(data, file, secret: doc.isPrivate)
        if !doc.body.isEmpty, !doc.body.hasSuffix("\n") { doc.body += "\n" }
        doc.body += "\n![](\(NoteAssets.link(to: file, from: path, isPrivate: doc.isPrivate)))\n"
        if let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            doc.body += "\n" + text.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n") + "\n"
        }
        try vault.write(doc, now: now)
        return "Imagem guardada em " + doc.title
    }
}

/// Os Hábitos sem tela: mesma regra de marcar que o app usa.
@MainActor
private final class HeadlessHabitHost: HabitHost {
    let store: FileStore
    let now: Date
    var snapshot: Snapshot
    var message = ""
    var error: Error?
    var habitDismissed = HabitDismissals.load() {
        didSet { HabitDismissals.save(habitDismissed) }
    }
    var display: Snapshot { snapshot }
    var today: Day { Day(date: now) }
    var localEvents: [LocalEvent] { [] }

    init(store: FileStore, now: Date) {
        self.store = store
        self.now = now
        snapshot = store.load()
    }

    func perform(_ mutations: [Mutation]) {
        let old = snapshot
        for mutation in mutations { snapshot.apply(mutation) }
        do { try store.commit(from: old, to: snapshot, now: now) } catch { self.error = error }
    }

    func habitToast(_ text: String, undo: [Mutation]) { message = text }
}

extension Vault {
    /// Nota do dia em Minha área; cria pelo modelo se ainda não existir.
    public func ensureDaily(today: Day, habits: [String] = [], agenda: [String] = [], now: Date = Date()) throws -> String {
        let path = "human/diario/\(today.value).md"
        guard source(path) == nil else { return path }
        var meta = Frontmatter()
        meta["type"] = .text("note")
        meta["title"] = .text("Diário \(today.value)")
        meta["tags"] = .list(["diário"])
        var body = read("templates/diario.md")?.body.replacingOccurrences(of: "{{data}}", with: today.value)
            ?? "# Diário de \(today.value)\n"
        if !habits.isEmpty { body += "\n## Hábitos de hoje\n\n" + habits.map { "- [ ] \($0)" }.joined(separator: "\n") + "\n" }
        if !agenda.isEmpty { body += "\n## Agenda do dia\n\n" + agenda.map { "- \($0)" }.joined(separator: "\n") + "\n" }
        try write(StudioDoc(id: path, meta: meta, body: body), now: now)
        return path
    }
}
