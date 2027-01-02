#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Linha ou coluna inteira (TL-52).
enum TableAxis: Hashable { case row(Int), column(Int) }

enum TableSection: String, CaseIterable, Identifiable {
    case row = "Linha", column = "Coluna", table = "Tabela"
    var id: String { rawValue }

    init?(smoke: String) {
        switch smoke {
        case "row": self = .row
        case "column": self = .column
        case "table": self = .table
        default: return nil
        }
    }
}

enum TableClipboard {
    static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

/// Uma ação de linha ou coluna; o mesmo rol serve ao menu do Mac, à folha do iPhone e ao clique direito.
struct TableChoice: Identifiable {
    var title: String
    var symbol: String
    var edit: MarkdownTable.Edit
    var hint: String? = nil
    var shortcut: (key: KeyEquivalent, modifiers: EventModifiers)? = nil
    var separated = false
    var destructive = false
    var checked = false
    var id: String { title }

    static func title(_ axis: TableAxis, in table: MarkdownTable) -> String {
        switch axis {
        case .row(let r):
            return r == 0 ? "Linha de cabeçalho" : "Linha \(r)"
        case .column(let c):
            let name = table[MarkdownTable.Cell(0, c)].replacingOccurrences(of: "\n", with: " ")
            return name.isEmpty ? "Coluna \(c + 1)" : "Coluna “\(name)”"
        }
    }

    static func list(_ axis: TableAxis, in table: MarkdownTable) -> [TableChoice] {
        switch axis {
        case .row(let r): return row(r, in: table)
        case .column(let c): return column(c, in: table)
        }
    }

    private static func row(_ r: Int, in table: MarkdownTable) -> [TableChoice] {
        var out: [TableChoice] = []
        if r > 0 { out.append(TableChoice(title: "Inserir linha acima", symbol: "arrow.up.to.line", edit: .insertRow(r))) }
        out.append(TableChoice(title: "Inserir linha abaixo", symbol: "arrow.down.to.line", edit: .insertRow(r + 1)))
        out.append(TableChoice(title: "Duplicar linha", symbol: "plus.square.on.square", edit: .duplicateRow(r),
                               hint: "⌘D", shortcut: ("d", .command)))
        out.append(TableChoice(title: "Limpar linha", symbol: "eraser", edit: .clearRow(r)))
        if r > 1 {
            out.append(TableChoice(title: "Mover para cima", symbol: "arrow.up", edit: .moveRow(r, to: r - 1),
                                   hint: "⌥⇧↑", shortcut: (.upArrow, [.option, .shift]), separated: true))
        }
        if r > 0, r + 1 < table.rowCount {
            out.append(TableChoice(title: "Mover para baixo", symbol: "arrow.down", edit: .moveRow(r, to: r + 1),
                                   hint: "⌥⇧↓", shortcut: (.downArrow, [.option, .shift]), separated: r <= 1))
        }
        if r > 0, table.rowCount > 2 {
            out.append(TableChoice(title: "Excluir linha", symbol: "trash", edit: .removeRow(r),
                                   hint: "⌫", shortcut: (.delete, []), separated: true, destructive: true))
        }
        return out
    }

    private static func column(_ c: Int, in table: MarkdownTable) -> [TableChoice] {
        let align = table.aligns.indices.contains(c) ? table.aligns[c] : .none
        var out = [
            TableChoice(title: "Inserir coluna à esquerda", symbol: "arrow.left.to.line", edit: .insertColumn(c)),
            TableChoice(title: "Inserir coluna à direita", symbol: "arrow.right.to.line", edit: .insertColumn(c + 1)),
            TableChoice(title: "Duplicar coluna", symbol: "plus.square.on.square", edit: .duplicateColumn(c),
                        hint: "⌘D", shortcut: ("d", .command)),
            TableChoice(title: "Limpar coluna", symbol: "eraser", edit: .clearColumn(c)),
        ]
        if c > 0 {
            out.append(TableChoice(title: "Mover à esquerda", symbol: "arrow.left", edit: .moveColumn(c, to: c - 1),
                                   hint: "⌥⇧←", shortcut: (.leftArrow, [.option, .shift]), separated: true))
        }
        if c + 1 < table.columnCount {
            out.append(TableChoice(title: "Mover à direita", symbol: "arrow.right", edit: .moveColumn(c, to: c + 1),
                                   hint: "⌥⇧→", shortcut: (.rightArrow, [.option, .shift]), separated: c == 0))
        }
        out += [
            TableChoice(title: "Alinhar à esquerda", symbol: "text.alignleft", edit: .align(.left, column: c),
                        separated: true, checked: align == .left || align == .none),
            TableChoice(title: "Centralizar", symbol: "text.aligncenter", edit: .align(.center, column: c),
                        checked: align == .center),
            TableChoice(title: "Alinhar à direita", symbol: "text.alignright", edit: .align(.right, column: c),
                        checked: align == .right),
            TableChoice(title: "Ordenar A → Z", symbol: "arrow.down.circle", edit: .sort(column: c, ascending: true),
                        separated: true),
            TableChoice(title: "Ordenar Z → A", symbol: "arrow.up.circle", edit: .sort(column: c, ascending: false)),
        ]
        if table.columnCount > 1 {
            out.append(TableChoice(title: "Excluir coluna", symbol: "trash", edit: .removeColumn(c),
                                   hint: "⌫", shortcut: (.delete, []), separated: true, destructive: true))
        }
        return out
    }
}

/// O menu "Opções da tabela": o mesmo no popover do Mac e na folha do iPhone.
struct TableOptionsList: View {
    var themed = Themed()
    @Binding var headerRow: Bool
    @Binding var headerColumn: Bool
    @Binding var wrap: Bool
    @Binding var fit: Bool
    let resetWidths: (() -> Void)?
    let undo: (() -> Void)?
    let paste: () -> Void
    let copyMarkdown: () -> Void
    let copyCSV: () -> Void
    let editSource: () -> Void
    let delete: () -> Void
    let pageWidth: Binding<Bool>
    /// A nota já está em largura total: marcado e sem clique.
    let pageLocked: Bool

    #if os(macOS)
    private let row: CGFloat = 30
    #else
    private let row: CGFloat = 46
    #endif

    var body: some View {
        VStack(spacing: 0) {
            toggle("Linha de cabeçalho", "rectangle.topthird.inset.filled", $headerRow)
            toggle("Coluna de cabeçalho", "rectangle.leftthird.inset.filled", $headerColumn)
            toggle("Quebrar linhas", "text.append", $wrap)
            toggle("Ajustar à largura da página", "arrow.left.and.right", $fit)
            #if os(macOS)
            toggle("Usar largura da página", "arrow.left.and.line.vertical.and.arrow.right",
                   pageLocked ? .constant(true) : pageWidth)
                .disabled(pageLocked)
            #endif
            line
            if let undo { action("Desfazer", "arrow.uturn.backward", undo) }
            if let resetWidths { action("Larguras automáticas", "arrow.left.and.right.square", resetWidths) }
            action("Colar CSV/TSV", "doc.on.clipboard", paste)
            action("Copiar como Markdown", "doc.on.doc", copyMarkdown)
            action("Copiar como CSV", "tablecells", copyCSV)
            action("Editar Markdown", "pencil", editSource)
            line
            action("Excluir tabela", "trash", destructive: true, delete)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }

    private var line: some View {
        Rectangle().fill(TLColor.line).frame(height: 1).padding(.vertical, 4)
    }

    private func label(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 20)
            Text(title).lineLimit(1)
        }
        .font(.callout)
    }

    private func toggle(_ title: String, _ symbol: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            label(title, symbol).foregroundStyle(TLColor.text).frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .tint(TLColor.accent)
        #if os(macOS)
        .controlSize(.small)
        #endif
        .padding(.horizontal, 6)
        .frame(minHeight: row)
    }

    private func action(_ title: String, _ symbol: String, destructive: Bool = false,
                        _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            label(title, symbol)
                .foregroundStyle(destructive ? TLColor.bad : TLColor.text)
                .frame(maxWidth: .infinity, minHeight: row, alignment: .leading)
                .padding(.horizontal, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#if os(iOS)
/// Folha do iPhone: Linha · Coluna · Tabela, com alvos de 44 pt ou mais.
struct TableSheet<Options: View>: View {
    var themed = Themed()
    let title: String
    @Binding var section: TableSection
    let choices: [TableChoice]
    let pick: (TableChoice) -> Void
    let close: () -> Void
    let measured: (CGFloat) -> Void
    @ViewBuilder let options: () -> Options

    @State private var headHeight: CGFloat = 0
    @State private var bodyHeight: CGFloat = 0

    private var height: CGFloat { headHeight > 0 && bodyHeight > 0 ? headHeight + bodyHeight + 10 : 0 }

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 10) {
            KSheetHeader(title: title, close: close)
            HStack(spacing: 2) {
                ForEach(TableSection.allCases) { item in
                    Button { section = item } label: {
                        Text(item.rawValue).font(.callout.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(section == item ? TLColor.bg : Color.clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(section == item ? .isSelected : [])
                }
            }
            .padding(3)
            .background(TLColor.card2, in: Capsule())
            .padding(.horizontal, 16)
            }
            .background(reader($headHeight))
            ScrollView {
                VStack(spacing: 0) {
                if section == .table {
                    options().padding(.horizontal, 8).padding(.bottom, 16)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                        ForEach(choices) { choice in
                            Button { pick(choice) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: choice.checked ? "checkmark" : choice.symbol).frame(width: 18)
                                    Text(choice.title).lineLimit(2).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(choice.destructive ? TLColor.bad : TLColor.text)
                                .padding(.horizontal, 14)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(TLColor.card2, in: Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(choice.checked ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 16)
                    // folga para a última opção não colar na barra de início
                    .padding(.bottom, 16)
                }
                }
                .background(reader($bodyHeight))
            }
        }
        .foregroundStyle(TLColor.text)
        .onChange(of: height) { _, value in measured(value) }
        .presentationDetents(height > 0 ? [.height(height), .large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
        .modifier(KMenuSurface())
    }

    private func reader(_ value: Binding<CGFloat>) -> some View {
        GeometryReader { geo in
            Color.clear
                .onAppear { value.wrappedValue = geo.size.height }
                .onChange(of: geo.size.height) { _, new in value.wrappedValue = new }
        }
    }
}
#endif
#endif
