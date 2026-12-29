#if canImport(SwiftUI)
import SwiftUI
import WebKit

/// Fundo com as duas luzes do tema: é o que o vidro desfoca.
public struct AmbientBackground: View {
    public init() {}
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
        RadialGradient(colors: [color.opacity(0.55), color.opacity(0)], center: point,
                       startRadius: 0, endRadius: max(size.width, size.height) * 0.75)
    }
}

private struct Glass: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduce

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if Appearance.surface == .glass, !reduce {
            content
                .background(TLColor.card.opacity(0.55), in: shape)
                .background(.ultraThinMaterial, in: shape)
                // borda especular: clara em cima, some embaixo
                .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.04)],
                                                           startPoint: .top, endPoint: .bottom)).allowsHitTesting(false))
                .overlay(shape.strokeBorder(TLColor.line).allowsHitTesting(false))
        } else {
            content
                .background(TLColor.card, in: shape)
                .overlay(shape.strokeBorder(TLColor.line).allowsHitTesting(false))
        }
    }
}

extension View {
    public func glass(_ radius: CGFloat = 18) -> some View { modifier(Glass(radius: radius)) }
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

/// Título de seção com conteúdo num cartão de vidro.
public struct Card<Content: View>: View {
    private let title: String
    private let count: Int?
    private let content: Content

    public init(_ title: String, count: Int? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(title).font(.headline)
                if let count { Text("\(count)").font(.caption).foregroundStyle(TLColor.muted) }
            }
            .accessibilityAddTraits(.isHeader)
            content
        }
        .foregroundStyle(TLColor.text)
        .padding(16)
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
#endif
