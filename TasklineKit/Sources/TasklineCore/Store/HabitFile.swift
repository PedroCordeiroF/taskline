import Foundation

/// Hábito é um `.md` em `habits/`; os registros ficam um por linha em `habits/log/<ano-mês>.md`,
/// para duas cópias do repositório poderem ser juntadas linha a linha.
public enum HabitFile {
    public static func path(_ id: UUID) -> String { "habits/" + id.uuidString.lowercased() + ".md" }
    public static func logPath(_ month: String) -> String { "habits/log/" + month + ".md" }
    public static func month(_ day: Day) -> String { String(day.value.prefix(7)) }

    static func fields(_ h: Habit) -> [(String, String)] {
        let yaml = ProjectFile.yaml
        let rules = (try? TLJSON.encoder.encode(h.previousRules)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return [("name", yaml(h.name)), ("color", yaml(h.color)), ("kind", yaml(h.kind.rawValue)),
                ("target", String(h.target)), ("unit", yaml(h.unit)), ("step", String(h.step)),
                ("frequency", yaml(h.frequency.rawValue)),
                ("weekdays", h.weekdays.map { "[" + $0.map(String.init).joined(separator: ", ") + "]" } ?? "null"),
                ("times_per_week", h.timesPerWeek.map(String.init) ?? "null"),
                ("suggested_min", String(h.suggestedMin)), ("position", String(h.position)),
                ("rule_since", yaml(h.ruleSince.value)), ("previous_rules", yaml(rules)),
                ("calendar_match_mode", yaml(h.calendarMatchMode.rawValue)),
                ("calendar_match_value", yaml(h.calendarMatchValue)),
                ("calendar_auto_complete", h.calendarAutoComplete ? "true" : "false"),
                ("archived_at", yaml(h.archivedAt.map(TLJSON.string(from:)))),
                ("created_at", yaml(TLJSON.string(from: h.createdAt)))]
    }

    static func render(_ h: Habit) -> String {
        (["---", "type: habit", "id: " + ProjectFile.yaml(h.id.uuidString.lowercased())]
            + fields(h).map { $0.0 + ": " + $0.1 } + ["---", ""]).joined(separator: "\n")
    }

    public static func parse(_ source: String) -> Habit? {
        let (meta, _) = Frontmatter.parse(source)
        func value(_ key: String) -> String? { ProjectFile.value(meta, key) }
        guard let id = value("id").flatMap(UUID.init(uuidString:)), let name = value("name") else { return nil }
        let created = value("created_at").flatMap(TLJSON.date(from:)) ?? Date(timeIntervalSince1970: 0)
        var h = Habit(id: id, name: name, color: value("color") ?? "blue", createdAt: created)
        h.kind = value("kind").flatMap(HabitKind.init(rawValue:)) ?? .check
        h.target = value("target").flatMap(Int.init) ?? 1
        h.unit = value("unit")
        h.step = value("step").flatMap(Int.init) ?? 1
        h.frequency = value("frequency").flatMap(HabitFrequency.init(rawValue:)) ?? .daily
        let days = meta.list("weekdays").compactMap { Int($0) }
        h.weekdays = days.isEmpty ? nil : days
        h.timesPerWeek = value("times_per_week").flatMap(Int.init)
        h.suggestedMin = value("suggested_min").flatMap(Int.init) ?? 30
        h.position = value("position").flatMap(Double.init) ?? h.position
        if let since = value("rule_since") { h.ruleSince = Day(since) }
        h.previousRules = value("previous_rules").flatMap {
            try? TLJSON.decoder.decode([HabitRule].self, from: Data($0.utf8))
        } ?? []
        h.calendarMatchMode = value("calendar_match_mode").flatMap(HabitMatchMode.init(rawValue:)) ?? .none
        h.calendarMatchValue = value("calendar_match_value")
        h.calendarAutoComplete = value("calendar_auto_complete") == "true"
        h.archivedAt = value("archived_at").flatMap(TLJSON.date(from:))
        return h
    }

    public static func parseLogs(_ source: String) -> [HabitLog] {
        source.components(separatedBy: "\n").compactMap { line in
            guard line.hasPrefix("- {") else { return nil }
            return try? TLJSON.decoder.decode(HabitLog.self, from: Data(line.dropFirst(2).utf8))
        }
    }

    public static func renderLogs(_ logs: [HabitLog], month: String) -> String {
        let sorted = logs.sorted { ($0.date, $0.habitID.uuidString) < ($1.date, $1.habitID.uuidString) }
        let lines = sorted.compactMap { log -> String? in
            (try? TLJSON.encoder.encode(log)).flatMap { String(data: $0, encoding: .utf8) }.map { "- " + $0 }
        }
        return "# Registros de \(month)\n\n" + lines.joined(separator: "\n") + "\n"
    }
}
