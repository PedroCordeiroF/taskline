#if canImport(SwiftUI)
import SwiftUI

/// Favoritas do projeto: grade no Mac, lista no iPhone, com a cor do projeto como identidade.
struct FavoriteSection: View {
    @ObservedObject var studio: StudioModel
    let docs: [StudioDoc]
    let color: String?
    @State private var all = false

    private var tint: Color { TLColor.project(color) }

    #if os(iOS)
    private static let limit = 4
    #else
    private static let limit = 6
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if docs.isEmpty {
                HStack(spacing: 10) {
                    KuroeMark(size: 24).foregroundStyle(TLColor.faint)
                    Text("Marque uma nota com a estrela para ela ficar aqui.")
                        .font(.footnote).foregroundStyle(TLColor.muted)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill").foregroundStyle(tint)
                    Text("Favoritas · \(docs.count)")
                }
                .font(.callout.weight(.bold))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                list(all ? docs : Array(docs.prefix(Self.limit)))
                if docs.count > Self.limit {
                    Button(all ? "Ver menos" : "Ver todas (\(docs.count))") { all.toggle() }
                        .buttonStyle(AeliraButtonStyle(.quiet))
                }
            }
        }
    }

    #if os(macOS)
    private func list(_ docs: [StudioDoc]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], alignment: .leading, spacing: 12) {
            ForEach(docs) { doc in card(doc) }
        }
    }

    private func card(_ doc: StudioDoc) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return ZStack(alignment: .topTrailing) {
            Button { studio.open(doc.id) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(doc.title).font(.system(size: 17, weight: .semibold, design: .serif))
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .padding(.trailing, 28)
                    Text(Self.snippet(doc)).font(.system(size: 12)).foregroundStyle(TLColor.muted)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(detail(doc)).font(.caption2).foregroundStyle(TLColor.muted).lineLimit(1)
                }
                .padding(.leading, 16).padding([.vertical, .trailing], 12)
                .frame(maxWidth: .infinity, minHeight: 128, maxHeight: 128, alignment: .topLeading)
                .background {
                    ZStack(alignment: .leading) {
                        TLColor.card
                        tint.opacity(0.16)
                        tint.frame(width: 3)
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(TLColor.line))
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            Button { studio.toggleStar(doc.id) } label: {
                Image(systemName: "star.fill").foregroundStyle(TLColor.accentText)
                    .frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(4)
            .accessibilityLabel("Tirar \(doc.title) das favoritas")
        }
    }

    private func detail(_ doc: StudioDoc) -> String {
        let kind = doc.isPrivate ? "Só você" : doc.kind.title
        guard let date = doc.meta.text("updated").flatMap({ Day(String($0.prefix(10))).readable }) else { return kind }
        return date + " · " + kind
    }
    #else
    private func list(_ docs: [StudioDoc]) -> some View {
        VStack(spacing: 0) {
            ForEach(docs) { doc in
                SwipeToUnfavorite(remove: { studio.toggleStar(doc.id) }) { row(doc) }
                if doc.id != docs.last?.id { Divider() }
            }
        }
        .glass()
    }

    private func row(_ doc: StudioDoc) -> some View {
        Button { studio.open(doc.id) } label: {
            HStack(spacing: 10) {
                tint.frame(width: 3, height: 44).clipShape(Capsule())
                VStack(alignment: .leading, spacing: 3) {
                    Text(doc.title).font(.system(.body, design: .serif, weight: .semibold)).lineLimit(1)
                    Text(Self.snippet(doc)).font(.caption).foregroundStyle(TLColor.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(TLColor.muted)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Tirar das favoritas", systemImage: "star.slash") { studio.toggleStar(doc.id) }
        }
        .accessibilityAction(named: "Tirar das favoritas") { studio.toggleStar(doc.id) }
    }
    #endif

    /// Primeiro texto corrido da nota.
    private static func snippet(_ doc: StudioDoc) -> String {
        for line in doc.body.components(separatedBy: "\n") where !line.hasPrefix("#") {
            let text = Markdown.plain(line.trimmingCharacters(in: CharacterSet(charactersIn: ">-* \t")))
            if !text.isEmpty { return String(text.prefix(160)) }
        }
        return ""
    }
}

#if os(iOS)
/// Deslizar para a esquerda mostra "Tirar" (a lista mora dentro de uma rolagem, sem `List`).
private struct SwipeToUnfavorite<Content: View>: View {
    let remove: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var open = false

    var body: some View {
        HStack(spacing: 0) {
            content().frame(maxWidth: .infinity)
            if open {
                Button {
                    open = false
                    remove()
                } label: {
                    Label("Tirar", systemImage: "star.slash").labelStyle(.iconOnly)
                        .foregroundStyle(TLColor.bg)
                        .frame(width: 72)
                        .frame(maxHeight: .infinity)
                        .background(TLColor.text)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tirar das favoritas")
                .transition(.move(edge: .trailing))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .clipped()
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let x = value.translation.width
            guard abs(x) > abs(value.translation.height) * 2 else { return }
            withAnimation(.snappy) { open = x < 0 }
        })
    }
}
#endif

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
            Button { studio.toggleStar(doc.id) } label: {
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
                   systemImage: doc.isFavorite ? "star.slash" : "star") { studio.toggleStar(doc.id) }
        }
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
