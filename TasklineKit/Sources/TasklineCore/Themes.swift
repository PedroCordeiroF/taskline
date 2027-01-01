import Foundation

/// Cor em RRGGBBAA, sem depender de SwiftUI (dá para testar em qualquer máquina).
public struct RGBA: Hashable, Sendable {
    public var r, g, b, a: Double
    public init(_ hex: UInt32) {
        r = Double((hex >> 24) & 0xFF) / 255
        g = Double((hex >> 16) & 0xFF) / 255
        b = Double((hex >> 8) & 0xFF) / 255
        a = Double(hex & 0xFF) / 255
    }
    /// A cor vista por cima de um fundo opaco.
    public func over(_ base: RGBA) -> RGBA {
        var out = self
        out.r = r * a + base.r * (1 - a)
        out.g = g * a + base.g * (1 - a)
        out.b = b * a + base.b * (1 - a)
        out.a = 1
        return out
    }
    private var luminance: Double {
        func line(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * line(r) + 0.7152 * line(g) + 0.0722 * line(b)
    }
    /// Razão de contraste da WCAG (1 a 21).
    public static func contrast(_ x: RGBA, _ y: RGBA) -> Double {
        let a = x.luminance, b = y.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
    /// Aproxima do preto ou do branco até atingir o contraste pedido sobre o fundo.
    public func readable(on base: RGBA, ratio: Double) -> RGBA {
        if Self.contrast(self, base) >= ratio { return self }
        let target = RGBA.contrast(RGBA(0xFFFFFFFF), base) > RGBA.contrast(RGBA(0x000000FF), base) ? 1.0 : 0.0
        var out = self
        for _ in 0..<40 {
            out.r += (target - out.r) * 0.08
            out.g += (target - out.g) * 0.08
            out.b += (target - out.b) * 0.08
            if Self.contrast(out, base) >= ratio { break }
        }
        return out
    }
}

public struct ThemePalette: Hashable, Sendable {
    public var bg, side, s1, s2, s3, tx, tx2, tx3, acc, onAcc, accText, accEdge, accSoft, line, line2, amb1, amb2: UInt32
    public var ok, warn, bad, info, ai, hlA, hlAE, hlW, hlWE, hlP, hlPE, hlN, hlNE: UInt32

    /// Estado (ok, atenção, erro, info, IA) sempre legível sobre o cartão (AA 4,5:1).
    public func status(_ color: UInt32) -> RGBA { RGBA(color).readable(on: RGBA(s1), ratio: 4.5) }
}

public struct AeliraTheme: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var subtitle: String
    public var dots: [UInt32]
    public var dark: ThemePalette
    public var light: ThemePalette
    /// No Sumi o destaque é a própria tinta: só o sublinhado separa o link do texto.
    public var underlinesLinks: Bool { id == "sumi" }
}

/// Os quatro marca-textos. A letra é o que vai no arquivo: `=={a}trecho==`.
public enum Highlight: String, CaseIterable, Codable, Sendable {
    case focus = "a", attention = "w", positive = "p", note = "n"
    public var title: String {
        switch self {
        case .focus: return "Destaque"
        case .attention: return "Atenção"
        case .positive: return "Positivo"
        case .note: return "Nota"
        }
    }
}

extension ThemePalette {
    /// Fundo do marca-texto: o token do tema misturado no fundo, mais forte no escuro.
    public func highlightFill(_ kind: Highlight, dark: Bool) -> RGBA {
        let token: UInt32, amount: Double
        switch kind {
        case .focus: (token, amount) = (acc, dark ? 0.32 : 0.22)
        case .attention: (token, amount) = (warn, dark ? 0.28 : 0.22)
        case .positive: (token, amount) = (ok, dark ? 0.26 : 0.20)
        case .note: (token, amount) = (tx, dark ? 0.14 : 0.09)
        }
        var top = RGBA(token)
        top.a = amount
        return top.over(RGBA(bg))
    }

    /// Filete de baixo: diz qual é o marca-texto também onde o fundo é discreto.
    public func highlightStripe(_ kind: Highlight) -> RGBA {
        switch kind {
        case .focus: return status(accText)
        case .attention: return status(warn)
        case .positive: return status(ok)
        case .note: return RGBA(tx2)
        }
    }
}

public enum SurfaceStyle: String, CaseIterable, Sendable {
    case glass, solid
    public var title: String { self == .glass ? "Vidro" : "Sólido" }
}

public enum ThemeCatalog {
    public static let fallbackID = "blue"
    /// Temas que saíram: quem usava passa para o mais parecido.
    public static let retired = ["monokai": "gruvbox", "amberink": "kintsugi",
                                 "deepnavy": "nightowl", "voltgraphite": "lime"]

    public static func canonical(_ id: String?) -> String {
        guard let id else { return fallbackID }
        let current = retired[id] ?? id
        return all.contains { $0.id == current } ? current : fallbackID
    }

    public static func theme(_ id: String?) -> AeliraTheme {
        let wanted = canonical(id)
        return all.first { $0.id == wanted }!
    }

    /// Busca por nome sem ligar para acento ou caixa; quem começa com o texto vem antes.
    public static func search(_ query: String) -> [AeliraTheme] {
        func fold(_ text: String) -> String {
            text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
        }
        let wanted = fold(query.trimmingCharacters(in: .whitespaces))
        guard !wanted.isEmpty else { return all }
        let starts = all.filter { fold($0.name).hasPrefix(wanted) }
        return starts + all.filter { fold($0.name).contains(wanted) && !fold($0.name).hasPrefix(wanted) }
    }
}

/// Aparência escolhida neste aparelho (tema e vidro). Claro/escuro segue o `ThemeChoice` de cada app.
public enum Appearance {
    private static let themeKey = "aelira.theme", surfaceKey = "aelira.surface"
    public static var themeID: String = ThemeCatalog.canonical(UserDefaults.standard.string(forKey: themeKey)) {
        didSet { UserDefaults.standard.set(themeID, forKey: themeKey); theme = ThemeCatalog.theme(themeID) }
    }
    public static var surface: SurfaceStyle = SurfaceStyle(rawValue: UserDefaults.standard.string(forKey: surfaceKey) ?? "") ?? .glass {
        didSet { UserDefaults.standard.set(surface.rawValue, forKey: surfaceKey) }
    }
    public private(set) static var theme: AeliraTheme = ThemeCatalog.theme(themeID)
    /// Muda quando a aparência muda; as telas usam como identidade para redesenhar.
    public static var stamp: String { themeID + "." + surface.rawValue }
}

extension ThemePalette {
    /// Trinta cores em RRGGBBAA, na ordem dos campos (formato curto: o compilador agradece).
    init(_ text: String) {
        let v = text.split(separator: " ").map { UInt32($0, radix: 16) ?? 0 }
        precondition(v.count == 30, "tema incompleto")
        self.init(bg: v[0], side: v[1], s1: v[2], s2: v[3], s3: v[4], tx: v[5], tx2: v[6], tx3: v[7], acc: v[8],
                  onAcc: v[9], accText: v[10], accEdge: v[11], accSoft: v[12], line: v[13], line2: v[14], amb1: v[15],
                  amb2: v[16], ok: v[17], warn: v[18], bad: v[19], info: v[20], ai: v[21], hlA: v[22], hlAE: v[23],
                  hlW: v[24], hlWE: v[25], hlP: v[26], hlPE: v[27], hlN: v[28], hlNE: v[29])
    }
}
