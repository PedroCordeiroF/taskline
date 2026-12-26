import SwiftUI
import TasklineCore
import UIKit
import UserNotifications

enum TLMetrics {
    static let cardRadius: CGFloat = 22
    static let blockRadius: CGFloat = 16
    static let tabBarHeight: CGFloat = 66
    static let trayHeight: CGFloat = 54
    /// Respiro no fim da rolagem para nada ficar atrás da barra e da bandeja.
    static let bottomSpace: CGFloat = 150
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
    private static let long = formatter("EEEE, d 'de' MMMM")
    private static let dayMonth = formatter("dd/MM")

    static func time(_ date: Date) -> String { clock.string(from: date) }
    static func range(_ interval: DateInterval) -> String { time(interval.start) + "–" + time(interval.end) }
    static func weekday(_ day: Day) -> String { weekdayShort.string(from: day.date(minute: 720)).capitalized }
    static func number(_ day: Day) -> String { String(Int(day.value.suffix(2)) ?? 0) }
    static func longDay(_ day: Day) -> String { long.string(from: day.date(minute: 720)).capitalized }
    static func short(_ day: Day) -> String { dayMonth.string(from: day.date(minute: 720)) }
    static func hours(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : String(format: "%dh%02d", minutes / 60, minutes % 60)
    }
}

enum PriorityName {
    static func of(_ priority: Priority) -> String {
        switch priority {
        case .low: return "Baixa"
        case .medium: return "Média"
        case .high: return "Alta"
        }
    }
}

@MainActor
enum Links {
    static func web(_ text: String) {
        if let url = URL(string: text), ["https", "http"].contains(url.scheme ?? "") {
            UIApplication.shared.open(url)
        }
    }

    static func maps(_ place: String) {
        var parts = URLComponents(string: "https://maps.apple.com/")
        parts?.queryItems = [URLQueryItem(name: "q", value: place)]
        if let url = parts?.url { UIApplication.shared.open(url) }
    }

    static func copy(_ text: String) {
        UIPasteboard.general.string = text
    }

    /// Link https de uma reunião: no campo de link, no local ou nas notas.
    static func meetingLink(_ event: LocalEvent) -> String? {
        if let url = event.url, url.scheme == "https" { return url.absoluteString }
        let text = [event.location, event.notes].compactMap { $0 }.joined(separator: " ")
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return matches.compactMap { $0.url }.first { $0.scheme == "https" }?.absoluteString
    }
}

enum Notifications {
    static func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    /// Início de bloco, prazo e "lembrar". O iOS guarda no máximo 64.
    static func schedule(_ snapshot: Snapshot, now: Date = Date()) {
        var planned: [(id: String, title: String, body: String, date: Date)] = []
        for task in snapshot.tasks where task.isOpen {
            if let start = task.scheduledAt {
                planned.append(("start-" + task.id.uuidString, task.title, "Começa agora", start))
            }
            if let due = task.dueDate {
                let parts = (task.dueTime ?? "09:00").split(separator: ":").compactMap { Int($0) }
                let minute = parts.count >= 2 ? parts[0] * 60 + parts[1] : 540
                planned.append(("due-" + task.id.uuidString, task.title, "Vence hoje", due.date(minute: minute)))
            }
            if let remind = task.remindAt {
                planned.append(("remind-" + task.id.uuidString, task.title, "Lembrete", remind))
            }
        }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for item in planned.filter({ $0.date > now }).sorted(by: { $0.date < $1.date }).prefix(60) {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, item.date.timeIntervalSince(now)), repeats: false)
            center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
        }
    }
}

extension View {
    func panel(_ radius: CGFloat = TLMetrics.cardRadius) -> some View {
        background(TLColor.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(TLColor.line))
    }
}

struct PillStyle: ButtonStyle {
    var filled = false
    var onPastel = false

    func makeBody(configuration: Configuration) -> some View {
        let fill = filled ? (onPastel ? TLColor.ink : TLColor.text) : (onPastel ? Color.white.opacity(0.65) : Color.clear)
        let ink = filled ? (onPastel ? Color.white : TLColor.bg) : (onPastel ? TLColor.ink : TLColor.text)
        return configuration.label
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(ink)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(filled || onPastel ? Color.clear : TLColor.edge))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

/// Barra listrada de progresso.
struct StripedBar: View {
    var fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.55))
                Canvas { context, size in
                    var x = -size.height
                    while x < size.width {
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: size.height))
                        path.addLine(to: CGPoint(x: x + size.height, y: 0))
                        context.stroke(path, with: .color(TLColor.ink), lineWidth: 3)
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
    var text: String
    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(TLColor.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .overlay(RoundedRectangle(cornerRadius: TLMetrics.blockRadius)
                .strokeBorder(TLColor.line, style: StrokeStyle(dash: [5])))
    }
}

struct SectionTitle: View {
    var text: String
    var count: Int?
    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.subheadline.weight(.bold))
            if let count { Text("\(count)").font(.footnote).foregroundStyle(TLColor.muted) }
        }
        .foregroundStyle(TLColor.text)
    }
}

/// Etiquetas que quebram linha: nada fica escondido.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let frames = arrange(width: width, subviews: subviews)
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, frame) in arrange(width: bounds.width, subviews: subviews).enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                                  proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        return subviews.map { subview in
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            let frame = CGRect(x: x, y: y, width: min(size.width, width), height: size.height)
            x += size.width + spacing
            row = max(row, size.height)
            return frame
        }
    }
}

private struct BottomEdgeKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Rolagem que avisa quando chega ao fim (serve no iOS 17).
struct TrackedScroll<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    var bottomSpace: CGFloat = TLMetrics.bottomSpace
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { outer in
            ScrollView {
                VStack(spacing: 0) {
                    content()
                    Color.clear
                        .frame(height: bottomSpace)
                        .background(GeometryReader { inner in
                            Color.clear.preference(key: BottomEdgeKey.self,
                                                   value: inner.frame(in: .named("tracked")).maxY)
                        })
                }
            }
            .coordinateSpace(name: "tracked")
            .scrollDisabled(model.drag != nil)
            .onPreferenceChange(BottomEdgeKey.self) { [model, height = outer.size.height] bottom in
                Task { @MainActor in
                    let docked = bottom <= height + 8
                    if model.barDocked != docked { model.barDocked = docked }
                }
            }
        }
    }
}
