#if canImport(SwiftUI)
import SwiftUI

/// Botões e listas do Kuroe: um só desenho no lugar dos controles azuis e cinza do sistema.
public enum KButtonKind: Sendable { case primary, secondary, quiet, destructive }

public struct AeliraButtonStyle: ButtonStyle {
    private let kind: KButtonKind
    public init(filled: Bool = false) { kind = filled ? .primary : .secondary }
    public init(_ kind: KButtonKind) { self.kind = kind }

    public func makeBody(configuration: Configuration) -> some View {
        KButtonBody(configuration: configuration, kind: kind)
    }
}

private struct KButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: KButtonKind
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    var body: some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: KMetrics.control)
            .foregroundStyle(enabled || kind != .primary ? text : TLColor.muted)
            .background(enabled || kind != .primary ? fill : TLColor.card2, in: Capsule())
            .overlay(Capsule().strokeBorder(kind == .quiet || (kind == .primary && enabled) ? Color.clear : TLColor.edge))
            .brightness(hover && enabled ? 0.05 : 0)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(enabled || kind == .primary ? 1 : 0.45)
            .contentShape(Capsule())
            .kFocusRing(Capsule())
            .onHover { hover = $0 }
    }

    private var text: Color {
        switch kind {
        case .primary: return TLColor.onAccent
        case .secondary: return TLColor.text
        case .quiet: return TLColor.muted
        case .destructive: return TLColor.bad
        }
    }

    private var fill: Color {
        switch kind {
        case .primary: return TLColor.accent
        case .quiet: return hover ? TLColor.card2 : Color.clear
        case .secondary, .destructive: return TLColor.card2
        }
    }
}

enum KMetrics {
    #if os(iOS)
    static let control: CGFloat = 44
    static let row: CGFloat = 44
    #else
    static let control: CGFloat = 32
    static let row: CGFloat = 32
    #endif
}

/// Liga e desliga na cor de destaque do tema.
public struct KSwitchStyle: ToggleStyle {
    private let hideLabel: Bool
    public init(hideLabel: Bool = false) { self.hideLabel = hideLabel }

    public func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                if !hideLabel { configuration.label }
                Capsule()
                    .fill(configuration.isOn ? TLColor.accent : TLColor.card2)
                    .overlay(Capsule().strokeBorder(TLColor.edge))
                    .frame(width: 36, height: 22)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? TLColor.onAccent : TLColor.muted).padding(3)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "ligado" : "desligado")
    }
}

extension ToggleStyle where Self == KSwitchStyle {
    public static var kuroe: KSwitchStyle { KSwitchStyle() }
    public static var kuroeHidden: KSwitchStyle { KSwitchStyle(hideLabel: true) }
}

/// Menos e mais, no lugar do Stepper do sistema.
public struct KStepper: View {
    private let title: String
    @Binding private var value: Int
    private let range: ClosedRange<Int>

    public init(_ title: String, value: Binding<Int>, in range: ClosedRange<Int>) {
        self.title = title
        self._value = value
        self.range = range
    }

    public var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.callout)
            button("minus", -1)
            button("plus", 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
    }

    private func button(_ symbol: String, _ by: Int) -> some View {
        Button { step(by) } label: {
            Image(systemName: symbol)
                .frame(width: KMetrics.control, height: KMetrics.control)
                .background(TLColor.card2, in: Circle())
                .overlay(Circle().strokeBorder(TLColor.edge))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!range.contains(value + by))
    }

    private func step(_ by: Int) {
        if range.contains(value + by) { value += by }
    }
}

/// Data numa cápsula; o calendário abre em cima, na cor do tema.
public struct KDateField: View {
    private let title: String
    @Binding private var date: Date
    private let time: Bool
    @State private var open = false

    public init(_ title: String, date: Binding<Date>, time: Bool = false) {
        self.title = title
        self._date = date
        self.time = time
    }

    private var shown: String {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "pt_BR"))
        return date.formatted(time ? style.hour().minute() : style)
    }

    public var body: some View {
        Button { open.toggle() } label: { KCapsule(shown, symbol: "calendar") }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(shown)
            .popover(isPresented: $open) {
                DatePicker(title, selection: $date, displayedComponents: time ? [.date, .hourAndMinute] : [.date])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(TLColor.accent)
                    .environment(\.locale, Locale(identifier: "pt_BR"))
                    .padding(12)
                    .frame(minWidth: 280)
                    .presentationCompactAdaptation(.popover)
                    .presentationBackground(TLColor.card)
            }
    }
}

/// Uma linha de lista: escolha (com check) ou ação.
public struct KItem: Identifiable {
    public var id: String
    public var title: String
    public var symbol: String?
    public var dot: Color?
    public var checked: Bool
    public var destructive: Bool
    /// Quando a própria linha mostra a fonte que ela escolhe.
    public var font: Font?
    public var action: () -> Void

    public init(_ title: String, id: String? = nil, symbol: String? = nil, dot: Color? = nil, checked: Bool = false,
                destructive: Bool = false, font: Font? = nil, action: @escaping () -> Void) {
        self.font = font
        self.id = id ?? title
        self.title = title
        self.symbol = symbol
        self.dot = dot
        self.checked = checked
        self.destructive = destructive
        self.action = action
    }
}

/// O painel aberto: setas, Enter, Esc e digitar para filtrar.
struct KList: View {
    let title: String
    let items: [KItem]
    let close: () -> Void
    @State private var query = ""
    @State private var cursor = 0
    @FocusState private var focused: Bool

    private var shown: [KItem] {
        query.isEmpty ? items : items.filter { $0.title.localizedStandardContains(query) }
    }

    private var filtering: Bool { items.count > 7 }

    var body: some View {
        let shown = shown
        VStack(spacing: 4) {
            #if os(iOS)
            Text(title).font(.headline).padding(.top, 22).accessibilityAddTraits(.isHeader)
            #endif
            if filtering {
                TextField("Filtrar…", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 10)
                    .frame(height: KMetrics.row)
                    .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 8))
                    .onSubmit { pick(shown) }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                            row(item, highlighted: index == cursor)
                                .id(index)
                                .onHover { if $0 { cursor = index } }
                        }
                        if shown.isEmpty { Text("Nada encontrado.").font(.callout).foregroundStyle(TLColor.muted).padding(8) }
                    }
                }
                .scrollIndicators(.never)
                .onChange(of: cursor) { _, index in proxy.scrollTo(index) }
            }
            #if os(macOS)
            .frame(height: min(CGFloat(max(shown.count, 1)) * KMetrics.row, 320))
            #endif
        }
        .padding(6)
        .foregroundStyle(TLColor.text)
        #if os(macOS)
        .frame(width: 260)
        .background(TLColor.card)
        .focusable(!filtering)
        .focused($focused, equals: true)
        .focusEffectDisabled()
        #endif
        .onKeyPress(.downArrow) { move(1, shown.count) }
        .onKeyPress(.upArrow) { move(-1, shown.count) }
        .onKeyPress(.return) { pick(shown); return .handled }
        .onKeyPress(.escape) { close(); return .handled }
        .onKeyPress(phases: .down) { press in
            // lista curta: digitar também filtra
            guard !filtering, press.modifiers.isEmpty else { return .ignored }
            if press.key == .delete, !query.isEmpty { query.removeLast(); cursor = 0; return .handled }
            guard let c = press.characters.first, c.isLetter || c.isNumber else { return .ignored }
            query.append(c)
            cursor = 0
            return .handled
        }
        .onChange(of: query) { _, _ in cursor = 0 }
        .onAppear {
            cursor = items.firstIndex { $0.checked } ?? 0
            #if os(macOS)
            focused = true
            #endif
        }
    }

    private func row(_ item: KItem, highlighted: Bool) -> some View {
        Button {
            close()
            item.action()
        } label: {
            HStack(spacing: 8) {
                if let dot = item.dot { Circle().fill(dot).frame(width: 9, height: 9) }
                if let symbol = item.symbol { Image(systemName: symbol).frame(width: 18) }
                Text(item.title).font(item.font).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if item.checked { Image(systemName: "checkmark").foregroundStyle(TLColor.accentText) }
            }
            .font(.callout)
            .foregroundStyle(item.destructive ? TLColor.bad : TLColor.text)
            .padding(.horizontal, 8)
            .frame(height: KMetrics.row)
            .background(highlighted ? TLColor.card2 : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(item.checked ? .isSelected : [])
    }

    private func move(_ step: Int, _ count: Int) -> KeyPress.Result {
        if count > 0 { cursor = (cursor + step + count) % count }
        return .handled
    }

    private func pick(_ shown: [KItem]) {
        guard shown.indices.contains(cursor) else { return }
        close()
        shown[cursor].action()
    }
}

/// Qualquer rótulo que abre a lista: popover no Mac, folha no iPhone.
public struct KMenu<Label: View>: View {
    private let title: String
    private let items: () -> [KItem]
    private let label: Label
    @State private var open = false
    @FocusState private var focused: Bool

    public init(_ title: String, items: @escaping () -> [KItem], @ViewBuilder label: () -> Label) {
        self.title = title
        self.items = items
        self.label = label()
    }

    public var body: some View {
        Button { open.toggle() } label: { label.contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .focused($focused)
            .kFocusRing(Capsule(), focused: focused)
            .accessibilityLabel(title)
            #if os(iOS)
            .sheet(isPresented: $open) {
                KList(title: title, items: items(), close: { open = false })
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(TLColor.card)
            }
            #else
            .popover(isPresented: $open) { KList(title: title, items: items(), close: { open = false }) }
            #endif
    }
}

/// A cápsula com o rótulo e a setinha, gatilho de todo dropdown.
public struct KCapsule: View {
    private let text: String
    private let dot: Color?
    private let symbol: String?

    public init(_ text: String, dot: Color? = nil, symbol: String? = nil) {
        self.text = text
        self.dot = dot
        self.symbol = symbol
    }

    public var body: some View {
        HStack(spacing: 6) {
            if let dot { Circle().fill(dot).frame(width: 9, height: 9) }
            if let symbol { Image(systemName: symbol) }
            Text(text).lineLimit(1)
            Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(TLColor.faint)
        }
        .font(.callout.weight(.semibold))
        .foregroundStyle(TLColor.text)
        .padding(.horizontal, 12)
        .frame(minHeight: KMetrics.control)
        .background(TLColor.card2, in: Capsule())
        .overlay(Capsule().strokeBorder(TLColor.edge))
        .contentShape(Capsule())
    }
}

public struct KOption<Value: Hashable> {
    public var value: Value
    public var title: String
    public var dot: Color?

    public init(_ value: Value, _ title: String, dot: Color? = nil) {
        self.value = value
        self.title = title
        self.dot = dot
    }
}

/// Escolha única: o único dropdown do app.
public struct KDropdown<Value: Hashable>: View {
    private let label: String
    private let options: [KOption<Value>]
    @Binding private var selection: Value

    /// `shrinks` deixa o rótulo truncar quando a largura acaba.
    private let shrinks: Bool

    public init(_ label: String, selection: Binding<Value>, options: [KOption<Value>], shrinks: Bool = false) {
        self.shrinks = shrinks
        self.label = label
        self._selection = selection
        self.options = options
    }

    public var body: some View {
        let current = options.first { $0.value == selection }
        KMenu(label) {
            options.enumerated().map { index, option in
                KItem(option.title, id: String(index), dot: option.dot, checked: option.value == selection) {
                    selection = option.value
                }
            }
        } label: {
            KCapsule(current?.title ?? label, dot: current?.dot)
        }
        .fixedSize(horizontal: !shrinks, vertical: true)
        .accessibilityValue(current?.title ?? "")
    }
}
/// Máscara que esmaece 24 pt na borda onde há conteúdo escondido.
struct EdgeFade: View {
    var leading = false
    var trailing = false

    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [leading ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 24)
            Rectangle()
            LinearGradient(colors: [.black, trailing ? .clear : .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 24)
        }
    }
}
#endif
