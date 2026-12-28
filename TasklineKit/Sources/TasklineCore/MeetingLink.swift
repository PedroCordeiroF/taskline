import Foundation

/// Só endereço de videoconferência vira botão "Entrar". Link comum nas notas fica quieto.
public enum MeetingLink {
    private static let hosts = ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com",
                                "meet.jit.si", "whereby.com", "facetime.apple.com", "gather.town", "daily.co",
                                "chime.aws", "bluejeans.com", "gotomeeting.com", "discord.gg"]

    private static let pattern = try? NSRegularExpression(pattern: "https://[^\\s<>\"']+", options: [.caseInsensitive])

    public static func isMeeting(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        func matches(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if matches("discord.com") { return url.path.hasPrefix("/channels/") || url.path.hasPrefix("/events/") }
        return hosts.contains(where: matches)
    }

    /// Procura no campo de link, depois no local e nas notas.
    public static func find(url: URL?, location: String?, notes: String?) -> String? {
        if let url, let link = accepted(url) { return link }
        let text = [location, notes].compactMap { $0 }.joined(separator: " ")
        guard !text.isEmpty, let pattern else { return nil }
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            var raw = String(text[range])
            while let last = raw.last, ".,;:!?)]}".contains(last) { raw.removeLast() }
            if let found = URL(string: raw), let link = accepted(found) { return link }
        }
        return nil
    }

    /// O Outlook corporativo embrulha os links ("Safe Links"): vale o endereço de dentro.
    private static func accepted(_ url: URL) -> String? {
        if isMeeting(url) { return url.absoluteString }
        guard url.host?.lowercased().hasSuffix(".safelinks.protection.outlook.com") == true,
              let inner = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                  .queryItems?.first(where: { $0.name == "url" })?.value,
              let target = URL(string: inner), isMeeting(target) else { return nil }
        return target.absoluteString
    }
}
