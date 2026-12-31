import Foundation

/// Acha o hábito pelo que a Siri ouviu: sem acento, sem maiúscula e com número por extenso ("ômega três" = "Ômega 3").
public enum HabitMatch {
    private static let numbers = ["um": "1", "uma": "1", "dois": "2", "duas": "2", "tres": "3", "quatro": "4",
                                  "cinco": "5", "seis": "6", "sete": "7", "oito": "8", "nove": "9", "dez": "10",
                                  "onze": "11", "doze": "12", "treze": "13", "quatorze": "14", "catorze": "14", "quinze": "15",
                                  "dezesseis": "16", "dezessete": "17", "dezoito": "18", "dezenove": "19", "vinte": "20"]
    private static let filler: Set<String> = ["o", "a", "do", "da", "de", "meu", "minha", "habito"]

    /// Palavras comparáveis: "Omega3", "ômega-3" e "ômega três" viram ["omega", "3"].
    static func words(_ text: String) -> [String] {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
        let all = pieces(folded.lowercased()).map { numbers[$0] ?? $0 }
        let useful = all.filter { !filler.contains($0) }
        return useful.isEmpty ? all : useful
    }

    /// Separa por espaço e pontuação, e também letra de número.
    private static func pieces(_ text: String) -> [String] {
        var result: [String] = [], current = "", digits = false
        for character in text {
            let word = character.isLetter || character.isNumber
            if !current.isEmpty, !word || character.isNumber != digits {
                result.append(current)
                current = ""
            }
            if word {
                current.append(character)
                digits = character.isNumber
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// Outras formas de falar o nome, entregues à Siri como sinônimos.
    public static func spokenNames(_ name: String) -> [String] {
        let spaced = pieces(name)
        let spelled = spaced.map { piece in spokenNumbers[piece] ?? piece }
        var result: [String] = []
        for option in [spaced.joined(separator: " "), spelled.joined(separator: " "), spaced.joined()]
        where !option.isEmpty && option != name && !result.contains(option) {
            result.append(option)
        }
        return result
    }

    private static let spokenNumbers = ["1": "um", "2": "dois", "3": "três", "4": "quatro", "5": "cinco", "6": "seis",
                                        "7": "sete", "8": "oito", "9": "nove", "10": "dez", "11": "onze", "12": "doze",
                                        "13": "treze", "14": "quatorze", "15": "quinze", "16": "dezesseis",
                                        "17": "dezessete", "18": "dezoito", "19": "dezenove", "20": "vinte"]

    /// Trecho contado em palavras inteiras: "ler" não casa dentro de "alergia".
    private static func has(_ part: [String], in whole: [String]) -> Bool {
        guard !part.isEmpty, part.count <= whole.count else { return false }
        return (0...(whole.count - part.count)).contains { Array(whole[$0..<($0 + part.count)]) == part }
    }

    /// Nome igual vence; sem isso, vale um conter o outro em palavras inteiras.
    public static func find(_ spoken: String, in habits: [Habit]) -> [Habit] {
        let wanted = words(spoken)
        guard !wanted.isEmpty else { return [] }
        let exact = habits.filter { words($0.name).joined() == wanted.joined() }
        if !exact.isEmpty { return exact }
        return habits.filter {
            let name = words($0.name)
            return has(wanted, in: name) || has(name, in: wanted)
        }
    }
}
