#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
private typealias PlatformFont = NSFont
private typealias PlatformColor = NSColor
#else
import UIKit
private typealias PlatformFont = UIFont
private typealias PlatformColor = UIColor
#endif

private extension NSAttributedString.Key {
    /// Onde fica uma caixa `[ ]` (guarda o intervalo).
    static let aeliraBox = NSAttributedString.Key("aelira.box")
    /// Caixa a desenhar no lugar do `[ ]` (guarda se está marcada).
    static let aeliraDrawn = NSAttributedString.Key("aelira.drawn")
    /// Fio divisório a desenhar no lugar do `---`.
    static let aeliraRule = NSAttributedString.Key("aelira.rule")
    /// Nome da nota de um `[[link]]`.
    static let aeliraLink = NSAttributedString.Key("aelira.link")
}

/// Pinta o Markdown no próprio texto: o arquivo continua puro, a tela mostra formatado.
private enum LiveStyle {
    #if os(macOS)
    static let size: CGFloat = 15
    #else
    static let size: CGFloat = 17
    #endif

    static func text(_ size: CGFloat, weight: PlatformFont.Weight = .regular) -> PlatformFont {
        KuroeFonts.font(KuroeFonts.current, size: size, weight: weight)
    }

    /// Com a JetBrains Mono escolhida, o código usa ela também.
    static func mono(_ size: CGFloat, weight: PlatformFont.Weight = .regular) -> PlatformFont {
        KuroeFonts.current == "jetbrains" ? text(size, weight: weight) : .monospacedSystemFont(ofSize: size, weight: weight)
    }

    static func base() -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        paragraph.paragraphSpacing = 5
        return [.font: text(size), .foregroundColor: PlatformColor(TLColor.text),
                .paragraphStyle: paragraph]
    }

    private static func traits(_ font: PlatformFont, italic: Bool) -> PlatformFont {
        #if os(macOS)
        return NSFontManager.shared.convert(font, toHaveTrait: italic ? .italicFontMask : .boldFontMask)
        #else
        var all = font.fontDescriptor.symbolicTraits
        all.insert(italic ? .traitItalic : .traitBold)
        guard let descriptor = font.fontDescriptor.withSymbolicTraits(all) else { return font }
        return UIFont(descriptor: descriptor, size: font.pointSize)
        #endif
    }

    /// `cursor` é nil quando o texto não está sendo editado: aí todos os sinais somem.
    /// O que já está pintado: serve para repintar só o que mudou.
    struct Painted {
        var text: String
        var cursor: NSRange?
        var look: String
    }

    /// Repinta só as linhas que mudaram desde `last`; sem ele (ou com outro tema ou fonte), tudo.
    static func paint(_ storage: NSTextStorage, cursor: NSRange?, last: Painted?) -> Painted {
        // cópia: o `string` do NSTextStorage muda junto com o texto
        let text = String(decoding: Array(storage.string.utf16), as: UTF16.self)
        let now = Painted(text: text, cursor: cursor, look: Appearance.themeID + "|" + KuroeFonts.current)
        if let last, last.look == now.look,
           let regions = MarkdownStyle.dirty(old: last.text, new: text, oldCursor: last.cursor, cursor: cursor) {
            for region in regions { apply(storage, cursor: cursor, region: region) }
        } else {
            apply(storage, cursor: cursor)
        }
        return now
    }

    static func apply(_ storage: NSTextStorage, cursor: NSRange?, region: NSRange? = nil) {
        let text = storage.string
        let ns = text as NSString
        var active: NSRange?
        if let cursor, NSMaxRange(cursor) <= ns.length { active = ns.lineRange(for: cursor) }
        storage.beginEditing()
        storage.setAttributes(base(), range: region ?? NSRange(location: 0, length: ns.length))
        let faint = PlatformColor(TLColor.faint)

        func font(at location: Int) -> PlatformFont {
            storage.attribute(.font, at: location, effectiveRange: nil) as? PlatformFont ?? LiveStyle.text(size)
        }
        func hide(_ range: NSRange) {
            let editing = active.map { range.location >= $0.location && range.location < NSMaxRange($0) } ?? false
            if editing {
                storage.addAttribute(.foregroundColor, value: faint, range: range)
            } else {
                storage.addAttributes([.font: PlatformFont.systemFont(ofSize: 0.1), .foregroundColor: PlatformColor.clear], range: range)
            }
        }

        for span in MarkdownStyle.spans(text, in: region) where span.range.length > 0 && NSMaxRange(span.range) <= ns.length {
            let range = span.range
            switch span.kind {
            case .heading(let level):
                let extra: CGFloat = level == 1 ? 11 : level == 2 ? 6 : level == 3 ? 3 : 1
                storage.addAttribute(.font, value: LiveStyle.text(size + extra, weight: .bold), range: range)
                // um título colado no parágrafo de cima ganha respiro
                let line = ns.lineRange(for: range)
                if level <= 3, line.location > 1,
                   !ns.substring(with: ns.lineRange(for: NSRange(location: line.location - 1, length: 0)))
                       .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let style = (base()[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle {
                    style.paragraphSpacingBefore = 12
                    storage.addAttribute(.paragraphStyle, value: style, range: line)
                }
            case .bold:
                storage.addAttribute(.font, value: traits(font(at: range.location), italic: false), range: range)
            case .italic:
                storage.addAttribute(.font, value: traits(font(at: range.location), italic: true), range: range)
            case .strike:
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            case .code:
                storage.addAttributes([.font: mono(size - 1),
                                       .backgroundColor: PlatformColor(TLColor.card2)], range: range)
            case .codeBlock:
                storage.addAttributes([.font: mono(size - 2),
                                       .foregroundColor: PlatformColor(TLColor.muted)], range: range)
            case .quote:
                storage.addAttribute(.foregroundColor, value: PlatformColor(TLColor.muted), range: range)
            case .highlight(let kind):
                storage.addAttribute(.backgroundColor, value: PlatformColor(TLColor.highlight(kind)), range: range)
                storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.thick.rawValue, range: range)
                storage.addAttribute(.underlineColor, value: PlatformColor(TLColor.highlightStripe(kind)), range: range)
            case .link(let name):
                if name.hasPrefix("task:") {
                    // a referência à tarefa não precisa aparecer na leitura
                    hide(NSRange(location: range.location, length: range.length))
                    // e o espaço depois do "]]", que recuava a linha
                    var after = NSMaxRange(range) + 2
                    if after < storage.length, (storage.string as NSString).substring(with: NSRange(location: after, length: 1)) == " " {
                        hide(NSRange(location: after, length: 1))
                        after += 1
                    }
                    // o título fica sublinhado, para o item ligado não parecer um item comum
                    let line = ns.lineRange(for: range)
                    var end = NSMaxRange(line)
                    if end > line.location, ns.substring(with: NSRange(location: end - 1, length: 1)) == "\n" { end -= 1 }
                    if end > after {
                        storage.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue,
                                               .underlineColor: PlatformColor(TLColor.accentText)],
                                              range: NSRange(location: after, length: end - after))
                    }
                } else {
                    storage.addAttributes([.foregroundColor: PlatformColor(TLColor.accentText), .aeliraLink: name], range: range)
                    if Appearance.theme.underlinesLinks {
                        storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                    }
                }
            case .checkbox(let done):
                storage.addAttributes([.font: PlatformFont.monospacedSystemFont(ofSize: size, weight: .bold),
                                       .foregroundColor: PlatformColor(done ? TLColor.ok : TLColor.accentText),
                                       .aeliraBox: NSValue(range: range)], range: range)
                let editing = active.map { range.location >= $0.location && range.location < NSMaxRange($0) } ?? false
                if !editing {
                    // fora da linha do cursor: some o "- " e a caixa é desenhada por cima do "[ ]"
                    if range.location >= 2 {
                        let bullet = NSRange(location: range.location - 2, length: 2)
                        if ["- ", "* ", "+ "].contains((storage.string as NSString).substring(with: bullet)) { hide(bullet) }
                    }
                    storage.addAttributes([.foregroundColor: PlatformColor.clear, .aeliraDrawn: done], range: range)
                }
            case .divider:
                let editing = active.map { range.location >= $0.location && range.location < NSMaxRange($0) } ?? false
                storage.addAttribute(.foregroundColor, value: editing ? faint : PlatformColor.clear, range: range)
                if !editing { storage.addAttribute(.aeliraRule, value: true, range: range) }
            case .marker:
                hide(range)
            case .soft:
                storage.addAttribute(.foregroundColor, value: faint, range: range)
            }
        }
        storage.endEditing()
    }

    static func hit(_ point: CGPoint, layout: NSLayoutManager, container: NSTextContainer,
                    storage: NSTextStorage) -> (box: NSRange?, link: String?) {
        guard storage.length > 0 else { return (nil, nil) }
        let glyph = layout.glyphIndex(for: point, in: container)
        let rect = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard rect.insetBy(dx: -6, dy: -4).contains(point) else { return (nil, nil) }
        let index = layout.characterIndexForGlyph(at: glyph)
        guard index < storage.length else { return (nil, nil) }
        return ((storage.attribute(.aeliraBox, at: index, effectiveRange: nil) as? NSValue)?.rangeValue,
                storage.attribute(.aeliraLink, at: index, effectiveRange: nil) as? String)
    }

    /// Número da linha (a partir de 0) onde está a posição.
    static func line(of location: Int, in text: String) -> Int {
        var count = 0
        var carriage = false
        for unit in text.utf16.prefix(max(0, location)) {
            switch unit {
            case 10: if !carriage { count += 1 }
            case 11, 12, 13, 0x85, 0x2028, 0x2029: count += 1
            default: break
            }
            carriage = unit == 13
        }
        return count
    }
}

private func textWidth(_ container: NSTextContainer) -> CGFloat {
    #if os(macOS)
    return container.containerSize.width
    #else
    return container.size.width
    #endif
}

/// Desenha as caixas de checklist por cima do texto, sem mexer no Markdown.
private final class LiveLayoutManager: NSLayoutManager {
    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage else { return }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        // o fio do `---` acompanha a largura do texto, centrado ou em largura total
        storage.enumerateAttribute(.aeliraRule, in: characters) { value, range, _ in
            guard value != nil else { return }
            let glyphs = self.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard let container = self.textContainer(forGlyphAt: glyphs.location, effectiveRange: nil) else { return }
            let line = self.boundingRect(forGlyphRange: glyphs, in: container)
            let rule = CGRect(x: origin.x, y: origin.y + line.midY, width: textWidth(container), height: 1)
            PlatformColor(TLColor.edge).setFill()
            #if os(macOS)
            rule.fill()
            #else
            UIRectFillUsingBlendMode(rule, .normal)
            #endif
        }
        storage.enumerateAttribute(.aeliraDrawn, in: characters) { value, range, _ in
            guard let done = value as? Bool else { return }
            let glyphs = self.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard let container = self.textContainer(forGlyphAt: glyphs.location, effectiveRange: nil) else { return }
            let text = self.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: origin.x, dy: origin.y)
            let side = LiveStyle.size + 1
            let box = CGRect(x: text.minX + 1, y: text.minY + (min(text.height, side + 5) - side) / 2,
                             width: side, height: side)
            let start = CGPoint(x: box.minX + side * 0.24, y: box.minY + side * 0.53)
            let middle = CGPoint(x: box.minX + side * 0.43, y: box.minY + side * 0.71)
            let end = CGPoint(x: box.minX + side * 0.76, y: box.minY + side * 0.31)
            #if os(macOS)
            let path = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
            let check = NSBezierPath()
            check.move(to: start)
            check.line(to: middle)
            check.line(to: end)
            #else
            let path = UIBezierPath(roundedRect: box, cornerRadius: 4)
            let check = UIBezierPath()
            check.move(to: start)
            check.addLine(to: middle)
            check.addLine(to: end)
            #endif
            if done {
                PlatformColor(TLColor.ok).setFill()
                path.fill()
                PlatformColor(TLColor.card).setStroke()
                check.lineWidth = 2
                check.stroke()
            } else {
                PlatformColor(TLColor.muted).setStroke()
                path.lineWidth = 1.3
                path.stroke()
            }
        }
    }
}

/// O que o editor avisa para a tela da nota.
public struct LiveEditorActions {
    var link: (String) -> Void
    var box: (Int) -> Void
    var cursor: (Int?) -> Void
    /// Guarda a imagem colada e devolve o link; nil recusa.
    var image: ((Data) -> String?)?
    /// `:w` no modo Vim.
    var save: () -> Void
    /// Sugestões do `[[` (texto digitado, máximo de linhas).
    var suggest: (String, Int) -> [LinkSuggest.Item] = { _, _ in [] }
    var create: (String) -> Void = { _ in }
    /// Pode segurar uma ligação para perguntar antes.
    var intercept: (LinkSuggest.Item, @escaping () -> Void) -> Bool = { _, _ in false }
    /// Linhas do editor que viram tarefa.
    var tasks: ([Int]) -> Void = { _ in }
    var undo: () -> Bool = { false }
    /// A pessoa mexeu no texto.
    var typed: () -> Void = {}

    public init(link: @escaping (String) -> Void, box: @escaping (Int) -> Void, cursor: @escaping (Int?) -> Void,
                image: ((Data) -> String?)? = nil, save: @escaping () -> Void = {}) {
        self.link = link
        self.box = box
        self.cursor = cursor
        self.image = image
        self.save = save
    }
}

/// Estado do menu `/`: o editor enche, a lista mostra e devolve a escolha.
@MainActor
final class SlashController: ObservableObject {
    struct State: Equatable {
        var start: Int
        var length: Int
        var query: String
        /// Retângulo da barra, nas coordenadas do editor.
        var caret: CGRect
        /// Espaço livre na janela abaixo e acima do cursor.
        var below: CGFloat
        var above: CGFloat
    }

    @Published var state: State?
    @Published var selected = 0
    /// Preenchido pelo editor: troca `/…` pelo comando escolhido.
    var apply: ((SlashMenu.Command) -> Void)?
    /// Posição do `/` que a pessoa fechou com Esc.
    private var dismissed: Int?

    var items: [SlashMenu.Command] { state.map { SlashMenu.filter($0.query) } ?? [] }
    var open: Bool { !items.isEmpty }

    func update(text: String, cursor: Int?, caret: (Int) -> (rect: CGRect, below: CGFloat, above: CGFloat)) {
        guard let cursor, let found = SlashMenu.query(in: text, cursor: cursor) else {
            dismissed = nil
            if state != nil { state = nil }
            return
        }
        if found.start == dismissed { return }
        let place = caret(found.start)
        let next = State(start: found.start, length: cursor - found.start, query: found.query,
                         caret: place.rect, below: place.below, above: place.above)
        if next.query != state?.query { selected = 0 }
        if next != state { state = next }
    }

    func move(_ step: Int) {
        let count = items.count
        if count > 0 { selected = (selected + step + count) % count }
    }

    func choose(_ index: Int? = nil) {
        let list = items, i = index ?? selected
        guard list.indices.contains(i) else { return }
        apply?(list[i])
        state = nil
    }

    func dismiss() {
        dismissed = state?.start
        state = nil
    }
}

#if os(iOS)
/// No iPhone o `/` é uma fileira de atalhos presa ao teclado: nunca fica atrás dele.
struct SlashBar: View {
    var themed = Themed()
    @ObservedObject var controller: SlashController

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(controller.items.enumerated()), id: \.element.id) { index, command in
                    Button { controller.choose(index) } label: {
                        Label(command.title, systemImage: command.symbol)
                            .font(.callout)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            // o destacado é o que o Enter insere
                            .background(index == controller.selected ? TLColor.card2 : TLColor.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(index == controller.selected ? TLColor.accent : TLColor.edge))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
        }
        .scrollIndicators(.never)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(TLColor.text)
    }
}
#endif

/// Lista do `/`, desenhada junto do cursor, sem barra de rolagem.
struct SlashList: View {
    var themed = Themed()
    @ObservedObject var controller: SlashController

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(controller.items.enumerated()), id: \.element.id) { index, command in
                        Button { controller.choose(index) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: command.symbol).foregroundStyle(TLColor.accentText).frame(width: 22)
                                Text(command.title).font(.callout)
                                Spacer(minLength: 8)
                                Text("/" + command.id).font(.caption).foregroundStyle(TLColor.faint)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: KMetrics.row)
                            .background(index == controller.selected ? TLColor.card2 : .clear,
                                        in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { if $0 { controller.selected = index } }
                        .id(index)
                    }
                }
                .padding(6)
            }
            .scrollIndicators(.never)
            .onChange(of: controller.selected) { _, index in proxy.scrollTo(index) }
        }
        .frame(width: 260, height: min(280, CGFloat(controller.items.count) * KMetrics.row + 12))
        .foregroundStyle(TLColor.text)
        .background(TLColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(TLColor.edge))
        .shadow(color: TLColor.shadow, radius: 12, y: 6)
    }
}

/// O editor com o menu `/` por cima.
struct NoteEditor: View {
    var themed = Themed()
    @Binding var text: String
    var minHeight: CGFloat
    let actions: LiveEditorActions
    @StateObject private var slash = SlashController()
    @StateObject private var assist = AssistController()
    @AppStorage(KuroeFonts.key) private var font = "system"
    #if os(macOS)
    @AppStorage(VimState.key) private var vim = false
    #else
    // o Modo Vim é só do Mac: a preferência antiga é ignorada no iPhone
    private let vim = false
    #endif

    var body: some View {
        #if os(iOS)
        // o menu fica na barra do teclado (ver `AssistBar`)
        editor
        #else
        let state = slash.open ? slash.state : nil
        let height = min(280, CGFloat(slash.items.count) * KMetrics.row + 12)
        // sem lugar embaixo, abre para cima
        let up = state.map { $0.below < height + 8 && $0.above > $0.below } ?? false
        editor
            // abre espaço quando o menu passa do fim do texto
            .frame(minHeight: up ? nil : state.map { $0.caret.maxY + 292 }, alignment: .top)
            .overlay(alignment: .topLeading) {
                if let caret = state?.caret {
                    GeometryReader { geo in
                        SlashList(controller: slash)
                            .offset(x: min(max(0, caret.minX), max(0, geo.size.width - 260)),
                                    y: up ? caret.minY - height - 4 : caret.maxY + 4)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                GeometryReader { geo in AssistOverlay(assist: assist, width: geo.size.width) }
            }
            .zIndex(assist.selection != nil || assist.linkOpen || slash.open ? 2 : 1)
        #endif
    }

    private var editor: some View {
        LiveEditor(text: $text, minHeight: minHeight, actions: actions, slash: slash, assist: assist, font: font, vim: vim)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Escrever direto na nota, sem modo "Editar".
#if os(iOS)
/// Colar imagem no editor.
final class LiveUITextView: UITextView {
    var onImage: ((Data) -> Void)?
    weak var assist: AssistController?

    /// Teclado físico: ⌘⇧↵ e ⌘Z.
    override var keyCommands: [UIKeyCommand]? {
        let combo = ShortcutMap.load().combo(.promoteTask)
        var flags: UIKeyModifierFlags = []
        if combo.command { flags.insert(.command) }
        if combo.shift { flags.insert(.shift) }
        if combo.option { flags.insert(.alternate) }
        if combo.control { flags.insert(.control) }
        let promote = UIKeyCommand(input: combo.key, modifierFlags: flags, action: #selector(promoteLine))
        promote.wantsPriorityOverSystemBehavior = true
        var arrows: [UIKeyCommand] = []
        for (input, down, action) in [(UIKeyCommand.inputDownArrow, true, #selector(arrowDown)),
                                      (UIKeyCommand.inputUpArrow, false, #selector(arrowUp))]
        where onEdgeLine(down: down) && neighbor(down: down) != nil {
            let command = UIKeyCommand(input: input, modifierFlags: [], action: action)
            command.wantsPriorityOverSystemBehavior = true
            arrows.append(command)
        }
        return (super.keyCommands ?? []) + [promote] + arrows
    }

    @objc private func arrowDown() { jump(down: true) }
    @objc private func arrowUp() { jump(down: false) }

    private func onEdgeLine(down: Bool) -> Bool {
        guard selectedRange.length == 0, let caret = selectedTextRange?.start else { return false }
        return abs(caretRect(for: caret).midY - caretRect(for: down ? endOfDocument : beginningOfDocument).midY) < 2
    }

    private func neighbor(down: Bool) -> LiveUITextView? {
        func find(_ view: UIView) -> [LiveUITextView] {
            view.subviews.flatMap { ($0 as? LiveUITextView).map { [$0] } ?? find($0) }
        }
        guard let window else { return nil }
        let others = find(window).filter { $0 !== self }
        let frames = others.map { $0.convert($0.bounds, to: nil) }
        return EditorNeighbor.pick(from: convert(bounds, to: nil), among: frames, down: down).map { others[$0] }
    }

    func jump(down: Bool) {
        guard let next = neighbor(down: down), next.becomeFirstResponder() else { return }
        next.selectedRange = NSRange(location: down ? 0 : (next.text as NSString).length, length: 0)
    }

    @objc private func promoteLine() { _ = assist?.promoteNow() }
    private var pastesImage: Bool {
        let board = UIPasteboard.general
        // com texto junto, o que a pessoa quer colar é o texto
        return onImage != nil && board.hasImages && !board.contains(pasteboardTypes: ["public.utf8-plain-text"])
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), isFirstResponder, pastesImage { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        let board = UIPasteboard.general
        guard pastesImage, let data = board.data(forPasteboardType: "public.png")
            ?? board.data(forPasteboardType: "public.jpeg") ?? board.image?.pngData() else {
            super.paste(sender)
            return
        }
        onImage?(data)
    }
}
#endif

public struct LiveEditor {
    var themed = Themed()
    @Binding var text: String
    let minHeight: CGFloat
    let actions: LiveEditorActions
    let slash: SlashController
    let assist: AssistController
    /// Mudou a fonte ou o Vim: o editor se redesenha.
    let font: String
    let vim: Bool
    /// Mudou o tema: o texto é repintado sem recriar o editor.
    let look: String

    @MainActor
    init(text: Binding<String>, minHeight: CGFloat = 320, actions: LiveEditorActions, slash: SlashController,
         assist: AssistController, font: String = "system", vim: Bool = false) {
        self.font = font
        self.vim = vim
        self.look = Appearance.stamp
        self._text = text
        self.minHeight = minHeight
        self.actions = actions
        self.slash = slash
        self.assist = assist
    }

    @MainActor
    fileprivate func connect() {
        assist.search = actions.suggest
        assist.create = actions.create
        assist.intercept = actions.intercept
        assist.promote = actions.tasks
        assist.undo = actions.undo
    }
}

#if os(macOS)
final class LiveTextView: NSTextView {
    var onFocus: (() -> Void)?
    var onTapBox: ((NSRange) -> Void)?
    var onTapLink: ((String) -> Void)?
    var onImage: ((Data) -> Void)?
    /// Modo Vim: devolve true quando a tecla já foi tratada.
    var onKey: ((NSEvent) -> Bool)?
    weak var assist: AssistController?

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText(), onKey?(event) == true { return }
        super.keyDown(with: event)
    }

    /// Imagem na área de transferência: arquivo copiado no Finder ou captura de tela.
    private var pastedImage: Data? {
        let board = NSPasteboard.general
        let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        if let url = urls?.first {
            guard ["png", "jpg", "jpeg", "gif", "heic", "webp", "tiff"].contains(url.pathExtension.lowercased()) else { return nil }
            return try? Data(contentsOf: url)
        }
        // com texto junto, o que a pessoa quer colar é o texto
        if board.string(forType: .string) != nil { return nil }
        return board.data(forType: .png) ?? board.data(forType: .tiff)
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.readablePasteboardTypes + [.png, .tiff, .fileURL]
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), isEditable, pastedImage != nil { return true }
        return super.validateUserInterfaceItem(item)
    }

    override func paste(_ sender: Any?) {
        if let onImage, let data = pastedImage { onImage(data) } else { super.paste(sender) }
    }

    var editingNow: Bool { window?.firstResponder === self }
    /// Botão do mouse apertado: redesenhar agora tiraria o texto de baixo do ponteiro.
    private(set) var selecting = false

    /// A linha vai até a borda do editor: clicar depois do texto leva o cursor ao fim dela.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitContainer()
    }

    func fitContainer() {
        guard let container = textContainer, frame.width > 0, container.containerSize.width != frame.width else { return }
        container.containerSize = NSSize(width: frame.width, height: .greatestFiniteMagnitude)
    }

    private var probes: [(layout: NSLayoutManager, container: NSTextContainer)] = []

    /// Altura do texto numa largura. Outra que não a da tela é medida à parte, num layout que
    /// fica guardado e só refaz o parágrafo editado.
    func textHeight(width: CGFloat) -> CGFloat? {
        guard let layout = layoutManager, let container = textContainer, let storage = textStorage else { return nil }
        if abs(container.containerSize.width - width) < 0.5 {
            layout.ensureLayout(for: container)
            return layout.usedRect(for: container).height
        }
        if let probe = probes.first(where: { abs($0.container.containerSize.width - width) < 0.5 }) {
            probe.layout.ensureLayout(for: probe.container)
            return probe.layout.usedRect(for: probe.container).height
        }
        if probes.count == 2 { storage.removeLayoutManager(probes.removeFirst().layout) }
        let probe = (layout: NSLayoutManager(), container: NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude)))
        probe.container.lineFragmentPadding = container.lineFragmentPadding
        probe.layout.addTextContainer(probe.container)
        storage.addLayoutManager(probe.layout)
        probes.append(probe)
        probe.layout.ensureLayout(for: probe.container)
        return probe.layout.usedRect(for: probe.container).height
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        DispatchQueue.main.async { [weak self] in self?.onFocus?() }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        DispatchQueue.main.async { [weak self] in self?.onFocus?() }
        return ok
    }

    override func mouseDown(with event: NSEvent) {
        if let layout = layoutManager, let container = textContainer, let storage = textStorage {
            var point = convert(event.locationInWindow, from: nil)
            point.x -= textContainerOrigin.x
            point.y -= textContainerOrigin.y
            let hit = LiveStyle.hit(point, layout: layout, container: container, storage: storage)
            if let box = hit.box { onTapBox?(box); return }
            // enquanto se escreve, o link só abre com ⌘
            if let link = hit.link, !editingNow || event.modifierFlags.contains(.command) { onTapLink?(link); return }
        }
        selecting = true
        // só volta depois que o botão é solto
        super.mouseDown(with: event)
        selecting = false
        onFocus?()
    }

    /// Ao escrever no fim da página, a tela acompanha o cursor.
    func followCaret() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, self.editingNow, let window = self.window else { return }
            let caret = self.firstRect(forCharacterRange: self.selectedRange(), actualRange: nil)
            guard caret.height > 0 else { return }
            let local = self.convert(window.convertFromScreen(caret), from: nil)
            self.scrollToVisible(local.insetBy(dx: 0, dy: -48))
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if editingNow, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command, .shift],
           event.charactersIgnoringModifiers?.lowercased() == "h" {
            mark(.focus)
            return true
        }
        if editingNow, let assist {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let pressed = KeyCombo(key, command: flags.contains(.command), shift: flags.contains(.shift),
                                   option: flags.contains(.option), control: flags.contains(.control))
            if pressed.same(as: ShortcutMap.load().combo(.promoteTask)), assist.promoteNow() { return true }
            if pressed.same(as: KeyCombo("z")), assist.undo?() == true { return true }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        if assist?.selection != nil { _ = assist?.dismiss() }
        super.scrollWheel(with: event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self && area.userInfo?["kuroe"] != nil { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: ["kuroe": true]))
    }

    /// "Virar tarefa" também na linha sob o ponteiro.
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard let assist, let layout = layoutManager, let container = textContainer, !string.isEmpty else { return }
        var point = convert(event.locationInWindow, from: nil)
        point.x -= textContainerOrigin.x
        point.y -= textContainerOrigin.y
        let glyph = layout.glyphIndex(for: point, in: container)
        let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        var found: AssistController.Line?
        if point.y >= fragment.minY, point.y <= fragment.maxY {
            let index = layout.characterIndexForGlyph(at: glyph)
            if let number = LineTasks.eligible(string, NSRange(location: index, length: 0)).first,
               let anchor = lineEnd(at: index) {
                found = .init(line: number, rect: anchor)
            }
        }
        if assist.hover != found { assist.hover = found }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        // passar para o botão, que fica por cima, não conta como sair
        if !visibleRect.insetBy(dx: -32, dy: 0).contains(convert(event.locationInWindow, from: nil)) { assist?.hover = nil }
    }

    /// Cursor sem seleção na primeira (ou última) linha na tela.
    func onEdgeLine(down: Bool) -> Bool {
        let range = selectedRange()
        guard range.length == 0 else { return false }
        let edge = NSRange(location: down ? (string as NSString).length : 0, length: 0)
        let caret = firstRect(forCharacterRange: range, actualRange: nil)
        return abs(caret.midY - firstRect(forCharacterRange: edge, actualRange: nil).midY) < 2
    }

    func neighbor(down: Bool) -> LiveTextView? {
        func find(_ view: NSView) -> [LiveTextView] {
            view.subviews.flatMap { ($0 as? LiveTextView).map { [$0] } ?? find($0) }
        }
        // na janela o y cresce para cima: aqui ele é invertido
        func frame(_ view: NSView) -> CGRect {
            let r = view.convert(view.bounds, to: nil)
            return CGRect(x: r.minX, y: -r.maxY, width: r.width, height: r.height)
        }
        guard let root = window?.contentView else { return nil }
        let others = find(root).filter { $0 !== self }
        return EditorNeighbor.pick(from: frame(self), among: others.map(frame), down: down).map { others[$0] }
    }

    /// Entra no editor de baixo pelo começo, ou no de cima pelo fim.
    @discardableResult
    func jump(down: Bool) -> Bool {
        guard let next = neighbor(down: down), window?.makeFirstResponder(next) == true else { return false }
        next.setSelectedRange(NSRange(location: down ? 0 : (next.string as NSString).length, length: 0))
        next.followCaret()
        return true
    }

    /// Fim do texto da linha do arquivo (a última linha na tela, se quebrou). Não depende do ponteiro.
    func lineEnd(at index: Int) -> CGRect? {
        guard let layout = layoutManager else { return nil }
        let ns = string as NSString
        guard index <= ns.length else { return nil }
        var start = 0, end = 0
        ns.getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: index, length: 0))
        guard end > start else { return nil }
        let glyph = layout.glyphIndexForCharacter(at: end - 1)
        return layout.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    func mark(_ kind: Highlight) {
        let range = selectedRange()
        guard range.length > 0 else { return }
        let chosen = (string as NSString).substring(with: range)
        insertText("=={\(kind.rawValue)}\(chosen)==", replacementRange: range)
    }

    @objc func markFromMenu(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let kind = Highlight(rawValue: raw) { mark(kind) }
    }
}

extension LiveEditor: NSViewRepresentable {
    public func makeCoordinator() -> Coordinator { Coordinator(self) }

    public func makeNSView(context: Context) -> NSTextView {
        let view = LiveTextView(frame: .zero)
        _ = view.layoutManager
        view.textContainer?.replaceLayoutManager(LiveLayoutManager())
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.textContainerInset = NSSize(width: 0, height: 6)
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.isVerticallyResizable = false
        view.insertionPointColor = NSColor(TLColor.accentText)
        view.string = text
        view.assist = assist
        connect()
        assist.text = { [weak view] in view?.string ?? "" }
        assist.apply = { [weak view] edit in
            guard let view else { return }
            view.window?.makeFirstResponder(view)
            view.insertText(edit.text, replacementRange: edit.range)
            view.setSelectedRange(edit.selection)
        }
        view.onFocus = { [weak view, coordinator = context.coordinator] in
            if let view { coordinator.restyle(view) }
        }
        view.onTapBox = { [weak view, coordinator = context.coordinator] range in
            guard let view else { return }
            coordinator.parent.actions.box(LiveStyle.line(of: range.location, in: view.string))
        }
        view.onTapLink = { [coordinator = context.coordinator] name in coordinator.parent.actions.link(name) }
        view.onImage = { [weak view, coordinator = context.coordinator] data in
            if let view { coordinator.insert(image: data, in: view) }
        }
        view.onKey = { [weak view, coordinator = context.coordinator] event in
            view.map { coordinator.vimKey(event, in: $0) } ?? false
        }
        context.coordinator.restyle(view)
        smokeEditor(view)
        slash.apply = { [weak view, coordinator = context.coordinator] command in
            if let view { coordinator.run(command, in: view) }
        }
        return view
    }

    public func updateNSView(_ view: NSTextView, context: Context) {
        let restyle = context.coordinator.parent.font != font || context.coordinator.parent.look != look
        context.coordinator.parent = self
        connect()
        if restyle {
            view.insertionPointColor = NSColor(TLColor.accentText)
            context.coordinator.restyle(view)
            view.invalidateIntrinsicContentSize()
        }
        if view.string != text, !view.hasMarkedText() {
            let caret = view.selectedRange()
            let moved = Caret.moved(caret.location, from: view.string, to: text)
            view.string = text
            if view.window?.firstResponder === view { view.setSelectedRange(NSRange(location: moved, length: 0)) }
            assist.hover = nil
            context.coordinator.restyle(view)
            view.invalidateIntrinsicContentSize()
        }
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        // sem largura pedida, a que o texto já tem: medir em outra refaz o texto inteiro duas vezes
        let now = nsView.frame.width > 0 ? nsView.frame.width : 640
        var width = proposal.width ?? now
        if width == 0 { return CGSize(width: 0, height: minHeight) }
        if !width.isFinite || width <= 0 { width = now }
        guard let layout = nsView.layoutManager, let container = nsView.textContainer else { return nil }
        // o SwiftUI sonda larguras que não vai usar: mudar a do texto na tela refaria tudo duas vezes por tecla
        let measured = (nsView as? LiveTextView)?.textHeight(width: width) ?? {
            container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
            layout.ensureLayout(for: container)
            return layout.usedRect(for: container).height
        }()
        let used = measured + nsView.textContainerInset.height * 2 + 24
        return CGSize(width: width, height: max(minHeight, used))
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LiveEditor
        init(_ parent: LiveEditor) { self.parent = parent }

        private var painted: LiveStyle.Painted?

        /// `changed`: só digitação ou cursor. Texto trocado por fora perde a pintura e pede tudo.
        func restyle(_ view: NSTextView, changed: Bool = false) {
            guard !view.hasMarkedText(), (view as? LiveTextView)?.selecting != true,
                  let storage = view.textStorage else { return }
            let editing = view.window?.firstResponder === view
            painted = LiveStyle.paint(storage, cursor: editing ? view.selectedRange() : nil, last: changed ? painted : nil)
            view.typingAttributes = LiveStyle.base()
            parent.actions.cursor(editing ? LiveStyle.line(of: view.selectedRange().location, in: view.string) : nil)
            DispatchQueue.main.async { [weak self, weak view] in
                if let view {
                    self?.slashUpdate(view)
                    self?.assistUpdate(view)
                }
            }
        }

        private func assistUpdate(_ view: NSTextView) {
            let focused = view.window?.firstResponder === view
            parent.assist.update(text: view.string, range: focused ? view.selectedRange() : nil) { range in
                guard let layout = view.layoutManager, let container = view.textContainer else { return EditorPlace() }
                if range.length == 0, let anchor = (view as? LiveTextView)?.lineEnd(at: range.location) {
                    return EditorPlace(rect: anchor)
                }
                let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
                // cursor sem seleção: a linha inteira onde ele está
                if rect.height == 0 { rect = layout.extraLineFragmentRect }
                rect = rect.offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
                let inWindow = view.convert(rect, to: nil)
                let height = view.window?.contentView?.bounds.height ?? 0
                return EditorPlace(rect: rect, below: inWindow.minY, above: height - inWindow.maxY)
            }
        }

        private func slashUpdate(_ view: NSTextView) {
            let range = view.selectedRange()
            let cursor = view.window?.firstResponder === view && range.length == 0 ? range.location : nil
            parent.slash.update(text: view.string, cursor: cursor) { start in
                guard let layout = view.layoutManager, let container = view.textContainer else { return (.zero, 0, 0) }
                let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: start, length: 1), actualCharacterRange: nil)
                let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
                    .offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
                let inWindow = view.convert(rect, to: nil)
                let height = view.window?.contentView?.bounds.height ?? 0
                return (rect, inWindow.minY, height - inWindow.maxY)
            }
        }

        func run(_ command: SlashMenu.Command, in view: NSTextView) {
            guard let state = parent.slash.state, state.start + state.length <= (view.string as NSString).length else { return }
            let new = SlashMenu.replacement(command, in: view.string, start: state.start)
            view.window?.makeFirstResponder(view)
            view.insertText(new.text, replacementRange: NSRange(location: state.start, length: state.length))
            view.setSelectedRange(NSRange(location: state.start + new.caret, length: 0))
        }

        func insert(image data: Data, in view: NSTextView) {
            guard let link = parent.actions.image?(data) else { return }
            let range = view.selectedRange()
            view.insertText(NoteAssets.insertion(link, into: view.string, at: range.location), replacementRange: range)
            // a imagem vira um bloco e o editor se divide: o cursor continua embaixo dela
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak view] in
                if let live = view as? LiveTextView, !live.string.contains(link) { live.jump(down: true) }
            }
        }

        func vimKey(_ event: NSEvent, in view: NSTextView) -> Bool {
            // ⌘K e os outros atalhos seguem normais
            guard parent.vim, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
            let key: String
            switch event.keyCode {
            case 53:
                if parent.slash.open { return false }
                key = VimEngine.escape
            case 36, 76: key = "\n"
            case 51: key = VimEngine.backspace
            case 48, 115...126: return false
            default: key = event.characters ?? ""
            }
            guard let result = VimState.shared.engine.handle(key, text: view.string, cursor: view.selectedRange().location)
            else { return false }
            if let range = result.range { view.insertText(result.replacement, replacementRange: range) }
            view.setSelectedRange(NSRange(location: min(result.cursor, (view.string as NSString).length), length: 0))
            switch result.command {
            case .save: parent.actions.save()
            case .undo: view.undoManager?.undo()
            case nil: break
            }
            return true
        }

        public func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.actions.typed()
            parent.text = view.string
            restyle(view, changed: true)
            view.invalidateIntrinsicContentSize()
            (view as? LiveTextView)?.followCaret()
        }

        public func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, view.string == parent.text else { return }
            DispatchQueue.main.async { [weak self, weak view] in
                if let view { self?.restyle(view, changed: true) }
            }
        }

        public func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
            if parent.slash.open {
                switch selector {
                case #selector(NSResponder.moveUp(_:)): parent.slash.move(-1); return true
                case #selector(NSResponder.moveDown(_:)): parent.slash.move(1); return true
                case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)): parent.slash.choose(); return true
                case #selector(NSResponder.cancelOperation(_:)), #selector(NSTextView.complete(_:)): parent.slash.dismiss(); return true
                default: break
                }
            }
            if parent.assist.linkOpen {
                switch selector {
                case #selector(NSResponder.moveUp(_:)): parent.assist.move(-1); return true
                case #selector(NSResponder.moveDown(_:)): parent.assist.move(1); return true
                case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)): parent.assist.choose(); return true
                default: break
                }
            }
            if selector == #selector(NSResponder.cancelOperation(_:)) || selector == #selector(NSTextView.complete(_:)),
               parent.assist.dismiss() { return true }
            if selector == #selector(NSResponder.moveDown(_:)) || selector == #selector(NSResponder.moveUp(_:)),
               let live = view as? LiveTextView {
                let down = selector == #selector(NSResponder.moveDown(_:))
                return live.onEdgeLine(down: down) && live.jump(down: down)
            }
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            let ns = view.string as NSString
            let cursor = view.selectedRange()
            guard cursor.length == 0 else { return false }
            let lineRange = ns.lineRange(for: cursor)
            let line = ns.substring(with: lineRange).trimmingCharacters(in: .newlines)
            guard cursor.location == lineRange.location + (line as NSString).length,
                  let next = MarkdownStyle.continuation(of: line) else { return false }
            if next.clear {
                view.insertText("", replacementRange: NSRange(location: lineRange.location, length: (line as NSString).length))
            } else {
                view.insertText(next.insert, replacementRange: cursor)
            }
            return true
        }

        public func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
            guard view.selectedRange().length > 0 else { return menu }
            menu.insertItem(.separator(), at: 0)
            for kind in Highlight.allCases.reversed() {
                let item = NSMenuItem(title: "Marca-texto: \(kind.title)", action: #selector(LiveTextView.markFromMenu(_:)),
                                      keyEquivalent: "")
                item.target = view
                item.representedObject = kind.rawValue
                menu.insertItem(item, at: 0)
            }
            return menu
        }
    }
}
#else
/// O texto não rola sozinho: quem rola é a página em volta. Mantém o cursor (ou a seleção) 12 pt
/// acima do teclado, já contando a barra presa a ele. Vale para o texto e para a célula de tabela.
@MainActor
enum KeyboardReveal {
    /// Última moldura do teclado, em coordenadas da tela.
    private static var keyboard: CGRect = .null
    private static weak var editing: UITextView?
    private static var observer: NSObjectProtocol?

    static func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: UIResponder.keyboardDidChangeFrameNotification,
                                                          object: nil, queue: .main) { note in
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            MainActor.assumeIsolated {
                keyboard = frame ?? .null
                if let editing { reveal(editing) }
            }
        }
    }

    static func reveal(_ view: UITextView) {
        start()
        editing = view
        // espera o texto ganhar a altura nova; de novo depois que teclado e barra param de se mexer
        for delay in [0.1, 0.45] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak view] in scroll(to: view) }
        }
    }

    private static func scroll(to view: UITextView?) {
        guard let view, view.isFirstResponder, let range = view.selectedTextRange,
              let window = view.window, let page = page(of: view) else { return }
        var rect = view.caretRect(for: range.end)
        let both = rect.union(view.caretRect(for: range.start))
        var visible = page.convert(page.bounds, to: window)
        let top = visible.minY + page.adjustedContentInset.top
        var bottom = visible.maxY - page.adjustedContentInset.bottom
        if !keyboard.isNull {
            let inWindow = window.convert(keyboard, from: window.screen.coordinateSpace)
            if inWindow.minY < window.bounds.maxY { bottom = min(bottom, inWindow.minY) }
        }
        // o topo real da barra presa ao teclado, que pode passar da moldura informada
        if let bar = view.inputAccessoryView, bar.window != nil, bar.bounds.height > 0 {
            let top = bar.convert(bar.bounds, to: nil).minY
            if top > visible.minY { bottom = min(bottom, top) }
        }
        bottom -= 12
        // a seleção inteira quando cabe; senão, o fim dela
        if both.height <= bottom - top { rect = both }
        visible = view.convert(rect, to: window)
        var delta: CGFloat = 0
        if visible.maxY > bottom { delta = visible.maxY - bottom } else if visible.minY < top { delta = visible.minY - top }
        guard abs(delta) > 0.5 else { return }
        var offset = page.contentOffset
        offset.y = max(-page.adjustedContentInset.top, offset.y + delta)
        page.setContentOffset(offset, animated: true)
    }

    /// A rolagem vertical em volta (a da tabela anda só de lado).
    private static func page(of view: UIView) -> UIScrollView? {
        var up = view.superview
        while let next = up {
            if let scroll = next as? UIScrollView, scroll.contentSize.height > scroll.bounds.height + 1 { return scroll }
            up = next.superview
        }
        // nota curta (cabe sem o teclado): vale a rolagem vertical de fora
        up = view.superview
        var outer: UIScrollView?
        while let next = up {
            if let scroll = next as? UIScrollView, scroll.contentSize.width <= scroll.bounds.width + 1 { outer = scroll }
            up = next.superview
        }
        return outer
    }
}

extension LiveEditor: UIViewRepresentable {
    public func makeCoordinator() -> Coordinator { Coordinator(self) }

    public func makeUIView(context: Context) -> UITextView {
        // TextKit 1 montado à mão para desenhar as caixas do checklist
        let storage = NSTextStorage()
        let layout = LiveLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        let view = LiveUITextView(frame: .zero, textContainer: container)
        view.delegate = context.coordinator
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 6, left: 0, bottom: 24, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.smartQuotesType = .no
        view.smartDashesType = .no
        KeyboardReveal.start()
        view.tintColor = UIColor(TLColor.accentText)
        view.text = text
        view.assist = assist
        connect()
        assist.text = { [weak view] in view?.text ?? "" }
        assist.apply = { [weak view, coordinator = context.coordinator] edit in
            guard let view else { return }
            view.textStorage.replaceCharacters(in: edit.range, with: edit.text)
            view.selectedRange = edit.selection
            coordinator.textViewDidChange(view)
        }
        view.onImage = { [weak view, coordinator = context.coordinator] data in
            if let view { coordinator.insert(image: data, in: view) }
        }
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        context.coordinator.restyle(view)
        smokeEditor(view)
        slash.apply = { [weak view, coordinator = context.coordinator] command in
            if let view { coordinator.run(command, in: view) }
        }
        return view
    }

    public func updateUIView(_ view: UITextView, context: Context) {
        let restyle = context.coordinator.parent.font != font || context.coordinator.parent.look != look
        context.coordinator.parent = self
        connect()
        if restyle {
            view.tintColor = UIColor(TLColor.accentText)
            context.coordinator.restyle(view)
            view.invalidateIntrinsicContentSize()
        }
        if view.text != text, view.markedTextRange == nil {
            let moved = Caret.moved(view.selectedRange.location, from: view.text, to: text)
            view.text = text
            if view.isFirstResponder { view.selectedRange = NSRange(location: moved, length: 0) }
            context.coordinator.restyle(view)
            view.invalidateIntrinsicContentSize()
        }
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        var width = proposal.width ?? 360
        if !width.isFinite || width <= 0 { width = 360 }
        // na largura da tela o texto já está quase todo pronto: só o parágrafo editado é refeito
        let height: CGFloat
        if abs(uiView.textContainer.size.width - width) < 0.5 {
            uiView.layoutManager.ensureLayout(for: uiView.textContainer)
            let inset = uiView.textContainerInset
            height = ceil(uiView.layoutManager.usedRect(for: uiView.textContainer).height + inset.top + inset.bottom)
        } else {
            height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        }
        return CGSize(width: width, height: max(minHeight, height))
    }

    @MainActor
    public final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var parent: LiveEditor
        init(_ parent: LiveEditor) { self.parent = parent }

        private var painted: LiveStyle.Painted?

        func restyle(_ view: UITextView, changed: Bool = false) {
            guard view.markedTextRange == nil else { return }
            let editing = view.isFirstResponder
            painted = LiveStyle.paint(view.textStorage, cursor: editing ? view.selectedRange : nil, last: changed ? painted : nil)
            view.typingAttributes = LiveStyle.base()
            parent.actions.cursor(editing ? LiveStyle.line(of: view.selectedRange.location, in: view.text) : nil)
            DispatchQueue.main.async { [weak self, weak view] in
                if let view { self?.slashUpdate(view) }
            }
        }

        private func slashUpdate(_ view: UITextView) {
            let range = view.selectedRange
            let cursor = view.isFirstResponder && range.length == 0 ? range.location : nil
            parent.slash.update(text: view.text, cursor: cursor) { start in
                guard let position = view.position(from: view.beginningOfDocument, offset: start) else { return (.zero, 0, 0) }
                return (view.caretRect(for: position), 0, 0)
            }
            parent.assist.update(text: view.text, range: view.isFirstResponder ? view.selectedRange : nil) { _ in EditorPlace() }
            showBar(on: view)
        }

        private lazy var bar: UIInputView = {
            let bar = UIInputView(frame: CGRect(x: 0, y: 0, width: 0, height: 44), inputViewStyle: .keyboard)
            let host = UIHostingController(rootView: AssistBar(slash: parent.slash, assist: parent.assist))
            host.view.backgroundColor = .clear
            host.view.frame = bar.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            bar.addSubview(host.view)
            barHost = host
            return bar
        }()
        private var barHost: UIViewController?

        private func showBar(on view: UITextView) {
            let assist = parent.assist
            let height: CGFloat = parent.slash.open ? 44
                : assist.linkOpen ? LinkList.height(assist.items.count)
                : assist.selection != nil || assist.cursor != nil ? 44 : 0
            guard height > 0 else {
                if view.inputAccessoryView != nil {
                    view.inputAccessoryView = nil
                    view.reloadInputViews()
                }
                return
            }
            guard view.inputAccessoryView == nil || bar.frame.height != height else { return }
            bar.frame.size.height = height
            view.inputAccessoryView = bar
            view.reloadInputViews()
            // a barra mudou de altura: o cursor volta para cima dela
            KeyboardReveal.reveal(view)
        }

        func run(_ command: SlashMenu.Command, in view: UITextView) {
            guard let state = parent.slash.state, state.start + state.length <= (view.text as NSString).length else { return }
            let new = SlashMenu.replacement(command, in: view.text, start: state.start)
            view.textStorage.replaceCharacters(in: NSRange(location: state.start, length: state.length), with: new.text)
            view.selectedRange = NSRange(location: state.start + new.caret, length: 0)
            textViewDidChange(view)
        }

        private func hit(_ point: CGPoint, _ view: UITextView) -> (box: NSRange?, link: String?) {
            var inside = point
            inside.x -= view.textContainerInset.left
            inside.y -= view.textContainerInset.top
            return LiveStyle.hit(inside, layout: view.layoutManager, container: view.textContainer, storage: view.textStorage)
        }

        @objc func tapped(_ tap: UITapGestureRecognizer) {
            guard let view = tap.view as? UITextView else { return }
            let found = hit(tap.location(in: view), view)
            if let box = found.box {
                parent.actions.box(LiveStyle.line(of: box.location, in: view.text))
            } else if let link = found.link {
                parent.actions.link(link)
            }
        }

        public func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let view = gesture.view as? UITextView else { return false }
            let found = hit(gesture.location(in: view), view)
            return found.box != nil || (found.link != nil && !view.isFirstResponder)
        }

        public func gestureRecognizer(_ gesture: UIGestureRecognizer,
                                      shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UITapGestureRecognizer
        }

        func insert(image data: Data, in view: UITextView) {
            guard let link = parent.actions.image?(data), let range = view.selectedTextRange else { return }
            view.replace(range, withText: NoteAssets.insertion(link, into: view.text, at: view.selectedRange.location))
            textViewDidChange(view)
            // a imagem vira um bloco e o editor se divide: o cursor continua embaixo dela
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak view] in
                if let live = view as? LiveUITextView, !live.text.contains(link) { live.jump(down: true) }
            }
        }

        public func textViewDidChange(_ view: UITextView) {
            parent.actions.typed()
            parent.text = view.text
            restyle(view, changed: true)
            view.invalidateIntrinsicContentSize()
            KeyboardReveal.reveal(view)
        }

        public func textViewDidChangeSelection(_ view: UITextView) {
            KeyboardReveal.reveal(view)
            guard view.text == parent.text else { return }
            DispatchQueue.main.async { [weak self, weak view] in
                if let view { self?.restyle(view, changed: true) }
            }
        }

        public func textViewDidBeginEditing(_ view: UITextView) {
            restyle(view, changed: true)
            KeyboardReveal.reveal(view)
        }
        public func textViewDidEndEditing(_ view: UITextView) { restyle(view, changed: true) }

        public func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText: String) -> Bool {
            guard replacementText == "\n", range.length == 0 else { return true }
            if parent.slash.open {
                parent.slash.choose()
                return false
            }
            if parent.assist.linkOpen {
                parent.assist.choose()
                return false
            }
            let ns = view.text as NSString
            let lineRange = ns.lineRange(for: range)
            let line = ns.substring(with: lineRange).trimmingCharacters(in: .newlines)
            guard range.location == lineRange.location + (line as NSString).length,
                  let next = MarkdownStyle.continuation(of: line) else { return true }
            let target = next.clear ? NSRange(location: lineRange.location, length: (line as NSString).length) : range
            view.textStorage.replaceCharacters(in: target, with: next.insert)
            view.selectedRange = NSRange(location: target.location + (next.insert as NSString).length, length: 0)
            textViewDidChange(view)
            return false
        }

        public func textView(_ view: UITextView, editMenuForTextIn range: NSRange,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.length > 0 else { return UIMenu(children: suggestedActions) }
            let marks = Highlight.allCases.map { kind in
                UIAction(title: kind.title) { [weak self, weak view] _ in
                    guard let view else { return }
                    let chosen = (view.text as NSString).substring(with: range)
                    view.textStorage.replaceCharacters(in: range, with: "=={\(kind.rawValue)}\(chosen)==")
                    self?.textViewDidChange(view)
                }
            }
            return UIMenu(children: [UIMenu(title: "Marca-texto", children: marks)] + suggestedActions)
        }
    }
}
#endif

private func smokeRange(_ text: NSString, from word: String) -> NSRange {
    var range = text.range(of: word)
    if let end = SmokeHarness.string("smokeSelectTo"), text.range(of: end).location != NSNotFound {
        range = NSUnionRange(range, text.range(of: end))
    }
    return range
}

#if os(macOS)
@MainActor private func smokeEditor(_ view: NSTextView) {
    guard SmokeHarness.active,
          SmokeHarness.string("smokeSelect") != nil
          || SmokeHarness.string("smokeCursor") != nil
          || SmokeHarness.string("smokeType") != nil else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak view] in
        guard let view else { return }
        let text = view.string as NSString
        if let word = SmokeHarness.string("smokeSelect"), text.range(of: word).location != NSNotFound {
            view.window?.makeFirstResponder(view)
            view.setSelectedRange(smokeRange(text, from: word))
        }
        if let word = SmokeHarness.string("smokeCursor"), text.range(of: word).location != NSNotFound {
            view.window?.makeFirstResponder(view)
            view.setSelectedRange(NSRange(location: NSMaxRange(text.range(of: word)), length: 0))
        }
        if let typed = SmokeHarness.string("smokeType"), text.length > 0 {
            view.window?.makeFirstResponder(view)
            view.insertText("\n[[" + typed, replacementRange: NSRange(location: text.length, length: 0))
        }
        SmokeHarness.markReady(after: 0.7)
    }
}
#else
@MainActor private func smokeEditor(_ view: UITextView) {
    guard SmokeHarness.active,
          SmokeHarness.string("smokeSelect") != nil
          || SmokeHarness.string("smokeCursor") != nil
          || SmokeHarness.string("smokeType") != nil else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak view] in
        guard let view else { return }
        let text = view.text as NSString
        if let word = SmokeHarness.string("smokeSelect"), text.range(of: word).location != NSNotFound {
            view.becomeFirstResponder()
            view.selectedRange = smokeRange(text, from: word)
        }
        if let word = SmokeHarness.string("smokeCursor"), text.range(of: word).location != NSNotFound {
            view.becomeFirstResponder()
            view.selectedRange = NSRange(location: NSMaxRange(text.range(of: word)), length: 0)
        }
        if let typed = SmokeHarness.string("smokeType"), text.length > 0 {
            view.becomeFirstResponder()
            view.selectedRange = NSRange(location: text.length, length: 0)
            view.insertText("\n[[" + typed)
        }
        SmokeHarness.markReady(after: 0.7)
    }
}
#endif
#endif
