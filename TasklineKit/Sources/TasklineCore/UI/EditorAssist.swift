#if canImport(SwiftUI)
import SwiftUI

/// Retângulo no editor e o espaço livre na janela abaixo e acima dele.
struct EditorPlace: Equatable {
    var rect: CGRect = .zero
    var below: CGFloat = 0
    var above: CGFloat = 0
}

/// O que aparece junto do texto: sugestões do `[[`, barra da seleção e "Virar tarefa".
/// O editor enche; as telas mostram e devolvem a escolha.
@MainActor
final class AssistController: ObservableObject {
    struct Link: Equatable {
        var start: Int
        var length: Int
        var query: String
        var place: EditorPlace
    }

    struct Selection: Equatable {
        var range: NSRange
        var place: EditorPlace
        /// Linhas do trecho que podem virar tarefa.
        var tasks: [Int]
    }

    struct Line: Equatable {
        var line: Int
        var rect: CGRect
    }

    #if os(iOS)
    static let limit = 4
    #else
    static let limit = 8
    #endif

    @Published var link: Link?
    @Published var items: [LinkSuggest.Item] = []
    @Published var selected = 0
    @Published var selection: Selection?
    @Published var line: Line?
    /// Cursor do editor em foco, para a barra do teclado formatar sem seleção (iPhone).
    @Published var cursor: NSRange?
    /// Linha sob o ponteiro (Mac).
    @Published var hover: Line?

    /// Preenchidos pela tela da nota.
    var search: ((String, Int) -> [LinkSuggest.Item])?
    var create: ((String) -> Void)?
    /// `true` quando a tela vai perguntar antes; ela chama `insert` se a pessoa confirmar.
    var intercept: ((LinkSuggest.Item, _ insert: @escaping () -> Void) -> Bool)?
    var promote: (([Int]) -> Void)?
    var undo: (() -> Bool)?
    /// Preenchidos pelo editor.
    var apply: ((TextEdit) -> Void)?
    var text: () -> String = { "" }

    private var dismissedLink: Int?
    private var dismissedSelection: NSRange?

    var linkOpen: Bool { link != nil && !items.isEmpty }

    /// `range` é nil quando o editor não está em foco.
    func update(text: String, range: NSRange?, place: (NSRange) -> EditorPlace) {
        let length = (text as NSString).length
        guard let range, NSMaxRange(range) <= length else {
            clear()
            return
        }
        if cursor != range { cursor = range }
        if range.length > 0 {
            set(link: nil)
            set(line: nil)
            if range == dismissedSelection { return }
            let next = Selection(range: range, place: place(range), tasks: LineTasks.eligible(text, range))
            if next != selection { selection = next }
            return
        }
        dismissedSelection = nil
        if selection != nil { selection = nil }
        updateLink(text: text, cursor: range.location, place: place)
        guard !linkOpen, let number = LineTasks.eligible(text, range).first else {
            set(line: nil)
            return
        }
        set(line: Line(line: number, rect: place(NSRange(location: range.location, length: 0)).rect))
    }

    private func updateLink(text: String, cursor: Int, place: (NSRange) -> EditorPlace) {
        guard let found = LinkSuggest.query(in: text, cursor: cursor) else {
            dismissedLink = nil
            set(link: nil)
            return
        }
        if found.start == dismissedLink { return }
        let next = Link(start: found.start, length: cursor - found.start, query: found.query,
                        place: place(NSRange(location: found.start, length: 2)))
        if next.query != link?.query || next.start != link?.start {
            selected = 0
            items = search?(found.query, Self.limit) ?? []
        }
        set(link: next)
    }

    private func set(link value: Link?) {
        if link != value { link = value }
        if value == nil, !items.isEmpty { items = [] }
    }

    private func set(line value: Line?) {
        if line != value { line = value }
    }

    func clear() {
        set(link: nil)
        set(line: nil)
        if selection != nil { selection = nil }
        if cursor != nil { cursor = nil }
    }

    func move(_ step: Int) {
        if !items.isEmpty { selected = (selected + step + items.count) % items.count }
    }

    func choose(_ index: Int? = nil) {
        let i = index ?? selected
        guard let link, items.indices.contains(i) else { return }
        let item = items[i]
        if intercept?(item, { [weak self] in self?.insert(item, at: link) }) == true {
            set(link: nil)
            return
        }
        insert(item, at: link)
    }

    private func insert(_ item: LinkSuggest.Item, at link: Link) {
        if item.kind == .create { create?(item.title) }
        let ns = text() as NSString
        var length = link.length
        // o `/link` já deixa o "]]" depois do cursor
        let end = link.start + length
        if end + 2 <= ns.length, ns.substring(with: NSRange(location: end, length: 2)) == "]]" { length += 2 }
        let cursor = link.start + (item.insert as NSString).length
        apply?(TextEdit(range: NSRange(location: link.start, length: length), text: item.insert,
                        selection: NSRange(location: cursor, length: 0)))
        set(link: nil)
    }

    /// Esc: fecha o que estiver aberto. Falso se não havia nada.
    func dismiss() -> Bool {
        if linkOpen {
            dismissedLink = link?.start
            set(link: nil)
            return true
        }
        if let selection {
            dismissedSelection = selection.range
            self.selection = nil
            return true
        }
        return false
    }

    func wrap(_ open: String, _ close: String) {
        guard let range = selection?.range ?? cursor else { return }
        apply?(TextFormat.wrap(text(), range, open: open, close: close))
    }

    func style(_ style: TextFormat.LineStyle) {
        guard let range = selection?.range ?? cursor else { return }
        apply?(TextFormat.lines(text(), range, style: style))
    }

    /// ⌘⇧↵: a seleção, ou a linha do cursor.
    func promoteNow() -> Bool {
        let lines = selection?.tasks ?? line.map { [$0.line] } ?? []
        guard !lines.isEmpty, let promote else { return false }
        promote(lines)
        return true
    }
}

private extension View {
    /// Camada flutuante: cartão opaco, fio e sombra.
    func floating<S: InsettableShape>(_ shape: S) -> some View {
        background(TLColor.card, in: shape)
            .overlay(shape.strokeBorder(TLColor.edge))
            .shadow(color: TLColor.shadow, radius: 14, y: 6)
    }
}

/// As sugestões do `[[`: até 8 linhas no Mac, 4 no iPhone, sem rolagem.
struct LinkList: View {
    var themed = Themed()
    @ObservedObject var controller: AssistController
    static let width: CGFloat = 320
    #if os(iOS)
    static let row: CGFloat = 44
    #else
    static let row: CGFloat = 36
    #endif

    static func height(_ count: Int) -> CGFloat { CGFloat(count) * row + 12 }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(controller.items.enumerated()), id: \.element.id) { index, item in
                Button { controller.choose(index) } label: { label(item) }
                    .buttonStyle(.plain)
                    .background(index == controller.selected ? TLColor.accentSoft : .clear,
                                in: RoundedRectangle(cornerRadius: 10))
                    .onHover { if $0 { controller.selected = index } }
            }
        }
        .padding(6)
        .foregroundStyle(TLColor.text)
    }

    private func label(_ item: LinkSuggest.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol(item)).foregroundStyle(TLColor.muted).frame(width: 18)
            title(item).font(.callout).lineLimit(1)
            Spacer(minLength: 8)
            Text(item.detail).font(.caption).foregroundStyle(TLColor.muted).lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 10)
        .frame(height: Self.row)
        .contentShape(Rectangle())
    }

    private func symbol(_ item: LinkSuggest.Item) -> String {
        if item.isPrivate { return "lock" }
        switch item.kind {
        case .note: return "doc.text"
        case .project: return "folder"
        case .task: return "checklist"
        case .create: return "plus"
        }
    }

    /// O trecho digitado em negrito.
    private func title(_ item: LinkSuggest.Item) -> Text {
        if item.kind == .create { return Text("Criar nota “\(item.title)”") }
        var text = AttributedString(item.title)
        if let query = controller.link?.query, !query.isEmpty,
           let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].font = .callout.bold()
        }
        return Text(text)
    }
}

/// A barra da seleção, em cápsula e numa linha só.
struct SelectionBar: View {
    var themed = Themed()
    @ObservedObject var controller: AssistController
    private enum Page { case main, style, marks, list }
    @State private var page = Page.main

    #if os(iOS)
    private let side: CGFloat = 44
    #else
    private let side: CGFloat = 30
    #endif

    /// Com seleção, as linhas dela; só com o cursor (iPhone), a linha onde ele está.
    private var tasks: Int { controller.selection?.tasks.count ?? (controller.line == nil ? 0 : 1) }

    var body: some View {
        #if os(iOS)
        // no iPhone rola de lado e a tarefa fica presa à direita
        HStack(spacing: 6) {
            ScrollView(.horizontal) { buttons.padding(.horizontal, 6) }
                .scrollIndicators(.never)
                // some aos poucos na borda, em vez de cortar um ícone ao meio
                .mask(HStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 20)
                })
                .floating(Capsule())
            if tasks > 0 { taskButton }
        }
        .padding(.horizontal, 8)
        #else
        HStack(spacing: 4) {
            buttons
            if tasks > 0 {
                Divider().frame(height: 20)
                taskButton
            }
        }
        .padding(5)
        .floating(Capsule())
        .fixedSize()
        #endif
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            #if os(iOS)
            inline
            text("H1", "Título 1") { controller.style(.h1) }
            text("H2", "Título 2") { controller.style(.h2) }
            icon("list.bullet", "Lista") { controller.style(.bullet) }
            icon("list.number", "Lista numerada") { controller.style(.numbered) }
            icon("checklist", "Checklist") { controller.style(.check) }
            text("Texto", "Texto comum") { controller.style(.paragraph) }
            #else
            switch page {
            case .main:
                text("Aa", "Estilo do texto") { page = .style }
                inline
                icon("list.bullet", "Lista") { page = .list }
            case .style:
                back
                ForEach([TextFormat.LineStyle.paragraph, .h1, .h2, .h3], id: \.self) { style in
                    text(style.title, style.title) { controller.style(style); page = .main }
                }
            case .list:
                back
                ForEach([TextFormat.LineStyle.bullet, .numbered, .check], id: \.self) { style in
                    text(style.title, style.title) { controller.style(style); page = .main }
                }
            case .marks:
                back
                ForEach(Highlight.allCases, id: \.self) { kind in
                    Button {
                        controller.wrap("=={\(kind.rawValue)}", "==")
                        page = .main
                    } label: {
                        Circle().fill(TLColor.highlight(kind))
                            .overlay(Circle().strokeBorder(TLColor.edge))
                            .frame(width: 18, height: 18)
                            .frame(width: side, height: side)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Marca-texto: \(kind.title)")
                    .help(kind.title)
                }
            }
            #endif
        }
    }

    @ViewBuilder private var inline: some View {
        icon("bold", "Negrito") { controller.wrap("**", "**") }
        icon("italic", "Itálico") { controller.wrap("*", "*") }
        #if os(iOS)
        // link e marca-texto primeiro: o fim da barra fica atrás de "Virar tarefa" até rolar
        link
        icon("highlighter", "Marca-texto") { controller.wrap("=={\(Highlight.focus.rawValue)}", "==") }
        #endif
        icon("strikethrough", "Riscado") { controller.wrap("~~", "~~") }
        icon("chevron.left.forwardslash.chevron.right", "Código") { controller.wrap("`", "`") }
        #if os(macOS)
        icon("highlighter", "Marca-texto") { page = .marks }
        link
        #endif
    }

    private var link: some View { icon("link", "Link para nota") { controller.wrap("[[", "]]") } }

    private var back: some View { icon("chevron.left", "Voltar") { page = .main } }

    private func icon(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .frame(width: side, height: side)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }

    private func text(_ title: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 6)
                .frame(minWidth: side, minHeight: side)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var taskButton: some View {
        Button { _ = controller.promoteNow() } label: {
            Label(title, systemImage: "checklist")
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: side)
                .background(TLColor.accent, in: Capsule())
                .foregroundStyle(TLColor.onAccent)
        }
        .buttonStyle(.plain)
    }

    private var title: String {
        #if os(iOS)
        return LineTasks.barTitle(tasks)
        #else
        return tasks == 1 ? "Transformar em tarefa" : "Transformar em tarefas (\(tasks))"
        #endif
    }
}

/// "Virar tarefa" no fim da linha (Mac) ou na barra do teclado (iPhone).
struct LineTaskButton: View {
    var themed = Themed()
    var compact = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checklist")
                if !compact {
                    Text("Virar tarefa")
                    #if os(macOS)
                    Text(ShortcutMap.load().combo(.promoteTask).display)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(TLColor.muted)
                    #endif
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, compact ? 0 : 12)
            #if os(iOS)
            .frame(height: 44)
            #else
            // 24 pt para não encostar na linha de cima
            .frame(width: compact ? LineTasks.compactButton : nil, height: 24)
            #endif
            .floating(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(TLColor.text)
        .accessibilityLabel("Virar tarefa")
        .help("Virar tarefa (" + ShortcutMap.load().combo(.promoteTask).display + ")")
    }
}

#if os(iOS)
/// A barra presa ao teclado: `/`, `[[`, seleção ou "Virar tarefa".
struct AssistBar: View {
    var themed = Themed()
    @ObservedObject var slash: SlashController
    @ObservedObject var assist: AssistController

    var body: some View {
        Group {
            if slash.open {
                SlashBar(controller: slash)
            } else if assist.linkOpen {
                // cartão opaco: a lista não se mistura com o texto atrás
                LinkList(controller: assist)
                    .floating(RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 8)
            } else if assist.selection != nil || assist.cursor != nil {
                // uma barra só: formatar rolando de lado, tarefa presa à direita
                SelectionBar(controller: assist)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(TLColor.text)
    }
}
#else
/// Põe as camadas junto do texto, sempre dentro da largura do editor.
struct AssistOverlay: View {
    var themed = Themed()
    @ObservedObject var assist: AssistController
    let width: CGFloat
    @State private var barWidth: CGFloat = 420
    /// Largura do "Virar tarefa" inteiro, medida ao aparecer.
    @State private var taskWidth: CGFloat = 160

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let line = assist.hover ?? assist.line, assist.selection == nil, !assist.linkOpen {
                let place = LineTasks.buttonPlace(textEnd: line.rect.maxX, width: width, button: taskWidth)
                LineTaskButton(compact: place.compact) { assist.promote?([line.line]) }
                    .fixedSize()
                    .offset(x: place.x, y: line.rect.midY - 12)
                    .background {
                        LineTaskButton {}.fixedSize().hidden().accessibilityHidden(true)
                            .background(GeometryReader { geo in
                                Color.clear.onAppear { taskWidth = geo.size.width }
                            })
                    }
            }
            if let link = assist.link, assist.linkOpen {
                let height = LinkList.height(assist.items.count)
                let up = link.place.below < height + 8 && link.place.above > link.place.below
                LinkList(controller: assist)
                    .frame(width: LinkList.width)
                    .floating(RoundedRectangle(cornerRadius: 14))
                    .offset(x: min(max(0, link.place.rect.minX), max(0, width - LinkList.width)),
                            y: up ? link.place.rect.minY - height - 4 : link.place.rect.maxY + 4)
            }
            if let selection = assist.selection {
                let under = selection.place.above < 60
                SelectionBar(controller: assist)
                    .background(GeometryReader { geo in
                        Color.clear.onAppear { barWidth = geo.size.width }
                            .onChange(of: geo.size.width) { _, value in barWidth = value }
                    })
                    .offset(x: min(max(0, selection.place.rect.minX), max(0, width - barWidth)),
                            y: under ? selection.place.rect.maxY + 8 : selection.place.rect.minY - 50)
            }
        }
        .frame(width: width, alignment: .topLeading)
    }
}
#endif
#endif
