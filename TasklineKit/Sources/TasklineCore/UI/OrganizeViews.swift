#if canImport(SwiftUI)
import SwiftUI

/// Favoritas do projeto: mini-cartões com título em serifa e a cor do projeto como identidade.
struct FavoriteStrip: View {
    @ObservedObject var studio: StudioModel
    let docs: [StudioDoc]
    let color: String?

    var body: some View {
        if !docs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("FAVORITAS").font(.caption.weight(.bold)).foregroundStyle(TLColor.muted)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(docs.prefix(6)) { doc in card(doc) }
                        if docs.count > 6 {
                            Text("+\(docs.count - 6)").font(.callout.weight(.semibold)).foregroundStyle(TLColor.muted)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func card(_ doc: StudioDoc) -> some View {
        let shape = RoundedRectangle(cornerRadius: TLShape.card, style: .continuous)
        let tint = TLColor.project(color)
        return ZStack(alignment: .topTrailing) {
            Button { studio.open(doc.id) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(doc.title).font(.system(.title3, design: .serif).weight(.semibold))
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .padding(.trailing, 28)
                    Text(detail(doc)).font(.caption).foregroundStyle(TLColor.muted).lineLimit(1)
                }
                .padding(.leading, 18).padding([.vertical, .trailing], 14)
                .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
                .background {
                    ZStack(alignment: .leading) {
                        TLColor.card
                        LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.02)],
                                       startPoint: .leading, endPoint: .trailing)
                        tint.frame(width: 3)
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(TLColor.line))
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            Button { studio.toggleFavorite(doc.id) } label: {
                Image(systemName: "star.fill").foregroundStyle(TLColor.accentText)
                    .frame(width: 36, height: 36).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(4)
            .accessibilityLabel("Tirar \(doc.title) das favoritas")
        }
        #if os(iOS)
        .frame(width: 200)
        #else
        .frame(width: 250)
        #endif
    }

    private func detail(_ doc: StudioDoc) -> String {
        let links = Markdown.links(doc.body).count
        let kind = doc.isPrivate ? "Só você" : doc.kind.title
        return links == 0 ? kind : "\(kind) · \(links) \(links == 1 ? "link" : "links")"
    }
}

/// Linha de nota com a estrela de favorita no ponteiro.
struct DocRow: View {
    @ObservedObject var studio: StudioModel
    let doc: StudioDoc
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button { studio.open(doc.id) } label: {
                HStack(spacing: 10) {
                    Image(systemName: doc.kind.symbol).foregroundStyle(TLColor.accentText).frame(width: 20)
                    Text(doc.title).font(.callout.weight(.medium)).lineLimit(2)
                    Spacer(minLength: 8)
                    if doc.isPrivate { Chip("Só você", symbol: "lock") }
                    Text(doc.kind.title).font(.caption).foregroundStyle(TLColor.muted)
                }
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            #if os(macOS)
            Button { studio.toggleFavorite(doc.id) } label: {
                Image(systemName: doc.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(doc.isFavorite ? TLColor.accentText : TLColor.faint)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hovering || doc.isFavorite ? 1 : 0)
            .accessibilityLabel(doc.isFavorite ? "Tirar das favoritas" : "Favoritar")
            #else
            if doc.isFavorite {
                Image(systemName: "star.fill").foregroundStyle(TLColor.accentText).accessibilityLabel("Favorita")
            }
            #endif
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button(doc.isFavorite ? "Tirar das favoritas" : "Favoritar",
                   systemImage: doc.isFavorite ? "star.slash" : "star") { studio.toggleFavorite(doc.id) }
        }
    }
}

/// Cápsula de controle da linha de visões.
struct ControlPill: View {
    let text: String
    var symbol: String? = nil
    var active = false
    var chevron = true

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol) }
            Text(text).lineLimit(1)
            if chevron { Image(systemName: "chevron.down").font(.caption2) }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(TLColor.text)
        .padding(.horizontal, 12)
        #if os(iOS)
        .frame(minHeight: 36)
        #else
        .frame(minHeight: 28)
        #endif
        .background(active ? TLColor.accentSoft : TLColor.card2, in: Capsule())
        .overlay(Capsule().strokeBorder(TLColor.edge))
        .contentShape(Capsule())
    }
}

/// Escolha dos filtros; no iPhone também o agrupamento.
struct FilterPanel: View {
    @Binding var prefs: CollectionPrefs
    let facts: [ItemFacts]
    var grouping = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if grouping {
                    section("Agrupar") {
                        ForEach(GroupField.allCases, id: \.self) { field in
                            choice(field.rawValue, on: prefs.group == field) { prefs.group = field }
                        }
                    }
                }
                ForEach(FilterField.allCases, id: \.self) { field in
                    let values = options(field)
                    if !values.isEmpty {
                        section(field.rawValue) {
                            ForEach(values, id: \.self) { value in
                                choice(value, on: prefs.filters[field]?.contains(value) == true) {
                                    prefs.toggle(field, value)
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(TLColor.text)
    }

    /// O que existe no projeto, mais o que já está marcado.
    private func options(_ field: FilterField) -> [String] {
        Array(Set(facts.flatMap(field.values)).union(prefs.filters[field] ?? [])).sorted()
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(TLColor.muted).accessibilityAddTraits(.isHeader)
            TLChipFlow { content() }
        }
    }

    private func choice(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { ControlPill(text: title, symbol: on ? "checkmark" : nil, active: on, chevron: false) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Cabeçalho de grupo que abre e fecha.
struct GroupHeader: View {
    let title: String
    let count: Int
    let collapsed: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: collapsed ? "chevron.right" : "chevron.down").font(.caption2).frame(width: 12)
                Text("\(title) · \(count)").font(.callout.weight(.bold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(TLColor.text)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(collapsed ? "recolhido" : "aberto")
    }
}
#endif
