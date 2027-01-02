#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Tabela editada no próprio lugar (TL-17, TL-52). O arquivo continua sendo GFM.
/// Larguras, cabeçalhos, "quebrar" e "ajustar" são preferência deste aparelho: Markdown não tem onde guardar.
struct TableEditor: View {
    var themed = Themed()
    @Binding var source: String
    /// Chave da preferência local desta tabela.
    let key: String
    let editSource: () -> Void
    let delete: () -> Void
    /// Quanto a tabela pode sair de cada lado da coluna de texto (Mac). `nil`: a nota já usa a largura toda.
    var pageExtra: Double? = nil
    /// iPhone: rola a nota até uma linha, para ela ficar acima da folha.
    var reveal: ((String) -> Void)? = nil

    @State private var table: MarkdownTable?
    @State private var written = ""
    @State private var selected: MarkdownTable.Cell?
    @State private var typing = false
    /// Linha ou coluna inteira marcada.
    @State private var axis: TableAxis?
    /// Menu aberto num puxador (Mac).
    @State private var menu: TableAxis?
    @State private var options = false
    @State private var sheet: TableSection?
    @State private var confirmDelete = false
    @State private var history: [Snapshot] = []
    /// Célula cujo texto já tem um passo no "Desfazer".
    @State private var typedIn: MarkdownTable.Cell?
    @State private var custom: [Double] = []
    @State private var scroll = false
    @State private var fit = false
    @State private var headerRow = true
    @State private var headerColumn = false
    /// "Usar largura da página": preferência só deste aparelho; o .md não muda.
    @State private var page = false
    @State private var sheetHeight: CGFloat = 0
    @State private var available: Double = 0
    @State private var contentEnd: CGFloat = 0
    @State private var visibleWidth: CGFloat = 0
    @State private var hovering = false
    @State private var hovered: MarkdownTable.Cell?
    @State private var boundary: Int?
    @State private var rowFrames: [Int: CGRect] = [:]
    @State private var dragging: (column: Int, start: Double)?
    @State private var moving: (from: TableAxis, to: Int)?

    private struct Snapshot {
        let table: MarkdownTable
        let widths: [Double]
    }

    #if os(macOS)
    private let target: CGFloat = 28
    private let bar: CGFloat = 22
    /// Folga para os puxadores não serem cortados pela rolagem.
    private let gutter: CGFloat = 20
    #else
    private let target: CGFloat = 44
    private let bar: CGFloat = 44
    private let gutter: CGFloat = 12
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let table {
                grid(table)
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
        .padding(.horizontal, -CGFloat(page ? pageExtra ?? 0 : 0))
        .onHover { inside in
            hovering = inside
            if !inside { hovered = nil }
        }
        .onAppear {
            load()
            smoke()
        }
        .onChange(of: source) { _, value in
            if value != written { load() }
        }
        .confirmationDialog("Excluir a tabela?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir tabela", role: .destructive, action: delete)
        }
        #if os(iOS)
        .sheet(isPresented: Binding(get: { sheet != nil }, set: { if !$0 { sheet = nil } })) {
            if let table { tableSheet(table, sheet ?? .column) }
        }
        // sobra para a nota rolar mesmo com a tabela no fim
        .padding(.bottom, sheet == nil ? 0 : sheetHeight)
        .onChange(of: sheet != nil) { _, open in
            guard open, let row = selected?.row else { return }
            // espera a folha medir e o espaço de baixo aparecer
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { reveal?(rowID(row)) }
        }
        #endif
    }

    private func smoke() {
        let parts = (SmokeHarness.string("smokeCell") ?? "").split(separator: ".").compactMap { Int($0) }
        if parts.count == 2 {
            selected = MarkdownTable.Cell(parts[0], parts[1])
            typing = true
        }
        guard let state = SmokeHarness.string("smokeTableMenu") else { return }
        hovering = true
        hovered = MarkdownTable.Cell(2, 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            #if os(macOS)
            switch state {
            case "column": open(.column(1))
            case "row": open(.row(2))
            case "table": options = true
            default: break
            }
            #else
            if let section = TableSection(smoke: state) {
                selected = hovered
                typing = false
                sheet = section
            }
            #endif
        }
    }

    // MARK: grade

    private var active: Bool {
        #if os(macOS)
        hovering || selected != nil || axis != nil || options
        #else
        selected != nil || axis != nil
        #endif
    }

    private func room() -> Double { max(available - Double(bar) - 6, 0) }

    private func widths(_ table: MarkdownTable) -> [Double] {
        // sobra a barra de nova coluna
        let out = table.widths(available: room(), custom: custom, wrap: !scroll, floors: floors(table))
        if fit { return MarkdownTable.fitted(out, to: room()) }
        // na largura da página, as colunas crescem na mesma proporção; se não couberem, rola
        let total = out.reduce(0, +)
        guard page, pageExtra != nil, total > 0, total < room() else { return out }
        return out.map { $0 * room() / total }
    }

    private func rowID(_ row: Int) -> String { "\(key)#linha\(row)" }

    private func isHeader(_ position: MarkdownTable.Cell) -> Bool {
        (headerRow && position.row == 0) || (headerColumn && position.column == 0)
    }

    /// A maior palavra de cada coluna, medida com a letra da célula: nada se parte no meio.
    private func floors(_ table: MarkdownTable) -> [Double] {
        (0..<table.columnCount).map { c in
            var longest = 0.0
            for r in 0..<table.rowCount {
                let position = MarkdownTable.Cell(r, c)
                let font = tableFont(bold: isHeader(position))
                for word in table[position].split(whereSeparator: \.isWhitespace) {
                    let size = (String(word) as NSString).size(withAttributes: [.font: font])
                    longest = max(longest, Double(size.width))
                }
            }
            // recuo de 12 de cada lado e uma folga
            return longest.rounded(.up) + 28
        }
    }

    /// Duplo clique na divisória: do tamanho do texto mais comprido.
    private func autofit(_ table: MarkdownTable, _ column: Int) {
        var longest = 0.0
        for r in 0..<table.rowCount {
            let position = MarkdownTable.Cell(r, column)
            let font = tableFont(bold: isHeader(position))
            for line in table[position].components(separatedBy: "\n") {
                longest = max(longest, Double((line as NSString).size(withAttributes: [.font: font]).width))
            }
        }
        fit = false
        setWidth(column, longest.rounded(.up) + 28)
        savePrefs()
    }

    private func grid(_ table: MarkdownTable) -> some View {
        let widths = widths(table)
        let total = widths.reduce(0, +)
        let shownWidth = visibleWidth > 0 ? min(total, max(Double(visibleWidth) - Double(gutter), 0)) : total

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                optionsButton(table)
            }
            .frame(width: CGFloat(shownWidth) + gutter)
            HStack(alignment: .top, spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    rows(table, widths)
                        .padding(.leading, gutter)
                        .padding(.top, gutter)
                        .background(GeometryReader { geo in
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
                .frame(maxWidth: CGFloat(total) + gutter, alignment: .leading)
                plusBar("Adicionar coluna", width: bar, height: nil) { perform(.insertColumn(table.columnCount)) }
                    .padding(.top, gutter)
            }
            .fixedSize(horizontal: false, vertical: true)
            plusBar("Adicionar linha", width: CGFloat(shownWidth), height: bar) { perform(.insertRow(table.rowCount)) }
                .padding(.leading, gutter)
        }
        .padding(.leading, -gutter)
    }

    private func rows(_ table: MarkdownTable, _ widths: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<table.rowCount, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<table.columnCount, id: \.self) { c in
                        cell(table, MarkdownTable.Cell(r, c), width: widths[c])
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .id(rowID(r))
                .background(GeometryReader { geo in
                    Color.clear.preference(key: TableRowFrames.self, value: [r: geo.frame(in: .named("grade"))])
                })
                if r + 1 < table.rowCount { Rectangle().fill(TLColor.line).frame(height: 1) }
            }
        }
        .frame(width: CGFloat(widths.reduce(0, +)), alignment: .leading)
        .background(TLColor.card)
        .clipShape(RoundedRectangle(cornerRadius: TLShape.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: TLShape.card, style: .continuous)
            .strokeBorder(TLColor.line).allowsHitTesting(false))
        .coordinateSpace(name: "grade")
        .onPreferenceChange(TableRowFrames.self) { rowFrames = $0 }
        .overlay(alignment: .topLeading) { marks(table, widths) }
    }

    private func left(_ column: Int, _ widths: [Double]) -> CGFloat {
        CGFloat(widths.prefix(column).reduce(0, +))
    }

    private var height: CGFloat { rowFrames.values.map(\.maxY).max() ?? 0 }

    /// Contorno da seleção, divisórias, puxadores e o destino do arraste.
    private func marks(_ table: MarkdownTable, _ widths: [Double]) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            if let axis, let rect = rect(axis, widths) {
                RoundedRectangle(cornerRadius: 6).strokeBorder(TLColor.accent, lineWidth: 2)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .allowsHitTesting(false)
            }
            ForEach(0..<table.columnCount, id: \.self) { c in
                resizer(table, c, width: widths[c])
                    .offset(x: left(c + 1, widths) - 5)
            }
            #if os(macOS)
            ForEach(shownColumns(table), id: \.self) { c in
                handle(table, .column(c), widths)
                    .offset(x: left(c, widths) + CGFloat(widths[c]) / 2 - 18, y: -gutter)
            }
            ForEach(shownRows(table), id: \.self) { r in
                if let frame = rowFrames[r] {
                    handle(table, .row(r), widths)
                        .offset(x: -gutter, y: frame.midY - 18)
                }
            }
            #endif
            if let moving { dropLine(moving, widths) }
        }
    }

    private func rect(_ axis: TableAxis, _ widths: [Double]) -> CGRect? {
        switch axis {
        case .row(let r):
            guard let frame = rowFrames[r] else { return nil }
            return CGRect(x: 0, y: frame.minY, width: CGFloat(widths.reduce(0, +)), height: frame.height)
        case .column(let c):
            guard widths.indices.contains(c) else { return nil }
            return CGRect(x: left(c, widths), y: 0, width: CGFloat(widths[c]), height: height)
        }
    }

    private func shownColumns(_ table: MarkdownTable) -> [Int] {
        var out: Set<Int> = []
        if hovering, let hovered { out.insert(hovered.column) }
        if case .column(let c)? = axis { out.insert(c) }
        return out.filter { $0 < table.columnCount }.sorted()
    }

    private func shownRows(_ table: MarkdownTable) -> [Int] {
        var out: Set<Int> = []
        if hovering, let hovered { out.insert(hovered.row) }
        if case .row(let r)? = axis { out.insert(r) }
        return out.filter { $0 < table.rowCount }.sorted()
    }

    #if os(macOS)
    private func open(_ target: TableAxis) {
        typing = false
        selected = nil
        axis = target
        menu = target
    }

    private func handle(_ table: MarkdownTable, _ target: TableAxis, _ widths: [Double]) -> some View {
        let column: Bool
        let name: String
        switch target {
        case .column(let c):
            column = true
            name = "Coluna \(c + 1): abrir menu ou arrastar"
        case .row(let r):
            column = false
            name = "Linha \(r + 1): abrir menu ou arrastar"
        }
        let on = axis == target
        let shown = Binding(
            get: { menu == target },
            set: { value in
                if !value, menu == target {
                    menu = nil
                    axis = nil
                }
            })
        // seis pontos desenhados: o símbolo do sistema não aparecia no Mac
        return VStack(spacing: 2) {
            ForEach(0..<(column ? 2 : 3), id: \.self) { _ in
                HStack(spacing: 2) {
                    ForEach(0..<(column ? 3 : 2), id: \.self) { _ in
                        Circle().frame(width: 2.5, height: 2.5)
                    }
                }
            }
        }
            .foregroundStyle(on ? Color.white : TLColor.muted)
            .frame(width: column ? 32 : 14, height: column ? 14 : 32)
            .background(on ? TLColor.accent : TLColor.card2, in: Capsule())
            .overlay(Capsule().strokeBorder(TLColor.line))
            .frame(width: column ? 36 : 22, height: column ? 22 : 36)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("grade"))
                .onChanged { drag in
                    guard abs(drag.translation.width) + abs(drag.translation.height) > 4,
                          let to = drop(table, target, at: drag.location, widths) else { return }
                    axis = target
                    moving = (target, to)
                }
                .onEnded { _ in
                    guard let move = moving else {
                        open(target)
                        return
                    }
                    moving = nil
                    switch move.from {
                    case .row(let r): perform(.moveRow(r, to: move.to))
                    case .column(let c): perform(.moveColumn(c, to: move.to))
                    }
                })
            .popover(isPresented: shown, arrowEdge: column ? .bottom : .trailing) {
                axisMenu(table, target).modifier(KMenuSurface())
            }
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open(target) }
    }

    private func axisMenu(_ table: MarkdownTable, _ target: TableAxis) -> some View {
        let choices = TableChoice.list(target, in: table)
        let items = choices.map { choice in
            var item = KItem(choice.title, symbol: choice.symbol, checked: choice.checked,
                             destructive: choice.destructive, separated: choice.separated) { perform(choice.edit) }
            item.hint = choice.hint
            return item
        }
        let close = {
            menu = nil
            axis = nil
        }
        return VStack(alignment: .leading, spacing: 0) {
            Text(TableChoice.title(target, in: table))
                .font(.caption.weight(.semibold)).foregroundStyle(TLColor.muted).lineLimit(1)
                .padding(.horizontal, 14).padding(.top, 10)
            KList(title: TableChoice.title(target, in: table), items: items, filterable: false, maxHeight: 520,
                  close: close)
        }
        .frame(width: 260)
        .background {
            // os atalhos que o menu mostra valem enquanto ele está aberto
            ForEach(choices.filter { $0.shortcut != nil }) { choice in
                Button("") {
                    close()
                    axis = target
                    perform(choice.edit)
                }
                .keyboardShortcut(choice.shortcut!.key, modifiers: choice.shortcut!.modifiers)
                .opacity(0)
                .accessibilityHidden(true)
            }
        }
    }
    #endif

    private func drop(_ table: MarkdownTable, _ from: TableAxis, at point: CGPoint, _ widths: [Double]) -> Int? {
        switch from {
        case .column:
            var x = 0.0
            for (c, width) in widths.enumerated() {
                x += width
                if Double(point.x) < x { return c }
            }
            return widths.count - 1
        case .row(let r):
            guard r > 0 else { return nil }
            let found = rowFrames.sorted { $0.key < $1.key }.first { point.y < $0.value.maxY }?.key
            return max(found ?? table.rowCount - 1, 1)
        }
    }

    @ViewBuilder private func dropLine(_ move: (from: TableAxis, to: Int), _ widths: [Double]) -> some View {
        switch move.from {
        case .column(let c):
            Capsule().fill(TLColor.accent).frame(width: 3, height: height)
                .offset(x: left(move.to > c ? move.to + 1 : move.to, widths) - 1.5)
                .allowsHitTesting(false)
        case .row(let r):
            if let frame = rowFrames[move.to] {
                Capsule().fill(TLColor.accent).frame(width: CGFloat(widths.reduce(0, +)), height: 3)
                    .offset(y: (move.to > r ? frame.maxY : frame.minY) - 1.5)
                    .allowsHitTesting(false)
            }
        }
    }

    private func plusBar(_ label: String, width: CGFloat, height: CGFloat?, _ action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button(action: action) {
            Image(systemName: "plus").font(.caption.weight(.semibold)).foregroundStyle(TLColor.muted)
                .frame(width: width, height: height)
                .frame(maxHeight: height == nil ? .infinity : nil)
                .background(TLColor.card, in: shape)
                .overlay(shape.strokeBorder(TLColor.line))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(active)
        .accessibilityLabel(label)
    }

    private func optionsButton(_ table: MarkdownTable) -> some View {
        Button {
            #if os(macOS)
            options.toggle()
            #else
            typing = false
            sheet = .table
            #endif
        } label: {
            Label("Opções", systemImage: "slider.horizontal.3").font(.caption.weight(.semibold))
                .foregroundStyle(TLColor.text)
                .padding(.horizontal, 12).frame(height: target)
                .background(Capsule().strokeBorder(TLColor.line))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(active)
        #if os(macOS)
        .popover(isPresented: $options, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Opções da tabela").font(.caption.weight(.semibold)).foregroundStyle(TLColor.muted)
                    .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4)
                tableOptions(table) { options = false }
            }
            .frame(width: 300)
            .modifier(KMenuSurface())
        }
        #endif
    }

    private func pref(_ get: @escaping () -> Bool, _ set: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(get: get, set: { value in
            set(value)
            savePrefs()
        })
    }

    private func tableOptions(_ table: MarkdownTable, close: @escaping () -> Void) -> some View {
        var reset: (() -> Void)?
        if custom.contains(where: { $0 > 0 }) {
            reset = {
                close()
                custom = []
                savePrefs()
            }
        }
        var back: (() -> Void)?
        if !history.isEmpty {
            back = {
                close()
                undo()
            }
        }
        return TableOptionsList(
            headerRow: pref({ headerRow }, { headerRow = $0 }),
            headerColumn: pref({ headerColumn }, { headerColumn = $0 }),
            wrap: pref({ !scroll }, { scroll = !$0 }),
            fit: pref({ fit }, { fit = $0 }),
            resetWidths: reset,
            undo: back,
            paste: {
                close()
                pasteClipboard(at: selected ?? MarkdownTable.Cell(0, 0))
            },
            copyMarkdown: {
                close()
                TableClipboard.copy(table.markdown)
            },
            copyCSV: {
                close()
                TableClipboard.copy(table.csv)
            },
            editSource: {
                close()
                editSource()
            },
            delete: {
                close()
                // a folha precisa sair antes da pergunta
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { confirmDelete = true }
            },
            pageWidth: pref({ page }, { page = $0 }),
            pageLocked: pageExtra == nil)
    }

    #if os(iOS)
    private func tableSheet(_ table: MarkdownTable, _ section: TableSection) -> some View {
        let position = selected.flatMap { table.contains($0) ? $0 : nil } ?? MarkdownTable.Cell(0, 0)
        let target: TableAxis? = section == .row ? .row(position.row) : section == .column ? .column(position.column) : nil
        return TableSheet(
            title: target.map { TableChoice.title($0, in: table) } ?? "Opções da tabela",
            section: Binding(get: { section }, set: { sheet = $0 }),
            choices: target.map { TableChoice.list($0, in: table) } ?? [],
            pick: { choice in
                sheet = nil
                perform(choice.edit)
            },
            close: { sheet = nil },
            measured: { sheetHeight = $0 },
            options: { tableOptions(table) { sheet = nil } })
    }
    #endif

    private func alignment(_ align: MarkdownTable.Align) -> Alignment {
        switch align {
        case .center: return .top
        case .right: return .topTrailing
        default: return .topLeading
        }
    }

    private func marked(_ position: MarkdownTable.Cell) -> Bool {
        var target = axis
        #if os(iOS)
        if let selected, sheet == .row { target = .row(selected.row) }
        if let selected, sheet == .column { target = .column(selected.column) }
        #endif
        switch target {
        case .row(let r): return r == position.row
        case .column(let c): return c == position.column
        case nil: return false
        }
    }

    private func cell(_ table: MarkdownTable, _ position: MarkdownTable.Cell, width: Double) -> some View {
        let value = table[position]
        let header = isHeader(position)
        let align = table.aligns[position.column]
        return Group {
            if selected == position, typing {
                TableCellField(text: binding(position), align: align, bold: header,
                               key: { press($0, at: position) },
                               paste: { paste($0, at: position) },
                               ended: { if selected == position { typing = false } },
                               menu: {
                                   typing = false
                                   sheet = .column
                               })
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
        .frame(width: CGFloat(width))
        .frame(minHeight: max(target, 36), maxHeight: .infinity, alignment: alignment(align))
        .background(marked(position) ? TLColor.accentSoft : header ? TLColor.card2 : .clear)
        .contentShape(Rectangle())
        .onTapGesture {
            axis = nil
            typedIn = nil
            selected = position
            typing = true
        }
        .onHover { if $0 { hovered = position } }
        .overlay(Rectangle().strokeBorder(TLColor.accent, lineWidth: 2)
            .opacity(selected == position ? 1 : 0).allowsHitTesting(false))
        .overlay(alignment: .trailing) {
            if position.column + 1 < table.columnCount {
                Rectangle().fill(TLColor.line).frame(width: 1).allowsHitTesting(false)
            }
        }
        .contextMenu {
            ForEach(TableChoice.list(.row(position.row), in: table)) { choice in
                Button(choice.title, role: choice.destructive ? .destructive : nil) { perform(choice.edit) }
            }
            Divider()
            ForEach(TableChoice.list(.column(position.column), in: table)) { choice in
                Button(choice.title, role: choice.destructive ? .destructive : nil) { perform(choice.edit) }
            }
        }
        .accessibilityLabel("Linha \(position.row + 1), coluna \(position.column + 1): \(value)")
    }

    /// Divisória arrastável na altura inteira da coluna; duplo clique ajusta ao texto.
    private func resizer(_ table: MarkdownTable, _ column: Int, width: Double) -> some View {
        let lit = boundary == column || dragging?.column == column
        return Color.clear.frame(width: 10, height: height).contentShape(Rectangle())
            .overlay { Rectangle().fill(TLColor.accent).frame(width: 3).opacity(lit ? 1 : 0) }
            #if os(macOS)
            .onHover { inside in
                boundary = inside ? column : nil
                inside ? NSCursor.resizeLeftRight.push() : NSCursor.pop()
            }
            #endif
            .onTapGesture(count: 2) { autofit(table, column) }
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { drag in
                    if dragging?.column != column { dragging = (column, width) }
                    fit = false
                    setWidth(column, (dragging?.start ?? width) + Double(drag.translation.width))
                }
                .onEnded { _ in
                    dragging = nil
                    savePrefs()
                })
            .accessibilityHidden(true)
    }

    // MARK: estado

    private func load() {
        table = MarkdownTable(source)
        written = source
        history = []
        typedIn = nil
        axis = nil
        menu = nil
        if let selected, table?.contains(selected) != true {
            self.selected = nil
            typing = false
        }
        let stored = UserDefaults.standard.dictionary(forKey: key)
        custom = stored?["widths"] as? [Double] ?? []
        scroll = stored?["scroll"] as? Bool ?? false
        fit = stored?["fit"] as? Bool ?? false
        headerRow = stored?["headerRow"] as? Bool ?? true
        headerColumn = stored?["headerColumn"] as? Bool ?? false
        page = SmokeHarness.string("smokeTablePage") != nil || stored?["page"] as? Bool ?? false
    }

    private func savePrefs() {
        let prefs: [String: Any] = ["widths": custom, "scroll": scroll, "fit": fit,
                                    "headerRow": headerRow, "headerColumn": headerColumn, "page": page]
        UserDefaults.standard.set(prefs, forKey: key)
    }

    private func setWidth(_ column: Int, _ width: Double) {
        while custom.count <= column { custom.append(0) }
        custom[column] = min(max(width, MarkdownTable.minimumWidth), 640)
    }

    private func store(_ new: MarkdownTable) {
        table = new
        written = new.markdown
        source = written
    }

    private func remember() {
        guard let table else { return }
        history = Array((history + [Snapshot(table: table, widths: custom)]).suffix(50))
    }

    /// Mudança de estrutura: as larguras acompanham e a anterior fica para o "Desfazer".
    private func perform(_ edit: MarkdownTable.Edit) {
        guard var new = table else { return }
        var widths = custom
        new.apply(edit, widths: &widths)
        commit(new, widths: widths)
        // a marca segue a linha ou coluna que se moveu
        switch edit {
        case .moveRow(_, let to): if axis != nil { axis = .row(to) }
        case .moveColumn(_, let to): if axis != nil { axis = .column(to) }
        case .removeRow, .removeColumn: axis = nil
        default: break
        }
    }

    private func commit(_ new: MarkdownTable, widths: [Double]) {
        guard let old = table, new != old else { return }
        remember()
        typedIn = nil
        if widths != custom {
            custom = widths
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
        if let selected, !previous.table.contains(selected) { self.selected = nil }
        typing = false
        typedIn = nil
        axis = nil
        if previous.widths != custom {
            custom = previous.widths
            savePrefs()
        }
        store(previous.table)
    }

    private func binding(_ position: MarkdownTable.Cell) -> Binding<String> {
        Binding(
            get: { table?[position] ?? "" },
            set: { value in
                guard var new = table, new[position] != value else { return }
                if typedIn != position {
                    remember()
                    typedIn = position
                }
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
        if new.rowCount != table?.rowCount {
            remember()
            store(new)
        }
        selected = next
        typing = true
    }

    /// Verdadeiro quando o que foi colado é uma grade e já entrou nas células.
    private func paste(_ text: String, at position: MarkdownTable.Cell, lenient: Bool = false) -> Bool {
        guard let rows = MarkdownTable.delimited(text, lenient: lenient), var new = table else { return false }
        new.paste(rows, at: position)
        commit(new, widths: custom)
        return true
    }

    private func pasteClipboard(at position: MarkdownTable.Cell) {
        guard let text = TableCellField.clipboard else { return }
        if !paste(text, at: position, lenient: true), var new = table {
            new[position] = text
            commit(new, widths: custom)
        }
    }
}

private struct TableRowFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue()) { _, new in new }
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
    var themed = Themed()
    @Binding var text: String
    let align: MarkdownTable.Align
    let bold: Bool
    let key: (TableKey) -> Void
    let paste: (String) -> Bool
    let ended: () -> Void
    /// Abre a folha de linha/coluna (iPhone).
    let menu: () -> Void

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
    var menu: (() -> Void)?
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
            more: { [weak self] in
                self?.resignFirstResponder()
                self?.menu?()
            },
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
    var themed = Themed()
    let previous, next, below, newLine, more, close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                button("arrow.left", "Célula anterior", previous)
                button("arrow.right", "Próxima célula", next)
                button("arrow.down", "Célula de baixo", below)
                button("return", "Nova linha na célula", newLine)
                button("ellipsis", "Linha, coluna e tabela", more)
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
    var themed = Themed()
    @Binding var text: String
    let align: MarkdownTable.Align
    let bold: Bool
    let key: (TableKey) -> Void
    let paste: (String) -> Bool
    let ended: () -> Void
    /// Abre a folha de linha/coluna (iPhone).
    let menu: () -> Void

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
        (view as? CellTextView)?.menu = menu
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
