import Foundation

/// Uma tarefa é um `.md` comum: propriedades no cabeçalho, descrição no corpo,
/// checklist e links em seções próprias. Formato do vault (ADR-15).
public enum TaskFile {
    public static func path(_ id: UUID) -> String { "tasks/" + id.uuidString.lowercased() + ".md" }

    static let checklistHeading = "## Checklist"
    static let linksHeading = "## Links"

    public struct Parsed: Sendable {
        public var task: TaskItem
        public var checklist: [ChecklistItem]
        public var links: [TaskAttachment]
    }

    public static func parse(_ source: String, projects: [StudioProject]) -> Parsed? {
        let (meta, body) = Frontmatter.parse(source)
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
        task.color = value("color")
        task.assignee = value("assignee")

        let parts = split(body)
        task.description = parts.description
        let checklist = parts.checks.enumerated().map { index, item in
            ChecklistItem(id: ProjectFile.stableID("\(id)/check/\(index)/\(item.title)"), taskID: id,
                          title: item.title, done: item.done, position: Double(index + 1))
        }
        let links = parts.links.enumerated().map { index, link in
            var out = TaskAttachment(taskID: id, name: link.name, url: link.url)
            out.id = ProjectFile.stableID("\(id)/link/\(index)/\(link.url)")
            return out
        }
        return Parsed(task: task, checklist: checklist, links: links)
    }

    // MARK: corpo

    /// Só tira do texto uma seção em que todas as linhas são itens; o resto é descrição.
    static func split(_ body: String) -> (description: String, checks: [(title: String, done: Bool)],
                                          links: [(name: String, url: String)]) {
        var lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var checks: [(String, Bool)] = [], links: [(String, String)] = []

        func take<T>(_ heading: String, _ item: (String) -> T?) -> [T] {
            guard let start = lines.lastIndex(of: heading) else { return [] }
            var end = start + 1
            while end < lines.count, !lines[end].hasPrefix("## ") { end += 1 }
            var found: [T] = []
            for line in lines[(start + 1)..<end] where !line.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let value = item(line) else { return [] }
                found.append(value)
            }
            guard !found.isEmpty else { return [] }
            lines.removeSubrange(start..<end)
            return found
        }

        links = take(linksHeading) { line -> (String, String)? in
            guard line.hasPrefix("- ["), line.hasSuffix(")"), let mid = line.range(of: "](", options: .backwards)
            else { return nil }
            return (String(line[line.index(line.startIndex, offsetBy: 3)..<mid.lowerBound]),
                    String(line[mid.upperBound..<line.index(before: line.endIndex)]))
        }
        checks = take(checklistHeading) { line -> (String, Bool)? in
            if line.hasPrefix("- [ ] ") { return (String(line.dropFirst(6)), false) }
            if line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") { return (String(line.dropFirst(6)), true) }
            return nil
        }
        let description = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (description, checks.map { (title: $0.0, done: $0.1) }, links.map { (name: $0.0, url: $0.1) })
    }

    static func body(_ task: TaskItem, checklist: [ChecklistItem], links: [TaskAttachment]) -> String {
        var parts: [String] = []
        let description = task.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !description.isEmpty { parts.append(description) }
        func flat(_ text: String) -> String { text.replacingOccurrences(of: "\n", with: " ") }
        if !checklist.isEmpty {
            parts.append(checklistHeading + "\n\n" + checklist.map {
                "- [\($0.done ? "x" : " ")] " + flat($0.title)
            }.joined(separator: "\n"))
        }
        if !links.isEmpty {
            parts.append(linksHeading + "\n\n" + links.map { "- [\(flat($0.name))](\(flat($0.url)))" }
                .joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n")
    }

    // MARK: cabeçalho

    static func fields(_ t: TaskItem, projects: [StudioProject]) -> [(String, String)] {
        let yaml = ProjectFile.yaml
        let project = projects.first { $0.id == t.projectID }
        func id(_ value: UUID?) -> String { yaml(value?.uuidString.lowercased()) }
        func date(_ value: Date?) -> String { yaml(value.map(TLJSON.string(from:))) }
        func number(_ value: Int?) -> String { value.map(String.init) ?? "null" }
        let position = t.position == t.position.rounded() && abs(t.position) < 1e15
            ? String(Int(t.position)) : String(t.position)
        return [("title", yaml(t.title)), ("status", yaml(t.status.rawValue)), ("priority", yaml(t.priority.rawValue)),
                ("color", yaml(t.color)), ("pinned", t.pinned ? "true" : "false"),
                ("project", yaml(project.map { String($0.folder.dropFirst("projects/".count)) })),
                ("project_name", yaml(project?.project.name)), ("project_id", id(t.projectID)),
                ("parent_id", id(t.parentID)), ("due_date", yaml(t.dueDate?.value)), ("due_time", yaml(t.dueTime)),
                ("scheduled_at", date(t.scheduledAt)), ("duration_min", number(t.durationMin)), ("position", position),
                ("recur_interval", number(t.recurInterval)), ("recur_unit", yaml(t.recurUnit?.rawValue)),
                ("completed_at", date(t.completedAt)), ("deleted_at", date(t.deletedAt)),
                ("archived_at", date(t.archivedAt)), ("agent_name", yaml(t.agentName)),
                ("agent_state", yaml(t.agentState?.rawValue)), ("location", yaml(t.location)),
                ("meeting_url", yaml(t.meetingURL)), ("remind_at", date(t.remindAt)), ("source", yaml(t.source)),
                ("external_ref", yaml(t.externalRef)), ("created_at", date(t.createdAt)),
                ("assignee", yaml(t.assignee))]
    }

    static func render(_ t: TaskItem, checklist: [ChecklistItem], links: [TaskAttachment],
                       projects: [StudioProject]) -> String {
        var lines = ["---", "type: task", "id: " + ProjectFile.yaml(t.id.uuidString.lowercased())]
        lines += fields(t, projects: projects).filter { $0.1 != "null" }.map { $0.0 + ": " + $0.1 }
        let body = body(t, checklist: checklist, links: links)
        return (lines + ["---", ""]).joined(separator: "\n") + (body.isEmpty ? "" : "\n" + body + "\n")
    }

    static func replacingBody(_ source: String, with body: String) -> String {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return source }
        return lines[0...end].joined(separator: "\n") + "\n" + (body.isEmpty ? "" : "\n" + body + "\n")
    }
}
