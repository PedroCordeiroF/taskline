import Foundation

/// `[[…]]` que liga notas e tarefas, nos dois sentidos.
public enum Wikilink {
    /// Os nomes citados no texto. A marca `[[task:…]]` de item promovido fica de fora.
    public static func targets(_ text: String) -> [String] {
        var out: [String] = []
        var rest = Substring(text)
        while let open = rest.range(of: "[["), let close = rest[open.upperBound...].range(of: "]]") {
            var name = rest[open.upperBound..<close.lowerBound]
            // "[[ a [[nota]]": vale o último "[["
            if let inner = name.range(of: "[[", options: .backwards) { name = name[inner.upperBound...] }
            let value = String(name)
            if !value.hasPrefix("task:"), !value.contains("\n"), !out.contains(value) { out.append(value) }
            rest = rest[close.upperBound...]
        }
        return out
    }

    /// Chave de comparação: aceita `[[nota|apelido]]`, `[[nota#seção]]` e `[[pasta/nota.md]]`.
    public static func key(_ name: String) -> String? {
        var text = String(name.prefix { $0 != "|" && $0 != "#" })
        text = String(text.split(separator: "/").last ?? "").trimmingCharacters(in: .whitespaces)
        if text.lowercased().hasSuffix(".md") { text = String(text.dropLast(3)) }
        return text.isEmpty ? nil : StudioDoc.slug(text)
    }

    private static func path(_ id: String) -> String {
        "/" + (id.hasSuffix(".md") ? String(id.dropLast(3)) : id).lowercased()
    }

    /// A nota que `[[name]]` aponta.
    static func resolve(_ name: String, in index: [String: String]) -> String? {
        let bare = String(name.prefix { $0 != "|" && $0 != "#" }).trimmingCharacters(in: .whitespaces)
        if bare.contains("/"), let id = index[path(bare)] { return id }
        return key(name).flatMap { index[$0] }
    }

    /// Título e nome do arquivo de cada nota; o título tem prioridade.
    /// Modelos (`templates/`) só respondem pelo caminho: o nome deles não disputa com nota nem tarefa.
    static func index(_ docs: [StudioDoc]) -> [String: String] {
        var out: [String: String] = [:]
        for doc in docs {
            out[path(doc.id)] = doc.id
            if doc.folder == .templates { continue }
            out[StudioDoc.slug(doc.title)] = doc.id
            out[StudioDoc.slug(doc.stem)] = out[StudioDoc.slug(doc.stem)] ?? doc.id
        }
        return out
    }

    /// As notas da tarefa: as que ela cita na descrição ou no arquivo dela (`refs`)
    /// e a nota de onde ela saiu (`[[task:…]]` no checklist).
    public static func notes(of task: TaskItem, refs: [String], docs: [StudioDoc]) -> [StudioDoc] {
        LinkIndex(docs).notes(of: task, refs: refs).compactMap { id in docs.first { $0.id == id } }
    }

    /// Mais de uma nota responde por este nome.
    public static func isAmbiguous(_ title: String, docs: [StudioDoc]) -> Bool {
        let wanted = StudioDoc.slug(title)
        return docs.filter {
            $0.folder != .templates && (StudioDoc.slug($0.title) == wanted || StudioDoc.slug($0.stem) == wanted)
        }.count > 1
    }

    /// Como escrever o link para esta nota: pelo título quando ele leva a ela, senão pelo caminho.
    public static func link(to doc: StudioDoc, docs: [StudioDoc]) -> String {
        let plain = !doc.title.contains { "[]|#/".contains($0) }
        let found = resolve(doc.title, in: index(docs))
        return "[[" + (plain && found == doc.id && !isAmbiguous(doc.title, docs: docs) ? doc.title : String(doc.id.dropLast(doc.id.hasSuffix(".md") ? 3 : 0))) + "]]"
    }
}

/// Os nomes e os itens promovidos de todas as notas, lidos uma vez só.
/// Quem pergunta por várias tarefas usa o mesmo índice: montar um por tarefa travava a digitação.
public struct LinkIndex: Sendable {
    let names: [String: String]
    /// `[[task:slug]]` -> notas que têm o item, na ordem delas.
    let promoted: [String: [String]]

    public init(_ docs: [StudioDoc]) {
        names = Wikilink.index(docs)
        var promoted: [String: [String]] = [:]
        for doc in docs where doc.folder != .templates && doc.body.contains("[[task:") {
            for slug in Set(Markdown.taskLinks(doc.body).map(\.slug)) { promoted[slug, default: []].append(doc.id) }
        }
        self.promoted = promoted
    }

    /// Ids das notas da tarefa.
    public func notes(of task: TaskItem, refs: [String]) -> [String] {
        var ids: [String] = []
        for name in Wikilink.targets(task.description) + refs {
            if let id = Wikilink.resolve(name, in: names), !ids.contains(id) { ids.append(id) }
        }
        if let ref = task.externalRef, !ref.isEmpty {
            for id in promoted[ref] ?? [] where !ids.contains(id) { ids.append(id) }
        }
        return ids
    }
}

/// Que tarefas citam cada nota. Percorre todas uma vez; quem escreve consulta a cada tecla.
struct TaskLinkTable: Sendable {
    private let names: [String: String]
    private let promoted: [String: [String]]
    private let tasks: [TaskItem]
    private let refs: [UUID: [String]]
    private var byNote: [String: [Int]] = [:]
    private var byTitle: [String: [Int]] = [:]

    init(_ index: LinkIndex, tasks: [TaskItem], refs: [UUID: [String]]) {
        (names, promoted, self.tasks, self.refs) = (index.names, index.promoted, tasks, refs)
        for (position, task) in tasks.enumerated() where task.deletedAt == nil && task.archivedAt == nil {
            byTitle[StudioDoc.slug(task.title), default: []].append(position)
            for id in index.notes(of: task, refs: refs[task.id] ?? []) { byNote[id, default: []].append(position) }
        }
    }

    func isCurrent(_ index: LinkIndex, tasks: [TaskItem], refs: [UUID: [String]]) -> Bool {
        self.tasks == tasks && self.refs == refs && names == index.names && promoted == index.promoted
    }

    /// Na ordem das tarefas: as que citam a nota e as que a nota cita pelo título.
    func linked(note: String, named: Set<String>) -> [TaskItem] {
        var positions = Set(byNote[note] ?? [])
        for name in named { positions.formUnion(byTitle[name] ?? []) }
        return positions.sorted().map { tasks[$0] }
    }
}
