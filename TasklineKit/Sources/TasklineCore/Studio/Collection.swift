import Foundation

/// Uma pasta ou projeto do Estúdio visto como coleção (Lista, Tabela, Board, Grafo).
public enum StudioCollection {
    /// Tudo o que está na pasta, inclusive nas subpastas.
    public static func docs(in folder: String, _ docs: [StudioDoc]) -> [StudioDoc] {
        docs.filter { $0.id.hasPrefix(folder + "/") }
    }

    /// Tarefas citadas nesses documentos ou dos projetos deles. `folder` cobre um projeto ainda sem notas.
    public static func tasks(of docs: [StudioDoc], folder: String? = nil, projects: [Project], tasks: [TaskItem]) -> [TaskItem] {
        let refs = Set(docs.flatMap { Markdown.taskLinks($0.body).map(\.slug) })
        var names = Set(docs.compactMap(\.project).map(StudioDoc.slug))
        if let parts = folder?.split(separator: "/"), parts.count > 1, parts[0] == "projects" {
            names.insert(StudioDoc.slug(String(parts[1])))
        }
        let ids = Set(projects.filter { names.contains(StudioDoc.slug($0.name)) }.map(\.id))
        return tasks.filter { task in
            task.externalRef.map(refs.contains) == true || task.projectID.map(ids.contains) == true
        }
    }
}
