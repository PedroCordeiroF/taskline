import Foundation

public struct SpotlightEntry: Equatable, Sendable {
    /// `doc:<caminho>` ou `task:<id>`.
    public var id: String
    public var title: String
    public var summary: String
}

/// O que pode aparecer na busca do sistema. Na dúvida, fica de fora.
public enum SpotlightIndex {
    private static func isPrivate(_ meta: Frontmatter) -> Bool {
        meta.text("visibility")?.trimmingCharacters(in: .whitespaces).lowercased() == "private"
    }

    /// Fichas de projeto marcadas como privadas: a pasta inteira fica de fora.
    private static func privateProjects(_ vault: Vault) -> (folders: Set<String>, ids: Set<UUID>) {
        var folders: Set<String> = [], ids: Set<UUID> = []
        for project in vault.projects() {
            guard let source = vault.source(project.folder + "/" + ProjectFile.name),
                  isPrivate(Frontmatter.parse(source).0) else { continue }
            folders.insert(project.folder + "/")
            ids.insert(project.project.id)
        }
        return (folders, ids)
    }

    /// Primeiras linhas de texto, sem imagens, ligações para outras notas ou caminhos de `human/`.
    private static func summary(_ body: String) -> String {
        let lines = body.components(separatedBy: "\n").filter { line in
            !line.contains("human/") && !line.contains("![") && !line.contains("[[") && !line.contains("](")
        }
        let text = lines.map { Markdown.plain($0.trimmingCharacters(in: CharacterSet(charactersIn: "#>-* \t"))) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        return String(text.prefix(200))
    }

    public static func entries(vault: Vault, docs: [StudioDoc], tasks: [TaskItem]) -> [SpotlightEntry] {
        let hidden = privateProjects(vault)
        var out: [SpotlightEntry] = docs.filter { doc in
            (doc.id.hasPrefix("projects/") || doc.id.hasPrefix("skills/")) && !doc.isPrivate && !isPrivate(doc.meta)
                && !hidden.folders.contains { doc.id.hasPrefix($0) }
        }.map { SpotlightEntry(id: "doc:" + $0.id, title: $0.title, summary: summary($0.body)) }
        for task in tasks where task.deletedAt == nil && task.archivedAt == nil {
            if let project = task.projectID, hidden.ids.contains(project) { continue }
            guard let source = vault.source(TaskFile.path(task.id)), !isPrivate(Frontmatter.parse(source).0) else { continue }
            out.append(SpotlightEntry(id: "task:" + task.id.uuidString.lowercased(), title: task.title, summary: "Tarefa"))
        }
        return out
    }

    public static func changes(from old: [String: SpotlightEntry], to new: [SpotlightEntry])
        -> (remove: [String], add: [SpotlightEntry]) {
        let keep = Set(new.map(\.id))
        return (old.keys.filter { !keep.contains($0) }.sorted(), new.filter { old[$0.id] != $0 })
    }
}

#if canImport(CoreSpotlight)
import CoreSpotlight
import UniformTypeIdentifiers

/// Espelha `SpotlightIndex` na busca do aparelho. Na primeira vez apaga tudo que o app tinha deixado lá.
@MainActor
public final class SpotlightSync {
    public static let shared = SpotlightSync()
    private static let domain = "kuroe"
    private var indexed: [String: SpotlightEntry]?

    public func update(_ entries: [SpotlightEntry]) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let index = CSSearchableIndex.default()
        if indexed == nil { index.deleteSearchableItems(withDomainIdentifiers: [Self.domain], completionHandler: nil) }
        let changes = SpotlightIndex.changes(from: indexed ?? [:], to: entries)
        if !changes.remove.isEmpty { index.deleteSearchableItems(withIdentifiers: changes.remove, completionHandler: nil) }
        if !changes.add.isEmpty {
            index.indexSearchableItems(changes.add.map { entry in
                let attributes = CSSearchableItemAttributeSet(contentType: .text)
                attributes.title = entry.title
                attributes.contentDescription = entry.summary
                return CSSearchableItem(uniqueIdentifier: entry.id, domainIdentifier: Self.domain, attributeSet: attributes)
            }, completionHandler: nil)
        }
        indexed = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }
}
#endif
