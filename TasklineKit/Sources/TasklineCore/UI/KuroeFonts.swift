#if canImport(SwiftUI)
import SwiftUI
import CoreText
#if os(macOS)
import AppKit
typealias KuroeFont = NSFont
#else
import UIKit
typealias KuroeFont = UIFont
#endif

/// Fonte das notas: a escolhida em Aparência, carregada de dentro do app ou importada.
public enum KuroeFonts {
    public static let key = "note.font"

    /// Importadas ficam no aparelho, fora do vault: não vão para o GitHub.
    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KuroeFonts", isDirectory: true)
    }

    private static let registered: Void = {
        var urls = ["ttf", "otf"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: "fonts") ?? [] }
        urls += (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in urls { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
    }()

    private static func postScript(_ url: URL) -> String? {
        let list = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        return list?.first.flatMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
    }

    private static func imported() -> [FontCatalog.Choice] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { url in
            postScript(url).map {
                FontCatalog.Choice(id: "imported:" + url.lastPathComponent,
                                   title: url.deletingPathExtension().lastPathComponent,
                                   detail: "Importada por você", postScript: $0)
            }
        }
    }

    public static var choices: [FontCatalog.Choice] {
        _ = registered
        return FontCatalog.builtIn + imported()
    }

    public static var current: String { UserDefaults.standard.string(forKey: key) ?? "system" }

    /// Copia o arquivo para o app e devolve o identificador da fonte.
    public static func install(_ url: URL) -> String? {
        _ = registered
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), FontCatalog.isFont(data, ext: url.pathExtension),
              (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        let target = folder.appendingPathComponent(url.lastPathComponent)
        CTFontManagerUnregisterFontsForURL(target as CFURL, .process, nil)
        guard (try? data.write(to: target, options: .atomic)) != nil, postScript(target) != nil else { return nil }
        CTFontManagerRegisterFontsForURL(target as CFURL, .process, nil)
        return "imported:" + target.lastPathComponent
    }

    /// A fonte escolhida no tamanho pedido; a do sistema quando não há escolha ou ela sumiu.
    static func font(_ id: String, size: CGFloat, weight: KuroeFont.Weight = .regular) -> KuroeFont {
        let system = KuroeFont.systemFont(ofSize: size, weight: weight)
        if id == "newyork" { return serif(system) }
        guard id != "system", let choice = choices.first(where: { $0.id == id }) else { return system }
        let scaled = size * CGFloat(FontCatalog.scale(id))
        guard let regular = KuroeFont(name: choice.postScript, size: scaled) else { return system }
        guard weight == .bold else { return regular }
        let name = choice.postScript.replacingOccurrences(of: "-Regular", with: "-Bold")
        if name != choice.postScript, let bold = KuroeFont(name: name, size: scaled) { return bold }
        return bold(regular) ?? regular
    }

    private static func serif(_ font: KuroeFont) -> KuroeFont {
        guard let descriptor = font.fontDescriptor.withDesign(.serif) else { return font }
        #if os(macOS)
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
        #else
        return UIFont(descriptor: descriptor, size: font.pointSize)
        #endif
    }

    /// Fonte fora do padrão `-Regular`/`-Bold`: pede o negrito da mesma família, se houver.
    private static func bold(_ font: KuroeFont) -> KuroeFont? {
        #if os(macOS)
        return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.bold), size: font.pointSize)
        #else
        return font.fontDescriptor.withSymbolicTraits(.traitBold).map { UIFont(descriptor: $0, size: font.pointSize) }
        #endif
    }

    static func title(_ id: String) -> Font {
        #if os(macOS)
        let size: CGFloat = 26
        #else
        let size: CGFloat = 28
        #endif
        return Font(font(id, size: size, weight: .bold) as CTFont)
    }
}

/// O título da nota acompanha a fonte escolhida.
struct NoteTitleFont: ViewModifier {
    var themed = Themed()
    @AppStorage(KuroeFonts.key) private var font = "system"

    func body(content: Content) -> some View {
        if FontCatalog.inTitle(font) { content.font(KuroeFonts.title(font)) } else { content.serifTitle() }
    }
}

/// Modo Vim, comum a todos os pedaços do editor: o indicador mostra um estado só.
@MainActor
public final class VimState: ObservableObject {
    public static let shared = VimState()
    public nonisolated static let key = "editor.vim"
    @Published public var engine = VimEngine()
}
#endif
