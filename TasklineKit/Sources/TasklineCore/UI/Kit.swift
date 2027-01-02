#if canImport(SwiftUI)
import SwiftUI

/// Botões e listas do Kuroe: um só desenho no lugar dos controles azuis e cinza do sistema.
public enum KButtonKind: Sendable { case primary, secondary, quiet, destructive }

public struct AeliraButtonStyle: ButtonStyle {
    private let kind: KButtonKind
    /// Margem menor nas laterais, para quatro botões caberem numa linha só.
    private var compact = false
    public init(filled: Bool = false, compact: Bool = false) {
        kind = filled ? .primary : .secondary
        self.compact = compact
    }
    public init(_ kind: KButtonKind, compact: Bool = false) {
        self.kind = kind
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        KButtonBody(configuration: configuration, kind: kind, compact: compact)
    }
}

private struct KButtonBody: View {
    var themed = Themed()
    let configuration: ButtonStyleConfiguration
    let kind: KButtonKind
    var compact = false
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    var body: some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, compact ? 10 : 14)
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
        KSwitchBody(configuration: configuration, hideLabel: hideLabel)
    }
}

private struct KSwitchBody: View {
    var themed = Themed()
    let configuration: ToggleStyleConfiguration
    let hideLabel: Bool

    var body: some View {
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
    var themed = Themed()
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
    /// Várias escolhas: caixinha na linha e o menu continua aberto.
    public var keepsOpen: Bool
    /// "Sem …" e afins: separada das escolhas por um fio.
    public var separated: Bool
    public var count: Int?
    /// Atalho mostrado à direita.
    public var hint: String? = nil
    public var action: () -> Void

    public init(_ title: String, id: String? = nil, symbol: String? = nil, dot: Color? = nil, checked: Bool = false,
                destructive: Bool = false, font: Font? = nil, keepsOpen: Bool = false, separated: Bool = false,
                count: Int? = nil, action: @escaping () -> Void) {
        self.font = font
        self.id = id ?? title
        self.title = title
        self.symbol = symbol
        self.dot = dot
        self.checked = checked
        self.destructive = destructive
        self.keepsOpen = keepsOpen
        self.separated = separated
        self.count = count
        self.action = action
    }
}

/// O que aceita um valor digitado: "Usar “x”" ou "Criar “x”".
public struct KCreate {
    public var verb: String
    public var action: (String) -> Void

    public init(_ verb: String = "Usar", action: @escaping (String) -> Void) {
        self.verb = verb
        self.action = action
    }
}

/// A superfície dos menus: a do tema, em vidro ou sólida.
struct KMenuSurface: ViewModifier {
    var themed = Themed()
    @Environment(\.accessibilityReduceTransparency) private var reduce

    func body(content: Content) -> some View {
        if Appearance.surface == .glass, !reduce {
            content.background(TLColor.card.opacity(0.35)).presentationBackground(.ultraThinMaterial)
        } else {
            content.background(TLColor.card).presentationBackground(TLColor.card)
        }
    }
}

/// Folha do iPhone para os dropdowns: puxador, título, fechar (e voltar, quando há um passo antes).
struct KSheetHeader: View {
    var themed = Themed()
    let title: String
    var back: (() -> Void)? = nil
    let close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let back { round("chevron.left", "Voltar", back) }
            Text(title).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            round("xmark", "Fechar", close)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 6)
    }

    private func round(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.callout.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(TLColor.card2, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// O painel aberto: setas, Enter, Esc, Tab e digitar para filtrar.
struct KList: View {
    var themed = Themed()
    let title: String
    let items: [KItem]
    var create: KCreate? = nil
    var prompt = "Filtrar…"
    /// Dentro de outro painel (o dos filtros), que já dá largura, fundo e título.
    var embedded = false
    /// No painel dos filtros escolher uma propriedade não fecha nada.
    var closesOnPick = true
    /// Busca mesmo com poucos itens.
    var searchable = false
    var filterable = true
    var maxHeight: CGFloat = 320
    let close: () -> Void
    @State private var query = ""
    @State private var cursor = 0
    @FocusState private var focused: Bool

    private var shown: [KItem] {
        var out = query.isEmpty ? items : items.filter { $0.title.localizedStandardContains(query) }
        let typed = query.trimmingCharacters(in: .whitespaces)
        if let create, !typed.isEmpty, !items.contains(where: { $0.title.localizedCaseInsensitiveCompare(typed) == .orderedSame }) {
            out.append(KItem("\(create.verb) “\(typed)”", id: "__create", symbol: "plus") { create.action(typed) })
        }
        return out
    }

    private var filtering: Bool { filterable && (searchable || items.count > 7 || create != nil) }

    var body: some View {
        let shown = shown
        VStack(spacing: 4) {
            #if os(iOS)
            if !embedded { KSheetHeader(title: title, close: close) }
            #endif
            if filtering {
                TextField(prompt, text: $query)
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
                        if shown.allSatisfy({ $0.id == "__create" }) {
                            Text("Nada encontrado.").font(.callout).foregroundStyle(TLColor.muted).padding(8)
                        }
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                            if item.separated, index > 0 {
                                Rectangle().fill(TLColor.line).frame(height: 1).padding(.vertical, 4)
                            }
                            row(item, highlighted: index == cursor)
                                .id(index)
                                .onHover { if $0 { cursor = index } }
                        }
                    }
                }
                .scrollIndicators(.never)
                .onChange(of: cursor) { _, index in proxy.scrollTo(index) }
            }
            #if os(macOS)
            .frame(height: min(height(shown), maxHeight))
            #endif
        }
        .padding(6)
        .foregroundStyle(TLColor.text)
        #if os(macOS)
        .frame(width: embedded ? nil : 260)
        .focusable(!filtering)
        .focused($focused, equals: true)
        .focusEffectDisabled()
        #endif
        .onKeyPress(.downArrow) { move(1, shown.count) }
        .onKeyPress(.upArrow) { move(-1, shown.count) }
        .onKeyPress(.return) { pick(shown); return .handled }
        .onKeyPress(.escape) { close(); return .handled }
        .onKeyPress(.tab) { close(); return .handled }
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

    private func height(_ shown: [KItem]) -> CGFloat {
        let rows = max(shown.count, 1) + (shown.allSatisfy { $0.id == "__create" } && !shown.isEmpty ? 1 : 0)
        let dividers = shown.dropFirst().filter(\.separated).count
        return CGFloat(rows) * KMetrics.row + CGFloat(dividers) * 9
    }

    private func row(_ item: KItem, highlighted: Bool) -> some View {
        Button {
            run(item)
        } label: {
            HStack(spacing: 8) {
                if item.keepsOpen {
                    Image(systemName: item.checked ? "checkmark.square.fill" : "square")
                        .foregroundStyle(item.checked ? TLColor.accentText : TLColor.muted)
                }
                if let dot = item.dot { Circle().fill(dot).frame(width: 9, height: 9) }
                if let symbol = item.symbol { Image(systemName: symbol).frame(width: 18) }
                Text(item.title).font(item.font).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if let hint = item.hint { Text(hint).font(.caption).foregroundStyle(TLColor.muted) }
                if let count = item.count { Text("\(count)").font(.caption).foregroundStyle(TLColor.muted) }
                if item.checked, !item.keepsOpen { Image(systemName: "checkmark").foregroundStyle(TLColor.accentText) }
            }
            .font(.callout)
            .foregroundStyle(item.destructive ? TLColor.bad : TLColor.text)
            .padding(.horizontal, 8)
            .frame(height: KMetrics.row)
            .background(highlighted ? TLColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(item.checked ? .isSelected : [])
    }

    private func run(_ item: KItem) {
        if closesOnPick, !item.keepsOpen { close() }
        item.action()
    }

    private func move(_ step: Int, _ count: Int) -> KeyPress.Result {
        if count > 0 { cursor = (cursor + step + count) % count }
        return .handled
    }

    private func pick(_ shown: [KItem]) {
        guard shown.indices.contains(cursor) else { return }
        run(shown[cursor])
    }
}

private struct KMenuOpenKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// O gatilho se pinta de "aberto" enquanto o menu dele está na tela.
    var kMenuOpen: Bool {
        get { self[KMenuOpenKey.self] }
        set { self[KMenuOpenKey.self] = newValue }
    }
}

/// Qualquer rótulo que abre um painel: popover no Mac, folha própria no iPhone.
struct KPanel<Label: View, Panel: View>: View {
    var themed = Themed()
    let title: String
    /// Folha alta: quando há busca ou conteúdo grande.
    let tall: Bool
    @ViewBuilder let panel: (_ close: @escaping () -> Void) -> Panel
    @ViewBuilder let label: () -> Label
    @State private var open = false
    @FocusState private var focused: Bool

    var body: some View {
        Button { open.toggle() } label: { label().environment(\.kMenuOpen, open).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .focused($focused)
            .kFocusRing(Capsule(), focused: focused)
            .accessibilityLabel(title)
            #if os(iOS)
            .sheet(isPresented: $open) {
                panel { open = false }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .presentationDetents(tall ? [.large] : [.medium])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(34)
                    .modifier(KMenuSurface())
            }
            #else
            .popover(isPresented: $open) { panel { open = false }.modifier(KMenuSurface()) }
            // ao fechar, o foco volta para quem abriu
            .onChange(of: open) { _, value in if !value, KeyboardNavigation.shared.active { focused = true } }
            #endif
    }
}

/// Lista de escolhas ou de ações atrás de qualquer rótulo.
public struct KMenu<Label: View>: View {
    var themed = Themed()
    private let title: String
    private let items: () -> [KItem]
    private let create: KCreate?
    private let label: Label

    public init(_ title: String, create: KCreate? = nil, items: @escaping () -> [KItem], @ViewBuilder label: () -> Label) {
        self.title = title
        self.create = create
        self.items = items
        self.label = label()
    }

    public var body: some View {
        KPanel(title: title, tall: create != nil || items().count > 7) { close in
            KList(title: title, items: items(), create: create, close: close)
        } label: { label }
    }
}

/// `field` é a cápsula cheia; `inline` (listas de propriedades) só ganha fundo sob o ponteiro ou aberta.
public enum KCapsuleStyle: Sendable { case field, inline }

/// A cápsula com o rótulo e a setinha, gatilho de todo dropdown.
public struct KCapsule: View {
    var themed = Themed()
    private let text: String
    private let dot: Color?
    private let symbol: String?
    private let empty: Bool
    private let style: KCapsuleStyle
    private let chevron: Bool
    @State private var hover = false
    @Environment(\.kMenuOpen) private var open
    @Environment(\.isEnabled) private var enabled
    #if os(iOS)
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 14
    #else
    private let size: CGFloat = 12.5
    #endif

    public init(_ text: String, dot: Color? = nil, symbol: String? = nil, empty: Bool = false,
                style: KCapsuleStyle = .field, chevron: Bool = false) {
        self.chevron = chevron
        self.text = text
        self.dot = dot
        self.symbol = symbol
        self.empty = empty
        self.style = style
    }

    public var body: some View {
        let active = hover || open
        let bare = style == .inline && !active
        HStack(spacing: 8) {
            if let dot { Circle().fill(dot).frame(width: 9, height: 9) }
            if let symbol { Image(systemName: symbol) }
            Text(text).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(TLColor.muted)
                // em linha, a setinha do Mac só aparece sob o ponteiro
                .opacity(style == .inline && !active && !Self.touch && !chevron ? 0 : 1)
        }
        .font(.system(size: size, weight: .semibold))
        .foregroundStyle(empty ? TLColor.muted : TLColor.text)
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .frame(minHeight: KMetrics.control)
        .background(active ? TLColor.accentSoft : bare ? Color.clear : TLColor.card2, in: Capsule())
        .overlay {
            Capsule().strokeBorder(active ? TLColor.accentText : bare ? Color.clear : TLColor.edge,
                                   style: StrokeStyle(lineWidth: 1, dash: empty && !active && !bare ? [3, 3] : []))
        }
        .opacity(enabled ? 1 : 0.45)
        .contentShape(Capsule())
        .onHover { hover = $0 && enabled }
    }

    #if os(iOS)
    private static let touch = true
    #else
    private static let touch = false
    #endif
}

public struct KOption<Value: Hashable> {
    public var value: Value
    public var title: String
    public var dot: Color?
    /// A escolha que significa "nada": fica separada e o gatilho mostra "Definir".
    public var unset: Bool

    public init(_ value: Value, _ title: String, dot: Color? = nil, unset: Bool = false) {
        self.value = value
        self.title = title
        self.dot = dot
        self.unset = unset
    }
}

/// Escolha única: o único dropdown do app.
public struct KDropdown<Value: Hashable>: View {
    var themed = Themed()
    private let label: String
    private let options: [KOption<Value>]
    @Binding private var selection: Value

    /// `shrinks` deixa o rótulo truncar quando a largura acaba.
    private let shrinks: Bool
    private let style: KCapsuleStyle
    private let create: KCreate?

    public init(_ label: String, selection: Binding<Value>, options: [KOption<Value>], shrinks: Bool = false,
                style: KCapsuleStyle = .field, create: KCreate? = nil) {
        self.shrinks = shrinks
        self.style = style
        self.create = create
        self.label = label
        self._selection = selection
        self.options = options
    }

    public var body: some View {
        let current = options.first { $0.value == selection }
        KMenu(label, create: create) {
            options.enumerated().map { index, option in
                KItem(option.title, id: String(index), dot: option.dot, checked: option.value == selection,
                      separated: option.unset) {
                    selection = option.value
                }
            }
        } label: {
            KCapsule(current.map { $0.unset ? "Definir" : $0.title } ?? "Definir", dot: current?.dot,
                     empty: current?.unset ?? true, style: style)
        }
        .fixedSize(horizontal: !shrinks, vertical: true)
        .accessibilityValue(current?.title ?? "")
    }
}

/// Cor: amostras com nome, cinco por linha, e "Sem cor".
public struct KColorDropdown: View {
    var themed = Themed()
    private let label: String
    @Binding private var selection: String?
    private let style: KCapsuleStyle

    public init(_ label: String, selection: Binding<String?>, style: KCapsuleStyle = .field) {
        self.label = label
        self._selection = selection
        self.style = style
    }

    public var body: some View {
        KPanel(title: label, tall: false) { close in
            VStack(spacing: 8) {
                #if os(iOS)
                KSheetHeader(title: label, close: close)
                #endif
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 6) {
                    ForEach(TLPalette.names, id: \.self) { name in
                        Button { selection = name; close() } label: { swatch(name) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Cor " + TLPalette.title(name))
                            .accessibilityAddTraits(selection == name ? .isSelected : [])
                    }
                }
                Rectangle().fill(TLColor.line).frame(height: 1)
                Button { selection = nil; close() } label: {
                    HStack {
                        Text("Sem cor")
                        Spacer()
                        if selection == nil { Image(systemName: "checkmark").foregroundStyle(TLColor.accentText) }
                    }
                    .font(.callout)
                    .padding(.horizontal, 8)
                    .frame(height: KMetrics.row)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(8)
            .foregroundStyle(TLColor.text)
            #if os(macOS)
            .frame(width: 292)
            #endif
        } label: {
            KCapsule(selection.map(TLPalette.title) ?? "Definir", dot: selection.map { TLColor.project($0) }, empty: selection == nil,
                     style: style)
        }
        .fixedSize()
        .accessibilityValue(selection.map(TLPalette.title) ?? "Sem cor")
    }

    private func swatch(_ name: String) -> some View {
        VStack(spacing: 4) {
            Circle().fill(TLColor.project(name)).frame(width: 26, height: 26)
                .overlay(Circle().strokeBorder(TLColor.text, lineWidth: selection == name ? 2 : 0))
            Text(TLPalette.title(name)).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(selection == name ? TLColor.text : TLColor.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
    }
}

/// Data numa cápsula de dropdown: o seletor atual dentro do painel, com "Sem …" no fim.
public struct KDateDropdown: View {
    var themed = Themed()
    private let label: String
    @Binding private var date: Date?
    private let time: Bool
    private let fallback: Date
    private let clear: String
    private let style: KCapsuleStyle

    public init(_ label: String, date: Binding<Date?>, time: Bool = false, fallback: Date, clear: String,
                style: KCapsuleStyle = .field) {
        self.label = label
        self._date = date
        self.time = time
        self.fallback = fallback
        self.clear = clear
        self.style = style
    }

    private func text(_ date: Date) -> String {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "pt_BR"))
        return date.formatted(time ? style.hour().minute() : style)
    }

    public var body: some View {
        KPanel(title: label, tall: true) { close in
            VStack(spacing: 8) {
                #if os(iOS)
                KSheetHeader(title: label, close: close)
                #endif
                DatePicker(label, selection: Binding(get: { date ?? fallback }, set: { date = $0 }),
                           displayedComponents: time ? [.date, .hourAndMinute] : [.date])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(TLColor.accent)
                    .environment(\.locale, Locale(identifier: "pt_BR"))
                HStack {
                    if date == nil {
                        Button("Definir " + text(fallback)) { date = fallback; close() }
                            .buttonStyle(AeliraButtonStyle(.primary))
                    } else {
                        Button(clear) { date = nil; close() }.buttonStyle(AeliraButtonStyle(.quiet))
                        Spacer()
                        Button("OK") { close() }.buttonStyle(AeliraButtonStyle())
                    }
                }
            }
            .padding(12)
            #if os(macOS)
            .frame(width: 292)
            #endif
        } label: {
            KCapsule(date.map(text) ?? "Definir", empty: date == nil, style: style)
        }
        .fixedSize()
        .accessibilityValue(date.map(text) ?? clear)
    }
}

/// Máscara que esmaece 24 pt na borda onde há conteúdo escondido.
struct EdgeFade: View {
    var themed = Themed()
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
