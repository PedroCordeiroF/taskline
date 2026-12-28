/// Tipo da conta de onde vem um calendário. Serve para o selo e para o diagnóstico.
public enum CalendarSourceKind: String, CaseIterable, Sendable {
    case iCloud = "iCloud"
    case exchange = "Exchange"
    case calDAV = "CalDAV"
    case subscribed = "Assinaturas"
    case local = "Local"
    case birthdays = "Aniversários"

    /// Só tipos e quantidades: nunca nome de conta, e-mail ou título.
    /// Exchange aparece sempre, para a falta dele ficar visível.
    public static func summary(_ sources: [(kind: CalendarSourceKind, calendars: Int)]) -> String {
        let parts = allCases.compactMap { kind -> String? in
            let found = sources.filter { $0.kind == kind }
            if found.isEmpty && kind != .exchange { return nil }
            return "\(kind.rawValue) (\(found.reduce(0) { $0 + $1.calendars }))"
        }
        return "Fontes: " + parts.joined(separator: ", ")
    }
}
