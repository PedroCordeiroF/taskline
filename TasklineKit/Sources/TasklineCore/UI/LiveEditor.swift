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

    static func base() -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        paragraph.paragraphSpacing = 5
        return [.font: PlatformFont.systemFont(ofSize: size), .foregroundColor: PlatformColor(TLColor.text),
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
    static func apply(_ storage: NSTextStorage, cursor: NSRange?) {
        let text = storage.string
        let ns = text as NSString
        var active: NSRange?
        if let cursor, NSMaxRange(cursor) <= ns.length { active = ns.lineRange(for: cursor) }
        storage.beginEditing()
        storage.setAttributes(base(), range: NSRange(location: 0, length: ns.length))
        let faint = PlatformColor(TLColor.faint)

        func font(at location: Int) -> PlatformFont {
            storage.attribute(.font, at: location, effectiveRange: nil) as? PlatformFont ?? .systemFont(ofSize: size)
        }
        func hide(_ range: NSRange) {
            let editing = active.map { range.location >= $0.location && range.location < NSMaxRange($0) } ?? false
            if editing {
                storage.addAttribute(.foregroundColor, value: faint, range: range)
            } else {
                storage.addAttributes([.font: PlatformFont.systemFont(ofSize: 0.1), .foregroundColor: PlatformColor.clear], range: range)
            }
        }

        for span in MarkdownStyle.spans(text) where span.range.length > 0 && NSMaxRange(span.range) <= ns.length {
            let range = span.range
            switch span.kind {
            case .heading(let level):
                let extra: CGFloat = level == 1 ? 11 : level == 2 ? 6 : level == 3 ? 3 : 1
                storage.addAttribute(.font, value: PlatformFont.systemFont(ofSize: size + extra, weight: .bold), range: range)
            case .bold:
                storage.addAttribute(.font, value: traits(font(at: range.location), italic: false), range: range)
            case .italic:
                storage.addAttribute(.font, value: traits(font(at: range.location), italic: true), range: range)
            case .code:
                storage.addAttributes([.font: PlatformFont.monospacedSystemFont(ofSize: size - 1, weight: .regular),
                                       .backgroundColor: PlatformColor(TLColor.card2)], range: range)
            case .codeBlock:
                storage.addAttributes([.font: PlatformFont.monospacedSystemFont(ofSize: size - 2, weight: .regular),
                                       .foregroundColor: PlatformColor(TLColor.muted)], range: range)
            case .quote:
                storage.addAttribute(.foregroundColor, value: PlatformColor(TLColor.muted), range: range)
            case .highlight(let kind):
                storage.addAttribute(.backgroundColor, value: PlatformColor(TLColor.highlight(kind)), range: range)
            case .link(let name):
                if name.hasPrefix("task:") {
                    // a referência à tarefa não precisa aparecer na leitura
                    hide(NSRange(location: range.location, length: range.length))
                } else {
                    storage.addAttributes([.foregroundColor: PlatformColor(TLColor.accentText), .aeliraLink: name], range: range)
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
        let ns = text as NSString
        return ns.substring(to: min(location, ns.length)).reduce(0) { $0 + ($1.isNewline ? 1 : 0) }
    }
}

/// Desenha as caixas de checklist por cima do texto, sem mexer no Markdown.
private final class LiveLayoutManager: NSLayoutManager {
    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage else { return }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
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

    public init(link: @escaping (String) -> Void, box: @escaping (Int) -> Void, cursor: @escaping (Int?) -> Void) {
        self.link = link
        self.box = box
        self.cursor = cursor
    }
}

/// Escrever direto na nota, sem modo "Editar".
public struct LiveEditor {
    @Binding var text: String
    let minHeight: CGFloat
    let actions: LiveEditorActions

    public init(text: Binding<String>, minHeight: CGFloat = 320, actions: LiveEditorActions) {
        self._text = text
        self.minHeight = minHeight
        self.actions = actions
    }
}

#if os(macOS)
final class LiveTextView: NSTextView {
    var onFocus: (() -> Void)?
    var onTapBox: ((NSRange) -> Void)?
    var onTapLink: ((String) -> Void)?

    var editingNow: Bool { window?.firstResponder === self }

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
        super.mouseDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if editingNow, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command, .shift],
           event.charactersIgnoringModifiers?.lowercased() == "h" {
            mark(.focus)
            return true
        }
        return super.performKeyEquivalent(with: event)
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
        view.onFocus = { [weak view, coordinator = context.coordinator] in
            if let view { coordinator.restyle(view) }
        }
        view.onTapBox = { [weak view, coordinator = context.coordinator] range in
            guard let view else { return }
            coordinator.parent.actions.box(LiveStyle.line(of: range.location, in: view.string))
        }
        view.onTapLink = { [coordinator = context.coordinator] name in coordinator.parent.actions.link(name) }
        context.coordinator.restyle(view)
        return view
    }

    public func updateNSView(_ view: NSTextView, context: Context) {
        context.coordinator.parent = self
        if view.string != text, !view.hasMarkedText() {
            view.string = text
            context.coordinator.restyle(view)
            view.invalidateIntrinsicContentSize()
        }
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        var width = proposal.width ?? 640
        if !width.isFinite || width <= 0 { width = 640 }
        guard let layout = nsView.layoutManager, let container = nsView.textContainer else { return nil }
        container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).height + nsView.textContainerInset.height * 2 + 24
        return CGSize(width: width, height: max(minHeight, used))
    }

    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LiveEditor
        init(_ parent: LiveEditor) { self.parent = parent }

        func restyle(_ view: NSTextView) {
            guard !view.hasMarkedText(), let storage = view.textStorage else { return }
            let editing = view.window?.firstResponder === view
            LiveStyle.apply(storage, cursor: editing ? view.selectedRange() : nil)
            view.typingAttributes = LiveStyle.base()
            parent.actions.cursor(editing ? LiveStyle.line(of: view.selectedRange().location, in: view.string) : nil)
        }

        public func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
            restyle(view)
            view.invalidateIntrinsicContentSize()
        }

        public func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, view.string == parent.text else { return }
            DispatchQueue.main.async { [weak self, weak view] in
                if let view { self?.restyle(view) }
            }
        }

        public func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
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
        let view = UITextView(frame: .zero, textContainer: container)
        view.delegate = context.coordinator
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 6, left: 0, bottom: 24, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.tintColor = UIColor(TLColor.accentText)
        view.text = text
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        context.coordinator.restyle(view)
        if UserDefaults.standard.bool(forKey: "smokeKeyboard") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { view.becomeFirstResponder() }
        }
        return view
    }

    public func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text, view.markedTextRange == nil {
            view.text = text
            context.coordinator.restyle(view)
            view.invalidateIntrinsicContentSize()
        }
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        var width = proposal.width ?? 360
        if !width.isFinite || width <= 0 { width = 360 }
        let fit = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(minHeight, fit.height))
    }

    public final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var parent: LiveEditor
        init(_ parent: LiveEditor) { self.parent = parent }

        func restyle(_ view: UITextView) {
            guard view.markedTextRange == nil else { return }
            let editing = view.isFirstResponder
            LiveStyle.apply(view.textStorage, cursor: editing ? view.selectedRange : nil)
            view.typingAttributes = LiveStyle.base()
            parent.actions.cursor(editing ? LiveStyle.line(of: view.selectedRange.location, in: view.text) : nil)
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

        public func textViewDidChange(_ view: UITextView) {
            parent.text = view.text
            restyle(view)
            view.invalidateIntrinsicContentSize()
        }

        public func textViewDidChangeSelection(_ view: UITextView) {
            guard view.text == parent.text else { return }
            DispatchQueue.main.async { [weak self, weak view] in
                if let view { self?.restyle(view) }
            }
        }

        public func textViewDidBeginEditing(_ view: UITextView) { restyle(view) }
        public func textViewDidEndEditing(_ view: UITextView) { restyle(view) }

        public func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText: String) -> Bool {
            guard replacementText == "\n", range.length == 0 else { return true }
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
#endif
