#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
private enum PlaceStore {
    static let key = "kuroe.places"
    static var all: NotePlaces = UserDefaults.standard.data(forKey: key)
        .flatMap { try? JSONDecoder().decode(NotePlaces.self, from: $0) } ?? NotePlaces() {
        // grava um segundo depois: fechar o app à força não perde a posição
        didSet {
            guard !pending else { return }
            pending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                MainActor.assumeIsolated { save() }
            }
        }
    }
    private static var pending = false

    static func save() {
        pending = false
        if let data = try? JSONEncoder().encode(all) { UserDefaults.standard.set(data, forKey: key) }
    }
}

/// Instantes, em segundos, em que se tenta voltar: blocos e imagens crescem depois de aparecer.
private let retries: [Double] = [0, 0.05, 0.15, 0.4, 0.8]

#if os(macOS)
/// Fica atrás do conteúdo rolável da nota: guarda onde a pessoa estava e volta para lá.
struct ScrollMemory: NSViewRepresentable {
    var themed = Themed()
    let note: String

    func makeNSView(context: Context) -> Probe { Probe(note: note) }
    func updateNSView(_ view: Probe, context: Context) { view.show(note) }
    static func dismantleNSView(_ view: Probe, coordinator: ()) { view.stop() }

    final class Probe: NSView {
        private var note: String
        private var observers: [NSObjectProtocol] = []
        private var restoring = false
        private weak var outer: NSScrollView?

        init(note: String) {
            self.note = note
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                stop()
            } else {
                restoring = true
                DispatchQueue.main.async { [weak self] in self?.start() }
            }
        }

        func show(_ next: String) {
            guard next != note else { return }
            note = next
            restore()
        }

        func stop() {
            if !observers.isEmpty { PlaceStore.save() }
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
        }

        private func start() {
            guard observers.isEmpty, window != nil, let scroll = enclosingScrollView else { return }
            self.outer = scroll
            scroll.contentView.postsBoundsChangedNotifications = true
            let center = NotificationCenter.default
            observers = [
                center.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView,
                                   queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.keepScroll() }
                },
                center.addObserver(forName: NSTextView.didChangeSelectionNotification, object: nil,
                                   queue: .main) { [weak self] notification in
                    let view = notification.object as? NSTextView
                    MainActor.assumeIsolated { self?.keepCaret(view) }
                },
            ]
            restore()
        }

        private func keepScroll() {
            guard !restoring, window != nil, let scroll = outer else { return }
            var place = PlaceStore.all[note] ?? NotePlace(offset: 0)
            place.offset = scroll.contentView.bounds.origin.y
            PlaceStore.all[note] = place
        }

        private func keepCaret(_ view: NSTextView?) {
            guard !restoring, let view, window?.firstResponder === view, let scroll = outer,
                  let index = editors(in: scroll).firstIndex(where: { $0 === view }) else { return }
            var place = PlaceStore.all[note] ?? NotePlace(offset: scroll.contentView.bounds.origin.y)
            place.editor = index
            place.caret = view.selectedRange().location
            PlaceStore.all[note] = place
        }

        private func editors(in view: NSView) -> [LiveTextView] {
            view.subviews.flatMap { child -> [LiveTextView] in
                if let text = child as? LiveTextView { return [text] }
                return editors(in: child)
            }
        }

        private func restore() {
            guard let place = PlaceStore.all[note] else {
                restoring = false
                return
            }
            restoring = true
            let target = note
            var done = false
            var focused = false
            for (step, delay) in retries.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.note == target, !done, let scroll = self.outer,
                          let document = scroll.documentView else { return }
                    if !focused, let index = place.editor, let caret = place.caret {
                        let found = self.editors(in: scroll)
                        if found.indices.contains(index), self.window?.makeFirstResponder(found[index]) == true {
                            found[index].setSelectedRange(NSRange(location: min(caret, found[index].string.utf16.count), length: 0))
                            focused = true
                        }
                    }
                    let room = max(0, document.frame.height - scroll.contentView.bounds.height)
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: min(place.offset, room)))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    if room >= place.offset && step >= 2 || step == retries.count - 1 {
                        done = true
                        self.restoring = false
                    }
                }
            }
        }
    }
}
#else
/// Fica atrás do conteúdo rolável da nota: guarda a rolagem e volta para ela.
/// O cursor não volta no iPhone, para o teclado não subir sozinho.
struct ScrollMemory: UIViewRepresentable {
    var themed = Themed()
    let note: String

    func makeUIView(context: Context) -> Probe { Probe(note: note) }
    func updateUIView(_ view: Probe, context: Context) { view.show(note) }
    static func dismantleUIView(_ view: Probe, coordinator: ()) { view.stop() }

    final class Probe: UIView {
        private var note: String
        private var observation: NSKeyValueObservation?
        private var restoring = false
        private weak var outer: UIScrollView?

        init(note: String) {
            self.note = note
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                stop()
            } else {
                restoring = true
                DispatchQueue.main.async { [weak self] in self?.start() }
            }
        }

        func show(_ next: String) {
            guard next != note else { return }
            note = next
            restore()
        }

        func stop() {
            if observation != nil { PlaceStore.save() }
            observation = nil
        }

        private func start() {
            guard observation == nil, window != nil else { return }
            var parent = superview
            while let view = parent, !(view is UIScrollView) { parent = view.superview }
            guard let scroll = parent as? UIScrollView else { return }
            self.outer = scroll
            observation = scroll.observe(\.contentOffset) { [weak self] scroll, _ in
                MainActor.assumeIsolated {
                    guard let self, !self.restoring, self.window != nil else { return }
                    PlaceStore.all[self.note] = NotePlace(offset: scroll.contentOffset.y + scroll.adjustedContentInset.top)
                }
            }
            restore()
        }

        private func restore() {
            guard let place = PlaceStore.all[note] else {
                restoring = false
                return
            }
            restoring = true
            let target = note
            var done = false
            for (step, delay) in retries.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.note == target, !done, let scroll = self.outer else { return }
                    let inset = scroll.adjustedContentInset
                    let room = max(0, scroll.contentSize.height + inset.top + inset.bottom - scroll.bounds.height)
                    // a pessoa já está arrastando: não puxar a tela da mão dela
                    if !scroll.isDragging {
                        scroll.setContentOffset(CGPoint(x: 0, y: min(place.offset, room) - inset.top), animated: false)
                    }
                    if scroll.isDragging || (room >= place.offset && step >= 2) || step == retries.count - 1 {
                        done = true
                        self.restoring = false
                    }
                }
            }
        }
    }
}
#endif
#endif
