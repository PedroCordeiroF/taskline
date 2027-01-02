import Foundation

/// Cores de projeto: nove pastéis cheios. `projects.color` guarda um destes nomes.
public enum TLPalette {
    public static let names = ["blue", "lilac", "pink", "mint", "peach", "aqua", "coral", "lime", "slate"]
    public static let hex: [String: UInt32] = [
        "blue": 0xA9CCFF, "lilac": 0xC9BBFF, "pink": 0xFFB2DF, "mint": 0xAEEAC6, "peach": 0xFFC4A3,
        "aqua": 0x9FE6E6, "coral": 0xFFAAA5, "lime": 0xD6E89A, "slate": 0xD3D6E4,
    ]

    /// Nome da cor em português, para menus e acessibilidade.
    public static func title(_ name: String) -> String {
        ["blue": "Azul", "lilac": "Lilás", "pink": "Rosa", "mint": "Menta", "peach": "Pêssego",
         "aqua": "Água", "coral": "Coral", "lime": "Lima", "slate": "Ardósia"][name] ?? "Sem cor"
    }
}

#if canImport(SwiftUI)
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Avisa que o tema ou o vidro mudaram.
public final class LookSignal: ObservableObject, @unchecked Sendable {
    public static let shared = LookSignal()
    @Published public var stamp = Appearance.stamp
}

/// As cores do tema são lidas no desenho: toda tela declara `var themed = Themed()` para
/// se redesenhar na troca, sem ser recriada (rolagem, foco e o texto digitado ficam).
public struct Themed: DynamicProperty, Equatable {
    @ObservedObject private var look = LookSignal.shared
    public init() {}
    public static func == (_: Themed, _: Themed) -> Bool { true }
}

private func tl(_ dark: RGBA, _ light: RGBA) -> Color {
    #if canImport(UIKit)
    return Color(uiColor: UIColor { traits in
        let c = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(red: c.r, green: c.g, blue: c.b, alpha: c.a)
    })
    #else
    return Color(nsColor: NSColor(name: nil) { appearance in
        let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a)
    })
    #endif
}

private func tl(_ dark: UInt32, _ light: UInt32) -> Color { tl(RGBA(dark << 8 | 0xFF), RGBA(light << 8 | 0xFF)) }

private func theme(_ pick: (ThemePalette) -> UInt32) -> Color {
    tl(RGBA(pick(Appearance.theme.dark)), RGBA(pick(Appearance.theme.light)))
}

private func status(_ pick: (ThemePalette) -> UInt32) -> Color {
    let dark = Appearance.theme.dark, light = Appearance.theme.light
    return tl(dark.status(pick(dark)), light.status(pick(light)))
}

/// Cores do tema escolhido (19 temas em `ThemeData.swift`), com claro e escuro automáticos.
public enum TLColor {
    public static var bg: Color { theme { $0.bg } }
    public static var dock: Color { theme { $0.side } }
    public static var card: Color { theme { $0.s1 } }
    public static var card2: Color { theme { $0.s2 } }
    public static var card3: Color { theme { $0.s3 } }
    public static var text: Color { theme { $0.tx } }
    public static var muted: Color { theme { $0.tx2 } }
    public static var faint: Color { theme { $0.tx3 } }
    public static var line: Color { theme { $0.line } }
    public static var edge: Color { theme { $0.line2 } }
    public static var accent: Color { theme { $0.acc } }
    public static var onAccent: Color { theme { $0.onAcc } }
    public static var accentText: Color { status { $0.accText } }
    public static var accentSoft: Color { theme { $0.accSoft } }
    public static var amb1: Color { theme { $0.amb1 } }
    public static var amb2: Color { theme { $0.amb2 } }
    public static var ok: Color { status { $0.ok } }
    public static var warn: Color { status { $0.warn } }
    public static var bad: Color { status { $0.bad } }
    public static var info: Color { status { $0.info } }
    public static var ai: Color { status { $0.ai } }
    public static let ink = tl(0x17181D, 0x17181D)
    public static let butter = tl(0xFFE9A3, 0xFFE9A3)
    public static let red = tl(0xC0362C, 0xC0362C)
    public static let nowMarker = tl(0xB3261E, 0xB3261E)
    /// Sombra dos cartões: só no claro.
    public static var shadow: Color { tl(RGBA(0x00000000), RGBA(0x0000000F)) }

    public static func highlight(_ kind: Highlight) -> Color {
        tl(Appearance.theme.dark.highlightFill(kind, dark: true),
           Appearance.theme.light.highlightFill(kind, dark: false))
    }

    public static func highlightStripe(_ kind: Highlight) -> Color {
        tl(Appearance.theme.dark.highlightStripe(kind), Appearance.theme.light.highlightStripe(kind))
    }

    /// Fundo da tag: a cor nomeada misturada com a superfície do tema (42% no claro, 20% no escuro).
    public static func tagFill(_ name: String?) -> Color {
        guard let hex = TLPalette.hex[name ?? ""] else { return card2 }
        let color = RGBA(hex << 8 | 0xFF)
        func mixed(_ base: UInt32, _ amount: Double) -> RGBA {
            var top = color
            top.a = amount
            return top.over(RGBA(base))
        }
        return tl(mixed(Appearance.theme.dark.s1, 0.20), mixed(Appearance.theme.light.s1, 0.42))
    }

    /// Ponto da tag: no claro leva 60% da cor do texto para manter o contraste.
    public static func tagDot(_ name: String?) -> Color {
        guard let hex = TLPalette.hex[name ?? ""] else { return faint }
        var top = RGBA(hex << 8 | 0xFF)
        top.a = 0.40
        let light = top.over(RGBA(Appearance.theme.light.tx))
        return tl(RGBA(hex << 8 | 0xFF), light)
    }

    public static func swatch(_ rgba: UInt32) -> Color { tl(RGBA(rgba), RGBA(rgba)) }

    public static func project(_ name: String?) -> Color {
        let value = TLPalette.hex[name ?? ""] ?? TLPalette.hex["slate"]!
        return tl(value, value)
    }
}
#endif
