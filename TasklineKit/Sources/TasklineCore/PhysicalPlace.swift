import Foundation

/// Decide o que o "local" de um evento é: reunião a distância (some), lugar físico (vira texto)
/// ou endereço (só este vai ao mapa). "Google Meet" ou um código de sala virariam um ponto
/// qualquer do planeta.
public enum PhysicalPlace {
    private static let markers = ["http://", "https://", "www.", "meet.google.com", "zoom.us", "teams.microsoft.com",
                                  "teams.live.com", "webex.com", "meet.jit.si", "whereby.com",
                                  "safelinks.protection.outlook.com", "facetime.apple.com", "gather.town", "daily.co/",
                                  "chime.aws", "bluejeans.com", "gotomeeting.com", "discord.gg", "discord.com"]

    private static let virtualTerms: Set<String> = [
        "google meet", "meet", "microsoft teams", "teams", "microsoft teams meeting", "reuniao do teams",
        "reuniao online", "online", "remoto", "remote", "virtual", "zoom", "zoom meeting", "webex", "call", "video",
        "videoconferencia", "ligacao", "telefone", "phone", "tbd", "a definir", "sala virtual", "link no convite",
        "discord", "slack",
    ]

    /// Começos que só existem em reunião a distância ("Microsoft Teams (reunião)", "Meeting ID: …").
    private static let virtualPrefixes = ["google meet", "microsoft teams", "zoom meeting", "zoom id", "sala virtual",
                                          "reuniao do teams", "reuniao do microsoft teams", "reuniao no teams",
                                          "reuniao pelo teams", "reuniao online", "meeting id", "id da reuniao"]

    private static let streetWords = #"\b(rua|r\.|av|avenida|alameda|estrada|praca|travessa|rodovia|cep|street|st|ave|blvd|road|rd)\b"#
    private static let roomHints = #"\[|\]|º|°|\b(sala|auditorio|andar)\b"#

    /// O endereço pronto para o mapa. `nil` para reunião a distância e para sala interna.
    public static func clean(_ raw: String?) -> String? {
        guard let place = physical(raw) else { return nil }
        let folded = fold(place)
        func has(_ pattern: String) -> Bool { folded.range(of: pattern, options: .regularExpression) != nil }
        return has(roomHints) && !has(streetWords) ? nil : place
    }

    /// Aceita o ponto que o mapa devolveu? Precisa ter rua, CEP ou bairro e ficar no país do
    /// aparelho, a não ser que o texto diga o país.
    public static func accepts(input: String, hasStreetDetail: Bool, country: String?, deviceRegion: String?) -> Bool {
        guard hasStreetDetail else { return false }
        guard let country else { return false }
        guard let deviceRegion, country.caseInsensitiveCompare(deviceRegion) != .orderedSame else { return true }
        let text = fold(input)
        return ["pt_BR", "en_US"].contains { language in
            guard let name = Locale(identifier: language).localizedString(forRegionCode: country) else { return false }
            return text.contains(fold(name))
        }
    }

    /// Lugar físico para mostrar como texto, ou `nil` quando é reunião a distância.
    public static func physical(_ raw: String?) -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), text.count >= 4 else { return nil }
        let folded = fold(text)
        guard !markers.contains(where: folded.contains) else { return nil }
        // o Outlook junta vários locais com ";": fica só o que é endereço
        let parts = text.split(whereSeparator: { $0 == ";" || $0 == "|" || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !isVirtual($0) }
        let place = parts.joined(separator: "; ")
        return place.count >= 4 ? place : nil
    }

    private static func isVirtual(_ part: String) -> Bool {
        // sem nenhuma letra: código de reunião ou telefone
        guard part.contains(where: \.isLetter) else { return true }
        let text = fold(part).trimmingCharacters(in: CharacterSet.letters.union(.decimalDigits).inverted)
        return virtualTerms.contains(text) || virtualPrefixes.contains { text.hasPrefix($0) }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
