import Foundation

/// De quem é cada arquivo. É a única regra de privacidade do app: a área humana não sai do aparelho
/// nem vai para agentes.
public enum Area: Equatable, Sendable {
    case agentes, humana

    public static func isPrivate(_ meta: Frontmatter) -> Bool {
        meta.text("visibility")?.trimmingCharacters(in: .whitespaces).lowercased() == "private"
    }

    /// Pelo caminho e pelo cabeçalho. Projeto privado e imagens de nota privada precisam de `AreaMap`.
    public static func of(path: String, meta: Frontmatter? = nil) -> Area {
        if path.split(separator: "/").first?.lowercased() == StudioFolder.mine.rawValue { return .humana }
        return meta.map(isPrivate) == true ? .humana : .agentes
    }
}

/// A regra completa para uma pasta: inclui projetos privados e o que as notas privadas usam.
public struct AreaMap: Sendable {
    /// Pastas de projeto privado, terminadas em `/`.
    public private(set) var folders: Set<String> = []
    public private(set) var projects: Set<UUID> = []
    /// Arquivos fora de `human/` que uma nota privada usa.
    private var claimed: Set<String> = []

    public init(vault: Vault) {
        for project in vault.projects() {
            guard let source = vault.source(ProjectFile.path(project.folder)),
                  Area.isPrivate(Frontmatter.parse(source).0) else { continue }
            folders.insert(project.folder + "/")
            projects.insert(project.project.id)
        }
    }

    public func of(_ path: String, data: Data? = nil) -> Area {
        if Area.of(path: path) == .humana || claimed.contains(path) || folders.contains(where: { path.hasPrefix($0) }) {
            return .humana
        }
        guard path.hasSuffix(".md"), let data else { return .agentes }
        let meta = Frontmatter.parse(String(decoding: data, as: UTF8.self)).0
        if Area.isPrivate(meta) { return .humana }
        guard path.hasPrefix("tasks/") else { return .agentes }
        // tarefa de projeto privado é privada
        if let slug = ProjectFile.value(meta, "project"), folders.contains("projects/" + slug + "/") { return .humana }
        let id = ProjectFile.value(meta, "project_id").flatMap(UUID.init(uuidString:))
        return id.map(projects.contains) == true ? .humana : .agentes
    }

    /// Marca como privado o que uma nota privada mostra.
    public mutating func claim(from path: String, data: Data, vault: Vault) {
        guard path.hasSuffix(".md"), of(path, data: data) == .humana else { return }
        let body = Frontmatter.parse(String(decoding: data, as: UTF8.self)).1
        for reference in NoteAssets.references(in: body) {
            if let file = vault.imagePath(reference.path, from: path), file.hasPrefix("assets/") { claimed.insert(file) }
        }
    }
}
