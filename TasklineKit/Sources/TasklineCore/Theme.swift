import Foundation

/// Paleta oficial "Atual": nove pastéis cheios. `projects.color` guarda um destes nomes.
public enum TLPalette {
    public static let names = ["blue", "lilac", "pink", "mint", "peach", "aqua", "coral", "lime", "slate"]
    public static let hex: [String: UInt32] = [
        "blue": 0xA9CCFF, "lilac": 0xC9BBFF, "pink": 0xFFB2DF, "mint": 0xAEEAC6, "peach": 0xFFC4A3,
        "aqua": 0x9FE6E6, "coral": 0xFFAAA5, "lime": 0xD6E89A, "slate": 0xD3D6E4,
    ]
}

#if canImport(SwiftUI)
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

private func tl(_ dark: UInt32, _ light: UInt32) -> Color {
    func parts(_ hex: UInt32) -> (CGFloat, CGFloat, CGFloat) {
        (CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255)
    }
    #if canImport(UIKit)
    return Color(uiColor: UIColor { traits in
        let c = parts(traits.userInterfaceStyle == .dark ? dark : light)
        return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
    })
    #else
    return Color(nsColor: NSColor(name: nil) { appearance in
        let c = parts(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
    })
    #endif
}

public enum TLColor {
    public static let bg = tl(0x101116, 0xECEEF2)
    public static let dock = tl(0x181920, 0xFAFBFC)
    public static let card = tl(0x1A1B22, 0xFFFFFF)
    public static let card2 = tl(0x24262F, 0xF0F1F5)
    public static let text = tl(0xF3F4F8, 0x15161B)
    public static let muted = tl(0xA8ABB9, 0x555965)
    public static let line = tl(0x2E303B, 0xDDE0E7)
    public static let edge = tl(0x6B6F80, 0x868B99)
    public static let ink = tl(0x17181D, 0x17181D)
    public static let butter = tl(0xFFE9A3, 0xFFE9A3)
    public static let red = tl(0xC0362C, 0xC0362C)
    public static let nowMarker = tl(0xB3261E, 0xB3261E)

    public static func project(_ name: String?) -> Color {
        let value = TLPalette.hex[name ?? ""] ?? TLPalette.hex["slate"]!
        return tl(value, value)
    }
}
#endif
