import Foundation

/// Print guardado numa nota (TL-28, dentro do app): imagem e, se a pessoa pediu, o texto lido dela.
public enum PrintCapture {
    public static func appending(to body: String, link: String, text: String?) -> String {
        var out = body
        while out.hasSuffix("\n") { out.removeLast() }
        if !out.isEmpty { out += "\n\n" }
        out += "![](\(link))\n"
        let lines = (text ?? "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // como citação: o que veio da imagem nunca vira tarefa, comando ou link sozinho
        if !lines.isEmpty {
            out += "\n" + lines.map { "> " + $0.replacingOccurrences(of: "[[", with: "[ [") }.joined(separator: "\n") + "\n"
        }
        return out
    }
}
