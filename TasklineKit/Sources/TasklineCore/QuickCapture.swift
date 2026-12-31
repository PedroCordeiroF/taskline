import Foundation

/// Captura rápida em português. Ex.: "Revisar contrato qua 14h 1h #casa !alta".
public enum QuickCapture {
    public enum ChipKind: String, Sendable { case date, time, duration, project, priority, recurrence, deadline }

    public struct Chip: Identifiable, Hashable, Sendable {
        public var kind: ChipKind
        public var label: String
        /// Trecho digitado; serve para remover a etiqueta e devolver o texto ao título.
        public var source: String
        public var id: String { kind.rawValue + ":" + source }
    }

    public struct Result: Sendable {
        public var title = ""
        public var day: Day?
        public var minute: Int?
        public var durationMin: Int?
        public var deadline: Day?
        public var priority: Priority?
        public var projectID: UUID?
        public var unknownProject: String?
        public var recurUnit: RecurUnit?
        public var chips: [Chip] = []

        /// Data com hora vira bloco; `até` e data sem hora viram prazo.
        public func task(id: UUID = UUID(), today: Day, now: Date = Date(), timeZone: TimeZone = .app) -> TaskItem {
            var task = TaskItem(id: id, title: title, priority: priority ?? .medium, projectID: projectID)
            // o que eu capturo é meu, inclusive pela Siri e pelo Botão de Ação
            task.assignee = Assignee.me
            if let minute {
                task.scheduledAt = (day ?? today).date(minute: minute, timeZone: timeZone)
                task.durationMin = durationMin ?? AgendaItem.defaultTaskMinutes
                task.dueDate = deadline
            } else {
                task.dueDate = deadline ?? day
                task.durationMin = durationMin
            }
            task.recurUnit = recurUnit
            task.recurInterval = recurUnit == nil ? nil : 1
            task.createdAt = now
            return task
        }
    }

    private static let weekdays: [String: Int] = [
        "dom": 1, "domingo": 1, "seg": 2, "segunda": 2, "ter": 3, "terca": 3, "qua": 4, "quarta": 4,
        "qui": 5, "quinta": 5, "sex": 6, "sexta": 6, "sab": 7, "sabado": 7,
    ]

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .replacingOccurrences(of: "-feira", with: "")
    }

    private static func parseDay(_ word: String, today: Day) -> Day? {
        if word == "hoje" { return today }
        if word == "amanha" { return today.adding(days: 1) }
        let calendar = Calendar.app()
        if let target = weekdays[word] {
            let current = calendar.component(.weekday, from: today.date(minute: 720))
            return today.adding(days: (target - current + 7) % 7)
        }
        let parts = word.split(separator: "/", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard word.contains("/"), parts.count == 2 || parts.count == 3 else { return nil }
        let thisYear = Int(today.value.prefix(4)) ?? 2000
        var year = parts.count == 3 ? (parts[2] < 100 ? 2000 + parts[2] : parts[2]) : thisYear
        func make(_ y: Int) -> Day? {
            guard (1...12).contains(parts[1]), (1...31).contains(parts[0]) else { return nil }
            let day = Day(String(format: "%04d-%02d-%02d", y, parts[1], parts[0]))
            return Day(date: day.date(minute: 720)) == day ? day : nil
        }
        if parts.count == 2, let day = make(year), day < today { year += 1 }
        return make(year)
    }

    /// "14h", "14h30", "14:30", "30m", "45min", "1h30": horas e minutos, e se veio como "h".
    private static func parseClock(_ word: String) -> (hours: Int?, minutes: Int, colon: Bool)? {
        if word.hasSuffix("min") || word.hasSuffix("m"), !word.contains("h") {
            let digits = word.hasSuffix("min") ? word.dropLast(3) : word.dropLast(1)
            if let value = Int(digits), value > 0 { return (nil, value, false) }
            return nil
        }
        let colon = word.contains(":")
        let parts = word.split(separator: colon ? ":" : "h", omittingEmptySubsequences: false)
        guard parts.count == 2, let hours = Int(parts[0]), (0...24).contains(hours) else { return nil }
        if parts[1].isEmpty { return colon ? nil : (hours, 0, false) }
        guard parts[1].count == 2, let minutes = Int(parts[1]), minutes < 60 else { return nil }
        return (hours, minutes, colon)
    }

    /// Projetos para completar o `#…` que está sendo digitado no fim do texto.
    public static func suggestions(for text: String, projects: [Project], limit: Int = 4) -> [Project] {
        guard let word = text.split(separator: " ", omittingEmptySubsequences: false).last,
              word.hasPrefix("#") else { return [] }
        let typed = fold(String(word.dropFirst()))
        let matches = projects.filter { squash($0).hasPrefix(typed) }
        return Array(matches.prefix(limit))
    }

    /// Troca o `#…` do fim pelo projeto escolhido.
    public static func complete(_ text: String, with project: Project) -> String {
        guard let start = text.lastIndex(of: "#") else { return text }
        return String(text[..<start]) + "#" + project.name.replacingOccurrences(of: " ", with: "") + " "
    }

    private static func squash(_ project: Project) -> String {
        fold(project.name).replacingOccurrences(of: " ", with: "")
    }

    public static func parse(_ text: String, today: Day, projects: [Project] = [], ignoring: Set<String> = []) -> Result {
        var result = Result()
        let words = text.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
        var title: [String] = []
        var index = 0

        func add(_ kind: ChipKind, _ label: String, _ source: String) {
            result.chips.append(Chip(kind: kind, label: label, source: source))
        }

        while index < words.count {
            let raw = words[index]
            let word = fold(raw)
            let next = index + 1 < words.count ? words[index + 1] : nil
            let pair = next.map { raw + " " + $0 }
            var used = 0

            if let pair, !ignoring.contains(pair), let next {
                let second = fold(next)
                if word == "toda" && second == "semana" || word == "todo" && ["dia", "mes", "ano"].contains(second) {
                    let unit: RecurUnit = second == "semana" ? .weeks : second == "dia" ? .days : second == "mes" ? .months : .years
                    result.recurUnit = unit
                    add(.recurrence, raw + " " + next, pair)
                    used = 2
                } else if word == "ate", let day = parseDay(second, today: today) {
                    result.deadline = day
                    add(.deadline, "até " + short(day), pair)
                    used = 2
                }
            }

            if used == 0, !ignoring.contains(raw) {
                if word.hasPrefix("#"), word.count > 1 {
                    let name = String(word.dropFirst())
                    if let project = projects.first(where: { squash($0) == name })
                        ?? projects.first(where: { squash($0).hasPrefix(name) }) {
                        result.projectID = project.id
                        add(.project, project.name, raw)
                    } else {
                        result.unknownProject = String(raw.dropFirst())
                        add(.project, "projeto não encontrado: " + String(raw.dropFirst()), raw)
                    }
                    used = 1
                } else if ["!alta", "!media", "!baixa"].contains(word) {
                    let priority: Priority = word == "!alta" ? .high : word == "!baixa" ? .low : .medium
                    result.priority = priority
                    add(.priority, priority == .high ? "Alta" : priority == .low ? "Baixa" : "Média", raw)
                    used = 1
                } else if let day = parseDay(word, today: today) {
                    result.day = day
                    add(.date, short(day), raw)
                    used = 1
                } else if let clock = parseClock(word) {
                    let previous = index > 0 ? fold(words[index - 1]) : ""
                    let explicit = clock.colon || previous == "as"
                    if let hours = clock.hours, explicit || (result.minute == nil && hours >= 6) {
                        result.minute = min(hours * 60 + clock.minutes, 23 * 60 + 59)
                        add(.time, String(format: "%02d:%02d", result.minute! / 60, result.minute! % 60), raw)
                        if previous == "as", let last = title.last, fold(last) == "as" { title.removeLast() }
                    } else {
                        let total = (clock.hours ?? 0) * 60 + clock.minutes
                        result.durationMin = min(max(total, 5), 1440)
                        add(.duration, raw, raw)
                    }
                    used = 1
                }
            }

            if used == 0 {
                title.append(raw)
                used = 1
            }
            index += used
        }
        result.title = title.joined(separator: " ")
        return result
    }

    static func short(_ day: Day) -> String {
        let parts = day.value.split(separator: "-")
        return parts.count == 3 ? "\(parts[2])/\(parts[1])" : day.value
    }
}
