import Foundation

/// Campo que quebra linha na tela, mas cujo texto continua sendo uma linha só.
public enum CaptureText {
    /// Um ⏎ digitado vira `submit`; quebras vindas de texto colado viram espaço.
    public static func singleLine(old: String, new: String) -> (text: String, submit: Bool) {
        guard new.contains(where: \.isNewline) else { return (new, false) }
        let parts = new.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        if parts.count == 2, new.count <= old.count + 1 { return (parts.joined(), true) }
        return (parts.filter { !$0.isEmpty }.joined(separator: " "), false)
    }
}
