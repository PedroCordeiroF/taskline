#if canImport(SwiftUI)
import SwiftUI

/// Cápsula de tag ou opção: fundo na cor escolhida, ponto de 7 pt e texto sempre na cor do texto.
struct TagPill<Trailing: View>: View {
    var themed = Themed()
    let text: String
    let color: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 6) {
            if color != nil { Circle().fill(TLColor.tagDot(color)).frame(width: 7, height: 7).accessibilityHidden(true) }
            Text(text).lineLimit(1)
            trailing()
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(TLColor.text)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(TLColor.tagFill(color), in: Capsule())
    }
}

extension TagPill where Trailing == EmptyView {
    init(_ text: String, color: String?) { self.init(text: text, color: color, trailing: { EmptyView() }) }
}

/// Seletor das 9 cores + "Sem cor".
struct ColorSwatches: View {
    var themed = Themed()
    let title: String
    let selected: String?
    let note: String
    let pick: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Cor de “\(title)”").font(.system(.title3, design: .serif).weight(.semibold))
                .lineLimit(2).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 8), count: 5), spacing: 8) {
                ForEach(TLPalette.names, id: \.self) { name in
                    Button { pick(name) } label: {
                        Circle().fill(TLColor.tagFill(name))
                            .overlay(Circle().fill(TLColor.tagDot(name)).frame(width: 18, height: 18))
                            .overlay(Circle().strokeBorder(TLColor.accent, lineWidth: selected == name ? 2 : 0))
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(TLPalette.title(name))
                    .accessibilityAddTraits(selected == name ? .isSelected : [])
                }
                Button { pick(nil) } label: {
                    Image(systemName: "xmark").font(.caption)
                        .frame(width: 44, height: 44)
                        .overlay(Circle().strokeBorder(selected == nil ? TLColor.accent : TLColor.edge,
                                                       style: StrokeStyle(lineWidth: selected == nil ? 2 : 1, dash: selected == nil ? [] : [3])))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sem cor")
                .accessibilityAddTraits(selected == nil ? .isSelected : [])
            }
            HStack(spacing: 8) {
                TagPill(title, color: selected)
                Text("\(selected.map(TLPalette.title) ?? "Sem cor") · \(note)")
                    .font(.caption).foregroundStyle(TLColor.muted)
            }
        }
        .foregroundStyle(TLColor.text)
        .padding(20)
        .frame(width: 292)
        #if os(iOS)
        .frame(maxWidth: .infinity)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(TLColor.card)
        #else
        .background(TLColor.card)
        #endif
    }
}

/// Um item com cor editável: tocar abre o seletor.
struct ColorablePill: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let property: String
    let value: String
    var label: String? = nil
    var remove: (() -> Void)? = nil
    @State private var picking = false

    var body: some View {
        TagPill(text: label ?? value, color: studio.colors.color(property, value)) {
            if let remove {
                Button(action: remove) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remover \(label ?? value)")
            }
        }
        .contentShape(Capsule())
        .onTapGesture { picking = true }
        .help("Escolher cor")
        .onAppear {
            if SmokeHarness.string("smokeColor") == value, remove != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    picking = true
                    SmokeHarness.markReady(after: 0.8)
                }
            }
        }
        .accessibilityAction(named: "Escolher cor") { picking = true }
        .popover(isPresented: $picking) {
            ColorSwatches(title: label ?? value, selected: studio.colors.color(property, value),
                          note: property == "tags" ? "vale para todas as notas, neste aparelho" : "vale para esta opção, neste aparelho") {
                studio.setColor($0, property: property, value: value)
                picking = false
            }
        }
    }
}
#endif
