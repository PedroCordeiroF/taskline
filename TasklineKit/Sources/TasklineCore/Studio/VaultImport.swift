import Foundation

/// Leitura do vault no formato do ADR-15 (`projects/<slug>/_project.md` e `tasks/<id>.md`).
/// É a base do futuro `FileStore` e do pull do GitHub. Não fala com o Supabase.
extension Vault {
    public func taskFiles() -> [TaskItem] {
        let dir = root.appendingPathComponent("tasks")
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".md") }.sorted()
        let projects = projects()
        return names.compactMap { name in
            guard let text = source("tasks/" + name) else { return nil }
            let (meta, body) = Frontmatter.parse(text)
            func value(_ key: String) -> String? { ProjectFile.value(meta, key) }
            // o Postgres exporta o fuso como "+00"
            func date(_ key: String) -> Date? {
                guard var text = value(key) else { return nil }
                if text.range(of: "T?[0-9:.]{8,}[+-][0-9]{2}$", options: .regularExpression) != nil { text += ":00" }
                return TLJSON.date(from: text)
            }
            guard let id = value("id").flatMap(UUID.init(uuidString:)), let title = value("title") else { return nil }
            var task = TaskItem(id: id, title: title,
                                status: value("status").flatMap(TaskStatus.init(rawValue:)) ?? .todo,
                                priority: value("priority").flatMap(Priority.init(rawValue:)) ?? .medium,
                                pinned: value("pinned") == "true",
                                dueDate: value("due_date").map { Day($0) },
                                projectID: value("project").flatMap { slug in
                                    projects.first { $0.folder == "projects/" + slug }?.id
                                } ?? value("project_id").flatMap(UUID.init(uuidString:)))
            task.description = body.trimmingCharacters(in: .whitespacesAndNewlines)
            task.parentID = value("parent_id").flatMap(UUID.init(uuidString:))
            task.dueTime = value("due_time")
            task.scheduledAt = date("scheduled_at")
            task.durationMin = value("duration_min").flatMap(Int.init)
            task.position = value("position").flatMap(Double.init) ?? 0
            task.recurInterval = value("recur_interval").flatMap(Int.init)
            task.recurUnit = value("recur_unit").flatMap(RecurUnit.init(rawValue:))
            task.location = value("location")
            task.meetingURL = value("meeting_url")
            task.remindAt = date("remind_at")
            task.archivedAt = date("archived_at")
            task.deletedAt = date("deleted_at")
            task.completedAt = date("completed_at")
            task.createdAt = date("created_at")
            task.agentName = value("agent_name")
            task.agentState = value("agent_state").flatMap(AgentState.init(rawValue:))
            task.source = value("source") ?? "app"
            task.externalRef = value("external_ref")
            return task
        }
    }

    /// Projetos e tarefas lidos só dos arquivos.
    public func fileSnapshot() -> Snapshot {
        var snapshot = Snapshot()
        snapshot.projects = projects().map(\.project)
        snapshot.tasks = taskFiles()
        return snapshot
    }

    /// Traz para este Estúdio o que falta de uma cópia do repositório. Nunca sobrescreve;
    /// ignora ocultos, atalhos e o que estiver fora das pastas conhecidas. Devolve o que copiou.
    @discardableResult
    public func importMissing(from source: URL) throws -> [String] {
        let fm = FileManager.default
        var copied: [String] = []
        let folders = StudioFolder.allCases.map(\.rawValue) + ["tasks", "habits", "daily-briefings", "assets"]
        for folder in folders {
            let base = source.appendingPathComponent(folder)
            guard let walk = fm.enumerator(atPath: base.path) else { continue }
            for case let name as String in walk {
                if name.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
                let from = base.appendingPathComponent(name)
                guard walk.fileAttributes?[.type] as? FileAttributeType == .typeRegular else { continue }
                let path = folder + "/" + name
                let to = root.appendingPathComponent(path)
                if fm.fileExists(atPath: to.path) { continue }
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: from, to: to)
                copied.append(path)
            }
        }
        return copied.sorted()
    }
}
