#if canImport(SwiftUI)
import SwiftUI

/// Controles no desenho do app, iguais no Mac e no iPhone, no lugar dos padrões do sistema.
private enum PillMetrics {
    #if os(iOS)
    static let font = Font.footnote.weight(.semibold)
    static let height: CGFloat = 36
    static let row: CGFloat = 44
    #else
    static let font = Font.system(size: 12, weight: .semibold)
    static let height: CGFloat = 24
    static let row: CGFloat = 28
    #endif
}

/// Escolha única entre poucas opções. `expands` divide a largura toda (iPhone).
public struct PillSegments<Value: Hashable>: View {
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
                .foregroundStyle(selected ? TLColor.bg : TLColor.text)
                .background(selected ? TLColor.text : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Liga e desliga. O estado aparece no preenchimento e no ícone, não só na cor.
public struct PillToggle: View {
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
            .padding(.horizontal, 12)
            .frame(minHeight: PillMetrics.height + 6)
            .foregroundStyle(isOn ? TLColor.bg : TLColor.text)
            .background(isOn ? TLColor.text : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(isOn ? Color.clear : TLColor.edge))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityValue(isOn ? "ligado" : "desligado")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Filtro de projeto: pílula com a bolinha da cor e lista no mesmo desenho.
public struct ProjectPill: View {
    private let projects: [Project]
    @Binding private var selection: UUID?
    @State private var open = false

    public init(projects: [Project], selection: Binding<UUID?>) {
        self.projects = projects
        self._selection = selection
    }

    private var current: Project? { projects.first { $0.id == selection } }

    public var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                dot(current)
                Text(current?.name ?? "Todos os projetos").lineLimit(1)
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(PillMetrics.font)
            .padding(.horizontal, 12)
            .frame(minHeight: PillMetrics.height + 6)
            .foregroundStyle(TLColor.text)
            .overlay(Capsule().strokeBorder(TLColor.edge))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Projeto")
        .accessibilityValue(current?.name ?? "Todos os projetos")
        .popover(isPresented: $open, arrowEdge: .bottom) { list.presentationCompactAdaptation(.popover) }
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 2) {
                row(nil)
                ForEach(projects) { row($0) }
            }
            .padding(6)
        }
        .frame(width: 240, height: min(CGFloat(projects.count + 1) * (PillMetrics.row + 2) + 12, 320))
        .background(TLColor.card)
    }

    private func row(_ project: Project?) -> some View {
        let selected = project?.id == current?.id
        return Button {
            selection = project?.id
            open = false
        } label: {
            HStack(spacing: 8) {
                dot(project)
                Text(project?.name ?? "Todos os projetos").lineLimit(1)
                Spacer(minLength: 8)
                if selected { Image(systemName: "checkmark") }
            }
            .font(PillMetrics.font)
            .padding(.horizontal, 10)
            .frame(height: PillMetrics.row)
            .foregroundStyle(TLColor.text)
            .background(selected ? TLColor.card2 : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Sem projeto escolhido, a bolinha é só o contorno.
    @ViewBuilder private func dot(_ project: Project?) -> some View {
        if let project {
            Circle().fill(TLColor.project(project.color)).frame(width: 9, height: 9)
        } else {
            Circle().strokeBorder(TLColor.edge, lineWidth: 1.5).frame(width: 9, height: 9)
        }
    }
}
#endif
