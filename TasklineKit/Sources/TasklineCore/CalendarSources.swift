/// Tipo da conta de onde vem um calendário. Serve para o selo e para o diagnóstico.
public enum CalendarSourceKind: String, CaseIterable, Sendable {
    case iCloud = "iCloud"
    case exchange = "Exchange"
    case calDAV = "CalDAV"
    case subscribed = "Assinaturas"
    case local = "Local"
    case birthdays = "Aniversários"

    /// Nome da conta; sem nome, mostra o tipo.
    public func accountName(_ title: String?) -> String {
        let name = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? rawValue : name
    }

    /// Algumas contas (Exchange) entregam evento sem id externo: usa o id local.
    /// Em recorrentes a data da ocorrência continua diferenciando cada um.
    public static func stableEventID(external: String?, local: String?) -> String? {
        [external, local].compactMap { $0 }.first { !$0.isEmpty }
    }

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

/// Permissão do Calendário. Só o acesso completo lê eventos.
public enum CalendarAccess: CaseIterable, Sendable {
    case full, writeOnly, denied, notDetermined

    public var canRead: Bool { self == .full }

    public var title: String {
        switch self {
        case .full: return "Acesso completo"
        case .writeOnly: return "Somente adicionar (não lê eventos)"
        case .denied: return "Sem acesso"
        case .notDetermined: return "Ainda não autorizado"
        }
    }

    public static let missingAccountHint =
        "Conta faltando? Confira se o calendário está ativo em Contas de Internet e no app Calendário, com Acesso Completo."
}
