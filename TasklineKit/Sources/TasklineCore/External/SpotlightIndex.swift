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
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// O ícone atual, lido do próprio app: vai junto de cada resultado para a busca não usar um ícone guardado.
@MainActor private enum SpotlightIcon {
    static let png: Data? = {
        #if os(macOS)
        guard let url = Bundle.main.url(forResource: "KuroeIcon2", withExtension: "icns"),
              let image = NSImage(contentsOf: url) else { return nil }
        // a imagem vai junto de cada item indexado: pequena, para não multiplicar megabytes
        guard let small = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 96, bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: small) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: 96, height: 96))
        NSGraphicsContext.restoreGraphicsState()
        return small.representation(using: .png, properties: [:])
        #else
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let primary = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        guard let name = (primary?["CFBundleIconFiles"] as? [String])?.last else { return nil }
        return UIImage(named: name)?.preparingThumbnail(of: CGSize(width: 96, height: 96))?.pngData()
        #endif
    }()

    /// Mac: pede ao sistema para reler o ícone do app (o cabeçalho da busca vem daí, não do item).
    static func refreshAppIcon() {
        #if os(macOS)
        let bundle = Bundle.main.bundleURL
        if bundle.pathExtension == "app" { LSRegisterURL(bundle as CFURL, true) }
        #endif
    }
}

/// Espelha `SpotlightIndex` na busca do aparelho. Na primeira vez apaga tudo que o app tinha deixado lá.
@MainActor
public final class SpotlightSync {
    public static let shared = SpotlightSync()
    private static let domain = "kuroe"
    private var indexed: [String: SpotlightEntry]?

    public func update(_ entries: [SpotlightEntry]) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let index = CSSearchableIndex.default()
        if indexed == nil {
            SpotlightIcon.refreshAppIcon()
            index.deleteSearchableItems(withDomainIdentifiers: [Self.domain], completionHandler: nil)
        }
        let changes = SpotlightIndex.changes(from: indexed ?? [:], to: entries)
        if !changes.remove.isEmpty { index.deleteSearchableItems(withIdentifiers: changes.remove, completionHandler: nil) }
        if !changes.add.isEmpty {
            index.indexSearchableItems(changes.add.map { entry in
                let attributes = CSSearchableItemAttributeSet(contentType: .text)
                attributes.title = entry.title
                attributes.contentDescription = entry.summary
                attributes.thumbnailData = SpotlightIcon.png
                return CSSearchableItem(uniqueIdentifier: entry.id, domainIdentifier: Self.domain, attributeSet: attributes)
            }, completionHandler: nil)
        }
        indexed = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }
}
#endif
