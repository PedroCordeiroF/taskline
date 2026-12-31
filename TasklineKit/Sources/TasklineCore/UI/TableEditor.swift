#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Tabela editada no próprio lugar (TL-17). O arquivo continua sendo GFM.
/// Larguras e "quebrar/rolar" são preferência deste aparelho: Markdown não tem onde guardar.
struct TableEditor: View {
    @Binding var source: String
    /// Chave da preferência local desta tabela.
    let key: String
    let editSource: () -> Void

    @State private var table: MarkdownTable?
    @State private var written = ""
    @State private var selected: MarkdownTable.Cell?
    @State private var typing = false
    @State private var history: [MarkdownTable] = []
    @State private var custom: [Double] = []
    @State private var scroll = false
    @State private var available: Double = 0
    @State private var contentEnd: CGFloat = 0
    @State private var visibleWidth: CGFloat = 0
    @State private var hovering = false
    @State private var dragging: (column: Int, start: Double)?

    #if os(macOS)
    private let target: CGFloat = 28
    #else
    private let target: CGFloat = 44
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let table {
                grid(table)
                if selected != nil { toolbar(table) }
            } else {
                Text(source).font(.system(.callout, design: .monospaced))
                Button("Editar Markdown", action: editSource).buttonStyle(.plain)
                    .font(.caption).foregroundStyle(TLColor.accentText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { available = geo.size.width }
                .onChange(of: geo.size.width) { _, width in available = width }
        })
        .onHover { hovering = $0 }
        .onAppear {
            load()
            let parts = (SmokeHarness.string("smokeCell") ?? "").split(separator: ".").compactMap { Int($0) }
            if parts.count == 2 {
                selected = MarkdownTable.Cell(parts[0], parts[1])
                typing = true
            }
        }
        .onChange(of: source) { _, value in
            if value != written { load() }
        }
    }

    // MARK: grade

    private var showsAdd: Bool {
        #if os(macOS)
        hovering || selected != nil
        #else
        selected != nil
        #endif
    }

    private func widths(_ table: MarkdownTable) -> [Double] {
        // sobra o botão de coluna
        table.widths(available: max(available - Double(target) - 6, 0), custom: custom, wrap: !scroll,
                     floors: floors(table))
    }

    /// A maior palavra de cada coluna, medida com a letra da célula: nada se parte no meio.
    private func floors(_ table: MarkdownTable) -> [Double] {
        (0..<table.columnCount).map { c in
            var longest = 0.0
            for r in 0..<table.rowCount {
                let font = tableFont(bold: r == 0)
                for word in table[MarkdownTable.Cell(r, c)].split(whereSeparator: \.isWhitespace) {
                    let size = (String(word) as NSString).size(withAttributes: [.font: font])
                    longest = max(longest, Double(size.width))
                }
            }
            // recuo de 12 de cada lado e uma folga
            return longest.rounded(.up) + 28
        }
    }

    private func grid(_ table: MarkdownTable) -> some View {
        let widths = widths(table)
        let body = VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<table.rowCount, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<table.columnCount, id: \.self) { c in
                        cell(table, MarkdownTable.Cell(r, c), width: widths[c])
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .background(r == 0 ? TLColor.card2 : .clear)
                if r + 1 < table.rowCount { Rectangle().fill(TLColor.line).frame(height: 1) }
            }
        }
        .frame(width: widths.reduce(0, +), alignment: .leading)
        .background(TLColor.card)
        .clipShape(RoundedRectangle(cornerRadius: TLShape.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: TLShape.card, style: .continuous)
            .strokeBorder(TLColor.line).allowsHitTesting(false))

        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    body.background(GeometryReader { geo in
                        let end = geo.frame(in: .named("tabela")).maxX
                        Color.clear
                            .onAppear { contentEnd = end }
                            .onChange(of: end) { _, value in contentEnd = value }
                    })
                }
                .coordinateSpace(name: "tabela")
                .background(GeometryReader { geo in
                    Color.clear
                        .onAppear { visibleWidth = geo.size.width }
                        .onChange(of: geo.size.width) { _, value in visibleWidth = value }
                })
                // coluna cortada: esmaece na borda para mostrar que há mais
                .mask { EdgeFade(trailing: contentEnd > visibleWidth + 1) }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: widths.reduce(0, +), alignment: .leading)
                plus("Adicionar coluna") { change { $0.insertColumn(at: $0.columnCount) } }
            }
            plus("Adicionar linha") { change { $0.insertRow(at: $0.rowCount) } }
        }
    }

    private func plus(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus").font(.caption.weight(.semibold)).foregroundStyle(TLColor.text)
                .frame(width: target, height: target)
                .background(Capsule().strokeBorder(TLColor.line))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(showsAdd ? 1 : 0)
        .allowsHitTesting(showsAdd)
        .accessibilityLabel(label)
    }

    private func alignment(_ align: MarkdownTable.Align) -> Alignment {
        switch align {
        case .center: return .top
        case .right: return .topTrailing
        default: return .topLeading
        }
    }

    private func cell(_ table: MarkdownTable, _ position: MarkdownTable.Cell, width: Double) -> some View {
        let value = table[position]
        let header = position.row == 0
        let align = table.aligns[position.column]
        return Group {
            if selected == position, typing {
                TableCellField(text: binding(position), align: align, bold: header,
                               key: { press($0, at: position) },
                               paste: { paste($0, at: position) },
                               ended: { if selected == position { typing = false } })
                    .id(position)
            } else {
                Text(value.isEmpty ? " " : value)
                    .font(header ? .callout.weight(.bold) : .callout)
                    .foregroundStyle(TLColor.text)
                    .multilineTextAlignment(align == .center ? .center : align == .right ? .trailing : .leading)
                    .frame(maxWidth: .infinity, alignment: alignment(align))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: width)
        .frame(minHeight: target, maxHeight: .infinity, alignment: alignment(align))
        .contentShape(Rectangle())
        .onTapGesture {
            selected = position
            typing = true
        }
        .overlay(Rectangle().strokeBorder(TLColor.accent, lineWidth: 2)
            .opacity(selected == position ? 1 : 0).allowsHitTesting(false))
        .overlay(alignment: .trailing) {
            if position.column + 1 < table.columnCount {
                Rectangle().fill(TLColor.line).frame(width: 1).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .trailing) { if header { resizer(position.column, width: width) } }
        .contextMenu {
            rowItems(table, position)
            columnItems(table, position.column)
        }
        .accessibilityLabel("Linha \(position.row + 1), coluna \(position.column + 1): \(value)")
    }

    private func resizer(_ column: Int, width: Double) -> some View {
        Color.clear.frame(width: 10).contentShape(Rectangle())
            #if os(macOS)
            .onHover { inside in inside ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
            #endif
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { drag in
                    if dragging?.column != column { dragging = (column, width) }
                    setWidth(column, (dragging?.start ?? width) + drag.translation.width)
                }
                .onEnded { _ in
                    dragging = nil
                    savePrefs()
                })
            .accessibilityHidden(true)
    }

    // MARK: barra

    private func toolbar(_ table: MarkdownTable) -> some View {
        let position = selected ?? MarkdownTable.Cell(0, 0)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                KMenu("Linha", items: { rowChoices(table, position) }) { pill("Linha", "rectangle.split.1x2") }
                KMenu("Coluna", items: { columnChoices(table, position.column) }) { pill("Coluna", "rectangle.split.2x1") }
                Button {
                    scroll.toggle()
                    savePrefs()
                } label: {
                    pill(scroll ? "Quebrar linhas" : "Não quebrar linhas",
                         scroll ? "text.append" : "arrow.left.and.right")
                }
                if custom.contains(where: { $0 > 0 }) {
                    Button {
                        custom = []
                        savePrefs()
                    } label: { pill("Ajustar colunas", "arrow.left.and.right.square") }
                }
                Button { pasteClipboard(at: position) } label: { pill("Colar CSV/TSV", "doc.on.clipboard") }
                if !history.isEmpty {
                    Button { undo() } label: { pill("Desfazer", "arrow.uturn.backward") }
                }
                Button(action: editSource) { pill("Markdown", "chevron.left.forwardslash.chevron.right") }
                Button {
                    selected = nil
                    typing = false
                } label: { pill("Pronto", "checkmark") }
            }
            .buttonStyle(.plain)
            .padding(3)
        }
        .fixedSize(horizontal: false, vertical: true)
        .glass(TLShape.card, floating: true)
    }

    private func pill(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon).font(.caption.weight(.semibold)).foregroundStyle(TLColor.text)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 10).frame(height: target)
            .contentShape(Capsule())
    }

    private func rowChoices(_ table: MarkdownTable, _ position: MarkdownTable.Cell) -> [KItem] {
        var items: [KItem] = []
        if position.row > 0 { items.append(KItem("Inserir linha acima") { change { $0.insertRow(at: position.row) } }) }
        items.append(KItem("Inserir linha abaixo") { change { $0.insertRow(at: position.row + 1) } })
        if position.row > 0, table.rowCount > 2 {
            items.append(KItem("Excluir linha", destructive: true, separated: true) { change { $0.removeRow(position.row) } })
        }
        return items
    }

    private func columnChoices(_ table: MarkdownTable, _ column: Int) -> [KItem] {
        var items = [
            KItem("Inserir coluna à esquerda") { change { $0.insertColumn(at: column) } },
            KItem("Inserir coluna à direita") { change { $0.insertColumn(at: column + 1) } },
            KItem("Alinhar à esquerda", separated: true) { change { $0.setAlign(.left, column: column) } },
            KItem("Centralizar") { change { $0.setAlign(.center, column: column) } },
            KItem("Alinhar à direita") { change { $0.setAlign(.right, column: column) } },
            KItem("Ordenar A → Z", separated: true) { change { $0.sort(column: column, ascending: true) } },
            KItem("Ordenar Z → A") { change { $0.sort(column: column, ascending: false) } },
            KItem("Coluna mais larga") { nudge(table, column, by: 40) },
            KItem("Coluna mais estreita") { nudge(table, column, by: -40) },
        ]
        if table.columnCount > 1 {
            items.append(KItem("Excluir coluna", destructive: true, separated: true) { change { $0.removeColumn(column) } })
        }
        return items
    }

    @ViewBuilder private func rowItems(_ table: MarkdownTable, _ position: MarkdownTable.Cell) -> some View {
        Button("Inserir linha acima") { change { $0.insertRow(at: position.row) } }.disabled(position.row == 0)
        Button("Inserir linha abaixo") { change { $0.insertRow(at: position.row + 1) } }
        Button("Excluir linha", role: .destructive) { change { $0.removeRow(position.row) } }
            .disabled(position.row == 0 || table.rowCount <= 2)
    }

    @ViewBuilder private func columnItems(_ table: MarkdownTable, _ column: Int) -> some View {
        Divider()
        Button("Inserir coluna à esquerda") { change { $0.insertColumn(at: column) } }
        Button("Inserir coluna à direita") { change { $0.insertColumn(at: column + 1) } }
        Button("Alinhar à esquerda") { change { $0.setAlign(.left, column: column) } }
        Button("Centralizar") { change { $0.setAlign(.center, column: column) } }
        Button("Alinhar à direita") { change { $0.setAlign(.right, column: column) } }
        Button("Ordenar A → Z") { change { $0.sort(column: column, ascending: true) } }
        Button("Ordenar Z → A") { change { $0.sort(column: column, ascending: false) } }
        Button("Coluna mais larga") { nudge(table, column, by: 40) }
        Button("Coluna mais estreita") { nudge(table, column, by: -40) }
        Button("Excluir coluna", role: .destructive) { change { $0.removeColumn(column) } }
            .disabled(table.columnCount <= 1)
    }

    // MARK: estado

    private func load() {
        table = MarkdownTable(source)
        written = source
        history = []
        if let selected, table?.contains(selected) != true {
            self.selected = nil
            typing = false
        }
        let stored = UserDefaults.standard.dictionary(forKey: key)
        custom = stored?["widths"] as? [Double] ?? []
        scroll = stored?["scroll"] as? Bool ?? false
    }

    private func savePrefs() {
        UserDefaults.standard.set(["widths": custom, "scroll": scroll] as [String: Any], forKey: key)
    }

    private func setWidth(_ column: Int, _ width: Double) {
        while custom.count <= column { custom.append(0) }
        custom[column] = min(max(width, MarkdownTable.minimumWidth), 640)
    }

    private func nudge(_ table: MarkdownTable, _ column: Int, by delta: Double) {
        let current = widths(table)
        guard current.indices.contains(column) else { return }
        setWidth(column, current[column] + delta)
        savePrefs()
    }

    private func store(_ new: MarkdownTable) {
        table = new
        written = new.markdown
        source = written
    }

    /// Mudança de estrutura: guarda a anterior para o "Desfazer".
    private func change(_ edit: (inout MarkdownTable) -> Void) {
        guard let old = table else { return }
        var new = old
        edit(&new)
        guard new != old else { return }
        history = Array((history + [old]).suffix(30))
        if new.columnCount != old.columnCount, !custom.isEmpty {
            custom = []
            savePrefs()
        }
        if let selected, !new.contains(selected) {
            self.selected = MarkdownTable.Cell(min(selected.row, new.rowCount - 1), min(selected.column, new.columnCount - 1))
        }
        typing = false
        store(new)
    }

    private func undo() {
        guard let previous = history.popLast() else { return }
        if let selected, !previous.contains(selected) { self.selected = nil }
        typing = false
        store(previous)
    }

    private func binding(_ position: MarkdownTable.Cell) -> Binding<String> {
        Binding(
            get: { table?[position] ?? "" },
            set: { value in
                guard var new = table, new[position] != value else { return }
                new[position] = value
                store(new)
            })
    }

    private func press(_ key: TableKey, at position: MarkdownTable.Cell) {
        guard var new = table else { return }
        let next: MarkdownTable.Cell
        switch key {
        case .next: next = new.next(after: position)
        case .previous: next = new.previous(before: position)
        case .below: next = new.below(position)
        case .done:
            typing = false
            return
        }
        if new.rowCount != table?.rowCount { store(new) }
        selected = next
        typing = true
    }

    /// Verdadeiro quando o que foi colado é uma grade e já entrou nas células.
    private func paste(_ text: String, at position: MarkdownTable.Cell, lenient: Bool = false) -> Bool {
        guard let rows = MarkdownTable.delimited(text, lenient: lenient) else { return false }
        change { $0.paste(rows, at: position) }
        return true
    }

    private func pasteClipboard(at position: MarkdownTable.Cell) {
        guard let text = TableCellField.clipboard else { return }
        if !paste(text, at: position, lenient: true) {
            var new = table
            new?[position] = text
            if let new { change { $0 = new } }
        }
    }
}

enum TableKey { case next, previous, below, done }

private func tableFont(bold: Bool) -> Any {
    #if os(macOS)
    NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: bold ? .bold : .regular)
    #else
    bold ? UIFontMetrics(forTextStyle: .callout).scaledFont(for: .systemFont(ofSize: 16, weight: .bold))
        : UIFont.preferredFont(forTextStyle: .callout)
    #endif
}

private func cellHeight(_ text: String, width: CGFloat, font: Any) -> CGFloat {
    let measured = ((text.hasSuffix("\n") || text.isEmpty ? text + " " : text) as NSString).boundingRect(
        with: CGSize(width: width, height: .greatestFiniteMagnitude),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: [.font: font], context: nil)
    return ceil(measured.height)
}

#if os(macOS)
private final class CellTextView: NSTextView {
    var pasted: ((String) -> Bool)?
    var ended: (() -> Void)?

    override func paste(_ sender: Any?) {
        if let text = NSPasteboard.general.string(forType: .string), pasted?(text) == true { return }
        pasteAsPlainText(sender)
    }

    override func resignFirstResponder() -> Bool {
        let done = super.resignFirstResponder()
        if done { DispatchQueue.main.async { [ended] in ended?() } }
        return done
    }
}

struct TableCellField: NSViewRepresentable {
    @Binding var text: String
    let align: MarkdownTable.Align
    let bold: Bool
    let key: (TableKey) -> Void
    let paste: (String) -> Bool
    let ended: () -> Void

    static var clipboard: String? { NSPasteboard.general.string(forType: .string) }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextView {
        let view = CellTextView(frame: .zero)
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.string = text
        view.font = tableFont(bold: bold) as? NSFont
        view.textColor = NSColor(TLColor.text)
        view.insertionPointColor = NSColor(TLColor.accent)
        view.alignment = align == .center ? .center : align == .right ? .right : .left
        DispatchQueue.main.async {
            view.window?.makeFirstResponder(view)
            view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        }
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        context.coordinator.parent = self
        if view.string != text { view.string = text }
        (view as? CellTextView)?.pasted = paste
        (view as? CellTextView)?.ended = ended
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 120
        return CGSize(width: width, height: cellHeight(text, width: width, font: tableFont(bold: bold)))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TableCellField
        init(_ parent: TableCellField) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { parent.text = view.string }
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertTab(_:)): parent.key(.next)
            case #selector(NSResponder.insertBacktab(_:)): parent.key(.previous)
            case #selector(NSResponder.cancelOperation(_:)): parent.key(.done)
            case #selector(NSResponder.insertNewline(_:)):
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                } else {
                    parent.key(.below)
                }
            default: return false
            }
            return true
        }
    }
}
#else
private final class CellTextView: UITextView {
    var pasted: ((String) -> Bool)?
    var key: ((TableKey) -> Void)?
    var lineBreak = false

    override func paste(_ sender: Any?) {
        if let text = UIPasteboard.general.string, pasted?(text) == true { return }
        super.paste(sender)
    }

    // teclado físico: Tab, ⇧Tab e ⇧↩
    override var keyCommands: [UIKeyCommand]? {
        let commands = [
            UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(nextCell)),
            UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(previousCell)),
            UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(breakLine)),
        ]
        commands.forEach { $0.wantsPriorityOverSystemBehavior = true }
        return commands
    }

    @objc func nextCell() { key?(.next) }
    @objc func previousCell() { key?(.previous) }
    @objc func belowCell() { key?(.below) }
    @objc func finish() {
        resignFirstResponder()
        key?(.done)
    }
    @objc func breakLine() {
        lineBreak = true
        insertText("\n")
        lineBreak = false
    }

    private var barHost: UIViewController?

    /// A barra da célula na mesma cápsula da barra de formatação.
    func accessory() -> UIInputView {
        let bar = UIInputView(frame: CGRect(x: 0, y: 0, width: 0, height: 44), inputViewStyle: .keyboard)
        let host = UIHostingController(rootView: CellBar(
            previous: { [weak self] in self?.previousCell() },
            next: { [weak self] in self?.nextCell() },
            below: { [weak self] in self?.belowCell() },
            newLine: { [weak self] in self?.breakLine() },
            close: { [weak self] in self?.finish() }))
        host.view.backgroundColor = .clear
        host.view.frame = bar.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        bar.addSubview(host.view)
        barHost = host
        return bar
    }
}

private struct CellBar: View {
    let previous, next, below, newLine, close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                button("arrow.left", "Célula anterior", previous)
                button("arrow.right", "Próxima célula", next)
                button("arrow.down", "Célula de baixo", below)
                button("return", "Nova linha na célula", newLine)
            }
            .background(TLColor.card, in: Capsule())
            .overlay(Capsule().strokeBorder(TLColor.edge))
            Spacer()
            button("keyboard.chevron.compact.down", "Fechar teclado", close)
                .background(TLColor.card, in: Circle())
                .overlay(Circle().strokeBorder(TLColor.edge))
        }
        .padding(.horizontal, 8)
        .foregroundStyle(TLColor.accentText)
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct TableCellField: UIViewRepresentable {
    @Binding var text: String
    let align: MarkdownTable.Align
    let bold: Bool
    let key: (TableKey) -> Void
    let paste: (String) -> Bool
    let ended: () -> Void

    static var clipboard: String? { UIPasteboard.general.string }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = CellTextView()
        view.delegate = context.coordinator
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.text = text
        view.font = tableFont(bold: bold) as? UIFont
        view.textColor = UIColor(TLColor.text)
        view.tintColor = UIColor(TLColor.accent)
        view.textAlignment = align == .center ? .center : align == .right ? .right : .left
        view.inputAccessoryView = view.accessory()
        KeyboardReveal.start()
        DispatchQueue.main.async { view.becomeFirstResponder() }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        (view as? CellTextView)?.pasted = paste
        (view as? CellTextView)?.key = key
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 120
        return CGSize(width: width, height: cellHeight(text, width: width, font: tableFont(bold: bold)))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: TableCellField
        init(_ parent: TableCellField) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            KeyboardReveal.reveal(textView)
        }

        func textViewDidBeginEditing(_ textView: UITextView) { KeyboardReveal.reveal(textView) }
        func textViewDidChangeSelection(_ textView: UITextView) { KeyboardReveal.reveal(textView) }

        func textViewDidEndEditing(_ textView: UITextView) {
            DispatchQueue.main.async { [ended = parent.ended] in ended() }
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\n", (textView as? CellTextView)?.lineBreak != true {
                parent.key(.below)
                return false
            }
            if text == "\t" {
                parent.key(.next)
                return false
            }
            return true
        }
    }
}
#endif
#endif
