import SwiftUI
import TasklineCore

enum TLLayout {
    static let scrollGutter: CGFloat = 14
    static let blockGap: CGFloat = 4
    static let dockWidth: CGFloat = 76
    static let cardRadius: CGFloat = 22
    static let blockRadius: CGFloat = 16
    static let livingPoints: CGFloat = 2.6
    static let simplePoints: CGFloat = 1.6
    static let inspectorWidth: CGFloat = 340
}

enum Format {
    private static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = .app
        f.dateFormat = pattern
        return f
    }
    private static let clock = formatter("HH:mm")
    private static let weekdayShort = formatter("EEE")
    private static let long = formatter("EEEE, MMMM")
    private static let dayMonth = formatter("dd/MM")

    private static let fullDay = formatter("EEEE, d 'de' MMMM")
    static func longDay(_ day: Day) -> String {
        let text = fullDay.string(from: day.date(minute: 720))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    static func time(_ date: Date) -> String { clock.string(from: date) }
    static func weekday(_ day: Day) -> String { weekdayShort.string(from: day.date(minute: 720)).capitalized }
    static func number(_ day: Day) -> String { String(Int(day.value.suffix(2)) ?? 0) }
    static func monthLine(_ day: Day) -> String {
        let text = long.string(from: day.date(minute: 720))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    static func short(_ day: Day) -> String { dayMonth.string(from: day.date(minute: 720)) }
    static func hours(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : String(format: "%dh%02d", minutes / 60, minutes % 60)
    }
}

extension View {
    func panel(_ radius: CGFloat = TLLayout.cardRadius) -> some View {
        glass(radius)
    }
}

struct PillStyle: ButtonStyle {
    var filled = false
    var onPastel = false

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, filled: filled, onPastel: onPastel)
    }
}

private struct PillBody: View {
    var themed = Themed()
    let configuration: ButtonStyleConfiguration
    let filled: Bool
    let onPastel: Bool

    var body: some View {
        let fill = filled ? (onPastel ? TLColor.ink : TLColor.text) : (onPastel ? Color.white.opacity(0.65) : Color.clear)
        let ink = filled ? (onPastel ? Color.white : TLColor.bg) : (onPastel ? TLColor.ink : TLColor.text)
        return configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(ink)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(filled || onPastel ? Color.clear : TLColor.edge))
            .kFocusRing(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

/// Barra listrada de progresso.
struct StripedBar: View {
    var themed = Themed()
    var fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(TLColor.card2)
                Canvas { context, size in
                    var x = -size.height
                    while x < size.width {
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: size.height))
                        path.addLine(to: CGPoint(x: x + size.height, y: 0))
                        context.stroke(path, with: .color(TLColor.muted), lineWidth: 3)
                        x += 7
                    }
                }
                .frame(width: geo.size.width * min(max(fraction, 0), 1))
                .clipShape(Capsule())
            }
        }
        .frame(height: 8)
    }
}

struct EmptyNote: View {
    var themed = Themed()
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(TLColor.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .overlay(RoundedRectangle(cornerRadius: TLLayout.blockRadius).strokeBorder(TLColor.line, style: StrokeStyle(dash: [5])))
    }
}

struct SectionTitle: View {
    var themed = Themed()
    var text: String
    var count: Int?
    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.system(size: 14, weight: .bold))
            if let count { Text("\(count)").font(.system(size: 12)).foregroundStyle(TLColor.muted) }
        }
        .foregroundStyle(TLColor.text)
    }
}
