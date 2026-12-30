#if canImport(SwiftUI)
import SwiftUI

/// Abas das notas abertas, no Mac: faixa fina acima da nota, só quando há mais de uma.
public struct NoteTabsBar: View {
    @AppStorage(ShortcutMap.key) private var shortcuts = ""
    @ObservedObject private var studio: StudioModel

    public init(studio: StudioModel) { self.studio = studio }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(studio.tabs.ids, id: \.self) { tab($0).id($0) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.never)
            .onChange(of: studio.openDoc) { _, id in if let id { proxy.scrollTo(id) } }
        }
        .frame(height: 34)
        .background(TLColor.bg)
        .overlay(alignment: .bottom) { Hairline() }
        .background { keys }
    }

    private func tab(_ id: String) -> some View {
        let active = studio.openDoc == id
        let title = studio.doc(id)?.title ?? id
        return HStack(spacing: 2) {
            Button { studio.open(id) } label: {
                Text(title)
                    .font(.system(size: 12, weight: active ? .bold : .medium))
                    .foregroundStyle(active ? TLColor.text : TLColor.muted)
                    .lineLimit(1)
                    .frame(maxWidth: 180)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.leading, 10)
                    .frame(height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? .isSelected : [])
            Button { studio.closeTab(id) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(TLColor.faint)
                    .frame(width: 22, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fechar aba \(title)")
        }
        .background(active ? TLColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(active ? TLColor.edge : Color.clear))
    }

    /// Fechar a aba e passar para a próxima ou a anterior (⌘W, ⌘⇧] e ⌘⇧[ por padrão).
    private var keys: some View {
        Group {
            Button("Fechar aba") { if let id = studio.openDoc { studio.closeTab(id) } }
                .kShortcut(.closeTab, ShortcutMap(stored: shortcuts))
            Button("Próxima aba") { studio.stepTab(1) }.kShortcut(.nextTab, ShortcutMap(stored: shortcuts))
            Button("Aba anterior") { studio.stepTab(-1) }.kShortcut(.previousTab, ShortcutMap(stored: shortcuts))
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

#if os(iOS)
/// No iPhone o alternador fica no alto da nota, longe da barra flutuante.
struct NoteTabsMenu: View {
    @ObservedObject var studio: StudioModel

    var body: some View {
        Menu {
            ForEach(studio.tabs.ids, id: \.self) { id in
                Button { studio.open(id) } label: {
                    Label(studio.doc(id)?.title ?? id, systemImage: studio.openDoc == id ? "checkmark" : "doc.text")
                }
            }
            Divider()
            Button("Fechar esta aba", systemImage: "xmark") { if let id = studio.openDoc { studio.closeTab(id) } }
            Button("Fechar as outras", systemImage: "xmark.square") { studio.closeOtherTabs() }
        } label: {
            Text("\(studio.tabs.ids.count)")
                .font(.caption.weight(.bold))
                .frame(width: 24, height: 24)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(TLColor.text, lineWidth: 1.5))
        }
        .accessibilityLabel("\(studio.tabs.ids.count) abas abertas")
    }
}
#endif
#endif
