#if canImport(SwiftUI)
import SwiftUI
import WebKit

/// Fundo com as duas luzes do tema: é o que o vidro desfoca.
public struct AmbientBackground: View {
    @Environment(\.colorScheme) private var scheme
    public init() {}

    /// No iPhone as luzes são bem mais fracas, para a base ficar calma (I01).
    private var strength: Double {
        #if os(iOS)
        return scheme == .dark ? 0.12 : 0.055
        #else
        return 0.22
        #endif
    }

    public var body: some View {
        ZStack {
            TLColor.bg
            if Appearance.surface == .glass {
                GeometryReader { geo in
                    ZStack {
                        glow(TLColor.amb1, at: .topLeading, size: geo.size)
                        glow(TLColor.amb2, at: .bottomTrailing, size: geo.size)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func glow(_ color: Color, at point: UnitPoint, size: CGSize) -> some View {
        RadialGradient(colors: [color.opacity(strength), color.opacity(0)], center: point,
                       startRadius: 0, endRadius: max(size.width, size.height) * 0.75)
    }
}

/// Cartão: superfície firme com borda fina. O vidro de verdade fica só no que flutua (`floating`).
private struct Glass: ViewModifier {
    let radius: CGFloat
    let floating: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduce

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if floating, Appearance.surface == .glass, !reduce {
            content
                .background(TLColor.card.opacity(0.35), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(TLColor.edge).allowsHitTesting(false))
        } else {
            content
                .background(shape.fill(TLColor.card).shadow(color: TLColor.shadow, radius: 3, y: 1))
                .overlay(shape.strokeBorder(TLColor.line).allowsHitTesting(false))
        }
    }
}

extension View {
    public func glass(_ radius: CGFloat = TLShape.card, floating: Bool = false) -> some View {
        modifier(Glass(radius: radius, floating: floating))
    }
}

public struct Chip: View {
    private let text: String
    private let symbol: String?
    private let color: Color

    public init(_ text: String, symbol: String? = nil, color: Color = TLColor.muted) {
        self.text = text
        self.symbol = symbol
        self.color = color
    }

    public var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(text).lineLimit(1)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(TLColor.card2, in: Capsule())
        .overlay(Capsule().strokeBorder(TLColor.line))
    }
}

/// Botão em pílula no desenho do tema.
public struct AeliraButtonStyle: ButtonStyle {
    private let filled: Bool
    public init(filled: Bool = false) { self.filled = filled }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(filled ? TLColor.onAccent : TLColor.text)
            .background(filled ? TLColor.accent : TLColor.card2, in: Capsule())
            .overlay(Capsule().strokeBorder(filled ? Color.clear : TLColor.edge))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

/// Medidas compartilhadas dos cartões (M07).
public enum TLShape {
    public static let card: CGFloat = 12
    public static let row: CGFloat = 44
}

/// Fio de 1 px entre cabeçalho e linhas.
public struct Hairline: View {
    public init() {}
    public var body: some View {
        Rectangle().fill(TLColor.line).frame(height: 1).accessibilityHidden(true)
    }
}

/// Título de tela em sans, sem peso exagerado. A serifa fica só no título do dia e da nota (M06).
/// Posição do título da tela: a barra do iPhone mostra o nome pequeno quando ele sobe (I06).
public struct ScreenTitleOffset: PreferenceKey {
    public static let defaultValue: CGFloat = .greatestFiniteMagnitude
    public static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}

extension View {
    public func screenTitle() -> some View {
        font(.largeTitle.weight(.bold)).tracking(-0.5)
            .reportsTitleOffset()
    }

    /// No iPhone, avisa a barra do topo onde o título grande termina.
    public func reportsTitleOffset() -> some View {
        #if os(iOS)
        return background(GeometryReader { geo in
            Color.clear.preference(key: ScreenTitleOffset.self, value: geo.frame(in: .global).maxY)
        })
        #else
        return self
        #endif
    }

    /// Superfície neutra com a barra de 3 pt na cor do projeto (M17, I02).
    public func projectSurface(_ color: Color, radius: CGFloat = TLShape.card, highlight: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(highlight ? TLColor.accentSoft : Color.clear)
            .background(TLColor.card)
            .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 3).allowsHitTesting(false) }
            .clipShape(shape)
            .overlay(shape.strokeBorder(highlight ? TLColor.accent : TLColor.line).allowsHitTesting(false))
    }

    public func serifTitle() -> some View {
        font(.system(.largeTitle, design: .serif, weight: .semibold)).tracking(-0.3)
    }
}

/// Título de seção com conteúdo num cartão.
public struct Card<Content: View>: View {
    private let title: String
    private let count: Int?
    private let spacing: CGFloat
    private let content: Content

    public init(_ title: String, count: Int? = nil, spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(title).font(.headline)
                if let count { Text("\(count)").font(.caption).foregroundStyle(TLColor.muted) }
                Spacer(minLength: 0)
            }
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 16)
            .frame(minHeight: TLShape.row)
            Hairline()
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, 16)
                .padding(.vertical, spacing == 0 ? 2 : 12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(TLColor.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass()
    }
}

/// SVG desenhado pelo WebKit, com scripts desligados.
public struct SVGView {
    let svg: String
    public init(svg: String) { self.svg = svg }

    fileprivate func make() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        return WKWebView(frame: .zero, configuration: config)
    }

    fileprivate var html: String {
        // como imagem: nada dentro do SVG roda nem busca arquivo de fora
        "<meta name='viewport' content='width=device-width'><body style='margin:0;background:#fff'>"
            + "<img style='width:100%;height:100vh;object-fit:contain' src='data:image/svg+xml;base64,"
            + Data(svg.utf8).base64EncodedString() + "'></body>"
    }
}

#if os(iOS)
extension SVGView: UIViewRepresentable {
    public func makeUIView(context: Context) -> WKWebView { make() }
    public func updateUIView(_ view: WKWebView, context: Context) { view.loadHTMLString(html, baseURL: nil) }
}
#else
extension SVGView: NSViewRepresentable {
    public func makeNSView(context: Context) -> WKWebView { make() }
    public func updateNSView(_ view: WKWebView, context: Context) { view.loadHTMLString(html, baseURL: nil) }
}
#endif

/// Pílulas que quebram linha.
struct TLChipFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, frame) in frames(width: bounds.width, subviews: subviews).enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                                  proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        return subviews.map { subview in
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width + spacing
            row = max(row, size.height)
            return frame
        }
    }
}
#endif
