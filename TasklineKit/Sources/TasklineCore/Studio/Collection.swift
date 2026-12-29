import Foundation

/// Uma pasta ou projeto do Estúdio visto como coleção (Lista, Tabela, Board, Grafo).
public enum StudioCollection {
    /// Tudo o que está na pasta, inclusive nas subpastas.
    public static func docs(in folder: String, _ docs: [StudioDoc]) -> [StudioDoc] {
        docs.filter { $0.id.hasPrefix(folder + "/") }
    }

    /// Notas de fora da pasta ligadas ao projeto: pela propriedade `project` ou por `[[link]]`, nos dois sentidos.
    /// Só para a tela: as privadas continuam fora de qualquer envio (`ContextPack` e `Vault.send`).
    public static func linked(to folder: String, project: String, _ docs: [StudioDoc]) -> [StudioDoc] {
        let inside = self.docs(in: folder, docs)
        let names = Set([project, String(folder.split(separator: "/").last ?? "")].map(StudioDoc.slug))
        func keys(_ doc: StudioDoc) -> [String] {
            doc.fileName.hasPrefix("_") || doc.fileName == "SKILL.md" ? [StudioDoc.slug(doc.title)]
                : [StudioDoc.slug(doc.title), StudioDoc.slug(doc.stem)]
        }
        let targets = names.union(inside.flatMap(keys))
        let cited = Set(inside.flatMap { Markdown.links($0.body) }.map(StudioDoc.slug))
        return docs.filter { doc in
            guard doc.folder != .templates, !doc.id.hasPrefix(folder + "/") else { return false }
            return doc.meta.text("project").map { names.contains(StudioDoc.slug($0)) } == true
                || Markdown.links(doc.body).contains { targets.contains(StudioDoc.slug($0)) }
                || keys(doc).contains(where: cited.contains)
        }
    }

    /// Tarefas citadas nesses documentos ou dos projetos deles. `folder` cobre um projeto ainda sem notas.
    public static func tasks(of docs: [StudioDoc], folder: String? = nil, projects: [Project], tasks: [TaskItem],
                             folderProject: Project? = nil) -> [TaskItem] {
        let refs = Set(docs.flatMap { Markdown.taskLinks($0.body).map(\.slug) })
        var names = Set(docs.compactMap(\.project).map(StudioDoc.slug))
        if let parts = folder?.split(separator: "/"), parts.count > 1, parts[0] == "projects" {
            // o nome do projeto pode não ser igual ao da pasta; o nome das notas já resolve
            names.insert(StudioDoc.slug(String(parts[1])))
        }
        var ids = Set(projects.filter { names.contains(StudioDoc.slug($0.name)) }.map(\.id))
        if let folderProject { ids.insert(folderProject.id) }
        return tasks.filter { task in
            task.externalRef.map(refs.contains) == true || task.projectID.map(ids.contains) == true
        }
    }
}
