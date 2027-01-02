#if canImport(SwiftUI)
import SwiftUI

/// Controles no desenho do app, iguais no Mac e no iPhone, no lugar dos padrões do sistema.
private enum PillMetrics {
    #if os(iOS)
    static let font = Font.footnote.weight(.semibold)
    static let height: CGFloat = 36
    static let row: CGFloat = 44
    static let inset: CGFloat = 10
    #else
    static let font = Font.system(size: 12, weight: .semibold)
    static let height: CGFloat = 24
    static let row: CGFloat = 28
    static let inset: CGFloat = 12
    #endif
}

/// Escolha de responsável: "Eu" esconde o que está com os agentes.
public struct AssigneePill: View {
    var themed = Themed()
    private let tasks: [TaskItem]
    @Binding private var stored: String
    private let fallback: AssigneeScope

    private let allowsMine: Bool
    private let shrinks: Bool

    public init(tasks: [TaskItem], stored: Binding<String>, fallback: AssigneeScope,
                allowsMine: Bool = true, shrinks: Bool = false) {
        self.allowsMine = allowsMine
        self.shrinks = shrinks
        self.tasks = tasks
        self._stored = stored
        self.fallback = fallback
    }

    public var body: some View {
        let selected = AssigneeScope(stored: stored, fallback: fallback)
        KDropdown("Responsável",
                  selection: Binding(get: { selected }, set: { stored = $0.stored }),
                  options: AssigneeScope.options(tasks, selected: selected)
                      .filter { allowsMine || $0 != .mine }
                      .map { KOption<AssigneeScope>($0, $0 == .mine ? "Só minhas" : $0.title) },
                  shrinks: shrinks)
    }
}

/// Escolha única entre poucas opções. `expands` divide a largura toda (iPhone).
public struct PillSegments<Value: Hashable>: View {
    var themed = Themed()
    private let label: String
    private let options: [Value]
    private let title: (Value) -> String
    private let expands: Bool
    @Binding private var selection: Value

    public init(_ label: String, selection: Binding<Value>, options: [Value], expands: Bool = false,
                title: @escaping (Value) -> String) {
        self.label = label
        self._selection = selection
        self.options = options
        self.expands = expands
        self.title = title
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { segment($0) }
        }
        .padding(3)
        .background(TLColor.card2, in: Capsule())
        .overlay(Capsule().strokeBorder(TLColor.edge))
        .fixedSize(horizontal: !expands, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func segment(_ option: Value) -> some View {
        let selected = option == selection
        return Button { selection = option } label: {
            Text(title(option))
                .font(PillMetrics.font)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 12)
                .frame(maxWidth: expands ? .infinity : nil, minHeight: PillMetrics.height)
                .foregroundStyle(selected ? TLColor.text : TLColor.muted)
                .background {
                    // selecionado é uma superfície elevada, não um bloco preto (I09)
                    if selected {
                        Capsule().fill(TLColor.card)
                            .shadow(color: Color.black.opacity(0.14), radius: 3, y: 1)
                            .overlay(Capsule().strokeBorder(TLColor.edge))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Liga e desliga. O estado aparece no preenchimento e no ícone, não só na cor.
public struct PillToggle: View {
    var themed = Themed()
    private let title: String
    @Binding private var isOn: Bool

    public init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        self._isOn = isOn
    }

    public var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                Text(title).lineLimit(1)
            }
            .font(PillMetrics.font)
            .padding(.horizontal, PillMetrics.inset)
            .frame(minHeight: PillMetrics.height + 6)
            .foregroundStyle(isOn ? TLColor.text : TLColor.muted)
            .background(isOn ? TLColor.card : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(isOn ? TLColor.edge : TLColor.line))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityValue(isOn ? "ligado" : "desligado")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Filtro de projeto: o mesmo dropdown do resto do app, com a bolinha da cor.
public struct ProjectPill: View {
    var themed = Themed()
    private let projects: [Project]
    @Binding private var selection: UUID?

    private let shrinks: Bool

    public init(projects: [Project], selection: Binding<UUID?>, shrinks: Bool = false) {
        self.shrinks = shrinks
        self.projects = projects
        self._selection = selection
    }

    public var body: some View {
        KDropdown("Projeto", selection: $selection,
                  options: [KOption<UUID?>(nil, "Todos os projetos")]
                    + projects.map { KOption<UUID?>($0.id, $0.name, dot: TLColor.project($0.color)) },
                  shrinks: shrinks)
    }
}
#endif
