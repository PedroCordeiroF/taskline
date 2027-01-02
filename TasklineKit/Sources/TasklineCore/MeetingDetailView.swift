#if canImport(SwiftUI)
import SwiftUI

/// Ficha de um evento, igual no Mac e no iPhone. Não edita nem apaga nada do Calendário.
public struct MeetingDetailView: View {
    var themed = Themed()
    private let detail: MeetingDetail
    private let join: (String) -> Void
    private let copy: (String) -> Void
    private let maps: (String) -> Void
    private let close: () -> Void

    public init(_ detail: MeetingDetail, join: @escaping (String) -> Void, copy: @escaping (String) -> Void,
                maps: @escaping (String) -> Void, close: @escaping () -> Void) {
        self.detail = detail
        self.join = join
        self.copy = copy
        self.maps = maps
        self.close = close
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(detail.title).font(.title2.weight(.bold)).textSelection(.enabled)
                    VStack(alignment: .leading, spacing: 6) {
                        Label(when, systemImage: "clock")
                        if let name = detail.calendarName { Label(name, systemImage: "calendar") }
                    }
                    .font(.subheadline)
                    if !detail.conflicts.isEmpty { conflict }
                    if let link = detail.link {
                        HStack(spacing: 8) {
                            pill("Entrar", icon: "video", filled: true) { join(link) }
                            pill("Copiar link", icon: "doc.on.doc") { copy(link) }
                        }
                    }
                    if let place = detail.place {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(place, systemImage: detail.address == nil ? "door.left.hand.closed" : "mappin.and.ellipse")
                                .font(.subheadline)
                                .textSelection(.enabled)
                            if let address = detail.address {
                                pill("Abrir no Mapas", icon: "map") { maps(address) }
                            }
                        }
                    }
                    if let notes = detail.notes {
                        Text(verbatim: notes)
                            .font(.footnote)
                            .foregroundStyle(TLColor.muted)
                            .lineLimit(8)
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            HStack {
                Text("Vem do Calendário: só para consulta.").font(.caption).foregroundStyle(TLColor.muted)
                Spacer(minLength: 8)
                pill("Fechar", action: close).keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        #if os(macOS)
        .frame(width: 420, height: 440)
        #endif
        .foregroundStyle(TLColor.text)
        .background(TLColor.card)
    }

    private var when: String {
        let first = Day(date: detail.start)
        let date = MonthText.weekday(first) + ", " + MonthText.short(first)
        if detail.allDay {
            // o fim de um dia inteiro é a virada do dia seguinte
            let last = Day(date: detail.end.addingTimeInterval(-1))
            return last > first ? MonthText.short(first) + " a " + MonthText.short(last) + " · Dia inteiro"
                : date + " · Dia inteiro"
        }
        return date + " · " + MonthText.time(detail.start) + " – " + MonthText.time(detail.end)
    }

    private var conflict: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Conflito")
                .font(.caption.weight(.heavy))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(TLColor.red, in: Capsule())
            Text("Com " + detail.conflicts.joined(separator: ", ")).font(.footnote)
        }
    }

    private func pill(_ title: String, icon: String? = nil, filled: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title).lineLimit(1)
            }
            .font(.footnote.weight(.bold))
            .padding(.horizontal, 14)
            .frame(minHeight: minHeight)
            .foregroundStyle(filled ? TLColor.ink : TLColor.text)
            .background(filled ? TLColor.butter : TLColor.card2, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var minHeight: CGFloat {
        #if os(iOS)
        return 44
        #else
        return 30
        #endif
    }
}
#endif
