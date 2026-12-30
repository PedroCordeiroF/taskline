import Foundation

/// Acha o hábito pelo que a Siri ouviu: sem acento, sem maiúscula e com número por extenso ("ômega três" = "Ômega 3").
public enum HabitMatch {
    private static let numbers = ["um": "1", "uma": "1", "dois": "2", "duas": "2", "tres": "3", "quatro": "4",
                                  "cinco": "5", "seis": "6", "sete": "7", "oito": "8", "nove": "9", "dez": "10",
                                  "onze": "11", "doze": "12"]
    private static let filler: Set<String> = ["o", "a", "do", "da", "de", "meu", "minha", "habito"]

    static func key(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
        let words = folded.lowercased().split { !$0.isLetter && !$0.isNumber }.map { numbers[String($0)] ?? String($0) }
        let useful = words.filter { !filler.contains($0) }
        return (useful.isEmpty ? words : useful).joined()
    }

    /// Nome igual vence; sem isso, vale um conter o outro (mínimo de 3 letras).
    public static func find(_ spoken: String, in habits: [Habit]) -> [Habit] {
        let wanted = key(spoken)
        guard !wanted.isEmpty else { return [] }
        let exact = habits.filter { key($0.name) == wanted }
        if !exact.isEmpty { return exact }
        return habits.filter {
            let name = key($0.name)
            return (wanted.count >= 3 && name.contains(wanted)) || (name.count >= 3 && wanted.contains(name))
        }
    }
}
