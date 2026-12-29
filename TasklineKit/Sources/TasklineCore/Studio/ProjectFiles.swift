import Foundation

/// Um projeto como o Estúdio o vê: a pasta `projects/<slug>/` e o `_project.md` dela (ADR-15).
/// O Início, a barra lateral, o Mapa e a busca leem esta mesma lista.
public struct StudioProject: Identifiable, Equatable, Sendable {
    public var id: UUID { project.id }
    /// Caminho da pasta, `projects/<slug>`.
    public var folder: String
    public var project: Project
    /// Falso quando é só uma pasta, ainda sem `_project.md`.
    public var hasFile: Bool
}

public enum ProjectFile {
    public static let name = "_project.md"

    public static func path(_ folder: String) -> String { folder + "/" + name }

    static func value(_ meta: Frontmatter, _ key: String) -> String? {
        guard let text = meta.text(key), text != "null", text != "~" else { return nil }
        return text
    }

    public static func project(_ source: String?, folder: String) -> Project {
        let (meta, _) = Frontmatter.parse(source ?? "")
        let leaf = String(folder.split(separator: "/").last ?? "")
        var out = Project(id: value(meta, "id").flatMap(UUID.init(uuidString:)) ?? stableID(folder),
                          name: value(meta, "name") ?? leaf,
                          status: value(meta, "status").flatMap(ProjectStatus.init(rawValue:)) ?? .doing,
                          color: value(meta, "color") ?? "slate",
                          tags: meta.list("tags"))
        out.startDate = value(meta, "start_date").map { Day($0) }
        out.dueDate = value(meta, "due_date").map { Day($0) }
        out.endDate = value(meta, "end_date").map { Day($0) }
        out.archivedAt = value(meta, "archived_at").flatMap(TLJSON.date(from:))
        return out
    }

    /// Mesmo id sempre para a mesma pasta sem `id`.
    static func stableID(_ folder: String) -> UUID {
        var hash: (UInt64, UInt64) = (0xcbf29ce484222325, 0x84222325cbf29ce4)
        for byte in folder.utf8 {
            hash.0 = (hash.0 ^ UInt64(byte)) &* 0x100000001b3
            hash.1 = (hash.1 ^ UInt64(byte)) &* 0x100000001b5
        }
        let hex = String(format: "%016llx%016llx", hash.0, hash.1)
        let parts = [hex.prefix(8), hex.dropFirst(8).prefix(4), hex.dropFirst(12).prefix(4),
                     hex.dropFirst(16).prefix(4), hex.dropFirst(20)]
        return UUID(uuidString: parts.joined(separator: "-")) ?? UUID()
    }

    static func yaml(_ text: String?) -> String {
        guard let text else { return "null" }
        let clean = text.replacingOccurrences(of: "\n", with: " ")
        return "\"" + clean.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Campos do cabeçalho que vêm do projeto, na ordem do vault exportado.
    static func fields(_ p: Project) -> [(String, String)] {
        [("name", yaml(p.name)), ("status", yaml(p.status.rawValue)), ("color", yaml(p.color)),
         ("tags", "[" + p.tags.map { yaml($0) }.joined(separator: ", ") + "]"),
         ("start_date", yaml(p.startDate?.value)), ("due_date", yaml(p.dueDate?.value)),
         ("end_date", yaml(p.endDate?.value)), ("archived_at", yaml(p.archivedAt.map(TLJSON.string(from:))))]
    }

    public static func render(_ p: Project, slug: String) -> String {
        var lines = ["---", "type: project", "id: " + yaml(p.id.uuidString.lowercased())]
        lines += fields(p).map { $0.0 + ": " + $0.1 }
        lines.insert("slug: " + yaml(slug), at: 4)
        return (lines + ["---", "", "# " + p.name, ""]).joined(separator: "\n")
    }

    /// Troca só as linhas pedidas do cabeçalho; o resto do arquivo fica como estava.
    static func replacing(_ source: String, _ changes: [(String, String)]) -> String {
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.first == "---", var end = lines.dropFirst().firstIndex(of: "---") else { return source }
        for (key, value) in changes {
            if let i = lines[1..<end].firstIndex(where: { $0.hasPrefix(key + ":") }) {
                lines[i] = key + ": " + value
                // lista escrita em várias linhas
                while i + 1 < end, lines[i + 1].trimmingCharacters(in: .whitespaces).hasPrefix("- ") {
                    lines.remove(at: i + 1)
                    end -= 1
                }
            } else {
                lines.insert(key + ": " + value, at: end)
                end += 1
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension Vault {
    /// Cada pasta direta de `projects/` é um projeto, em ordem de nome.
    public func projects() -> [StudioProject] {
        directories().filter { $0.hasPrefix("projects/") && $0.split(separator: "/").count == 2 }.map { folder in
            let text = source(ProjectFile.path(folder))
            return StudioProject(folder: folder, project: ProjectFile.project(text, folder: folder), hasFile: text != nil)
        }.sorted {
            let a = StudioDoc.slug($0.project.name), b = StudioDoc.slug($1.project.name)
            return a == b ? $0.folder < $1.folder : a < b
        }
    }

    private var mirrorFile: URL { root.appendingPathComponent(".aelira/projects-mirror.json") }

    /// Copia os projetos do banco (ou do Demo) para os `_project.md`, sem apagar nada.
    /// Só grava o que mudou no banco desde a última cópia, então o que veio do arquivo vale.
    /// Pasta que a pessoa excluiu não volta. Devolve verdadeiro se gravou algum arquivo.
    @discardableResult
    public func mirror(_ incoming: [Project]) throws -> Bool {
        let saved = (try? Data(contentsOf: mirrorFile))
            .flatMap { try? TLJSON.decoder.decode([String: Project].self, from: $0) } ?? [:]
        var record = saved, wrote = false
        var existing = projects()
        let incomingIDs = Set(incoming.map(\.id))
        for p in incoming.sorted(by: { $0.name < $1.name }) {
            let key = p.id.uuidString.lowercased(), slug = StudioDoc.slug(p.name)
            let previous = record[key]
            record[key] = p
            if let found = existing.first(where: { $0.hasFile && $0.id == p.id }) {
                guard let previous, previous != p, let text = source(ProjectFile.path(found.folder)) else { continue }
                let old = Dictionary(uniqueKeysWithValues: ProjectFile.fields(previous))
                let changes = ProjectFile.fields(p).filter { old[$0.0] != $0.1 }
                guard !changes.isEmpty else { continue }
                try write(ProjectFile.path(found.folder), ProjectFile.replacing(text, changes))
                wrote = true
            } else if let found = existing.first(where: {
                (StudioDoc.slug(String($0.folder.dropFirst("projects/".count))) == slug || StudioDoc.slug($0.project.name) == slug)
                    && !($0.hasFile && incomingIDs.contains($0.id))
            }) {
                let path = ProjectFile.path(found.folder)
                // mesmo projeto com outro id (ex.: Demo recriado): religa só o id
                let text = source(path).map { ProjectFile.replacing($0, [("id", ProjectFile.yaml(key))]) }
                    ?? ProjectFile.render(p, slug: String(found.folder.dropFirst("projects/".count)))
                try write(path, text)
                wrote = true
                existing = projects()
            } else if previous == nil {
                var folder = "projects/" + slug, n = 2
                while existing.contains(where: { $0.folder == folder }) {
                    folder = "projects/\(slug)-\(n)"
                    n += 1
                }
                try write(ProjectFile.path(folder), ProjectFile.render(p, slug: String(folder.dropFirst("projects/".count))))
                wrote = true
                existing = projects()
            }
        }
        if record != saved {
            try FileManager.default.createDirectory(at: mirrorFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try TLJSON.encoder.encode(record).write(to: mirrorFile, options: .atomic)
        }
        return wrote
    }

    /// Projeto novo criado pela barra lateral: pasta com nome de arquivo seguro e `_project.md`.
    public func newProject(name: String) throws -> String {
        guard let clean = Self.folderName(name) else { throw VaultError.badPath }
        let slug = StudioDoc.slug(clean)
        guard !projects().contains(where: { StudioDoc.slug($0.project.name) == slug || $0.folder == "projects/" + slug })
        else { throw VaultError.conflict }
        let folder = try newFolder(in: "projects", name: slug)
        try write(ProjectFile.path(folder), ProjectFile.render(Project(name: clean, status: .new, color: "slate"), slug: slug))
        return folder
    }

    /// Renomear um projeto muda o `name`; a pasta (slug) fica, porque as tarefas apontam para ela.
    public func renameProject(_ folder: String, to name: String) throws {
        guard let clean = Self.folderName(name) else { throw VaultError.badPath }
        guard !projects().contains(where: { $0.folder != folder && StudioDoc.slug($0.project.name) == StudioDoc.slug(clean) })
        else { throw VaultError.conflict }
        let path = ProjectFile.path(folder)
        let text = source(path) ?? ProjectFile.render(ProjectFile.project(nil, folder: folder),
                                                      slug: String(folder.dropFirst("projects/".count)))
        try write(path, ProjectFile.replacing(text, [("name", ProjectFile.yaml(clean))]), keepEvery: 0)
    }
}
