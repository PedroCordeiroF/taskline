#if canImport(SwiftUI)
import SwiftUI

/// Filtro por propriedade: o botão "Filtrar", o menu em dois passos e as etiquetas do que está ativo.
/// O estado é um `PropertyFilter`, o mesmo valor que consultas futuras vão receber.
struct FilterSetup {
    var filter: Binding<PropertyFilter>
    var facts: [ItemFacts]
    /// Só na lista de tarefas (TL-35).
    var hideAgents: Binding<Bool>? = nil
    var shown: Int
    /// "tarefas" ou "itens".
    var noun = "tarefas"

    var count: Int { filter.wrappedValue.active.count }
    var isOn: Bool { count > 0 || hideAgents?.wrappedValue == true }

    func clear() {
        filter.wrappedValue.clear()
        hideAgents?.wrappedValue = false
    }
}

struct FilterButton: View {
    var themed = Themed()
    let setup: FilterSetup
    /// Só o ícone (a barra estreita do iPhone).
    var compact = false

    var body: some View {
        KPanel(title: "Filtrar", tall: true) { close in
            FilterMenu(setup: setup, close: close)
        } label: {
            if compact {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(TLColor.text)
                    .frame(width: 40, height: 36)
                    .background(setup.count > 0 ? TLColor.accentSoft : TLColor.card2, in: Capsule())
                    .overlay(Capsule().strokeBorder(TLColor.line))
                    .accessibilityLabel(setup.count > 0 ? "Filtrar · \(setup.count)" : "Filtrar")
            } else {
                KCapsule(setup.count > 0 ? "Filtrar · \(setup.count)" : "Filtrar", symbol: "line.3.horizontal.decrease")
            }
        }
        .fixedSize()
    }
}

/// No Mac os valores abrem ao lado das propriedades; no iPhone, na mesma folha, com voltar.
struct FilterMenu: View {
    var themed = Themed()
    let setup: FilterSetup
    let close: () -> Void
    @State private var field: String?

    init(setup: FilterSetup, start: String? = nil, close: @escaping () -> Void) {
        self.setup = setup
        self.close = close
        self._field = State(initialValue: start)
    }

    private var filter: PropertyFilter { setup.filter.wrappedValue }

    var body: some View {
        #if os(iOS)
        VStack(spacing: 4) {
            if let field {
                KSheetHeader(title: FilterProperty.title(field), back: { self.field = nil }, close: close)
                values(field)
            } else {
                KSheetHeader(title: "Filtrar", close: close)
                properties
            }
            Button(action: close) {
                Text("Ver \(setup.shown) \(setup.noun)").frame(maxWidth: .infinity)
            }
            .buttonStyle(AeliraButtonStyle(.primary))
            .padding(12)
        }
        .foregroundStyle(TLColor.text)
        #else
        HStack(alignment: .top, spacing: 0) {
            properties.frame(width: 250)
            if let field {
                Rectangle().fill(TLColor.line).frame(width: 1)
                values(field).frame(width: 268)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(TLColor.text)
        #endif
    }

    private var properties: some View {
        VStack(spacing: 0) {
            KList(title: "Filtrar",
                  items: FilterProperty.available(setup.facts).map { property in
                      let count = filter.values(property.id).count
                      return KItem(property.title, id: property.id, symbol: property.symbol,
                                   count: count > 0 ? count : nil) { field = property.id }
                  },
                  prompt: "Buscar propriedade…", embedded: true, closesOnPick: false, searchable: true, close: close)
            if let hideAgents = setup.hideAgents {
                Rectangle().fill(TLColor.line).frame(height: 1).padding(.horizontal, 6)
                Button { hideAgents.wrappedValue.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: hideAgents.wrappedValue ? "checkmark.square.fill" : "square")
                            .foregroundStyle(hideAgents.wrappedValue ? TLColor.accentText : TLColor.muted)
                        Text("Ocultar tarefas de agentes").lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .frame(height: KMetrics.row)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(hideAgents.wrappedValue ? .isSelected : [])
            }
        }
    }

    private func values(_ field: String) -> some View {
        VStack(spacing: 4) {
            PillSegments("Condição", selection: Binding(get: { filter.isNegated(field) },
                                                        set: { setup.filter.wrappedValue.setNegated(field, $0) }),
                         options: [false, true], expands: true) { $0 ? "não é" : "é" }
                .padding(.horizontal, 6)
                .padding(.top, 6)
            KList(title: FilterProperty.title(field),
                  items: filter.options(field, in: setup.facts).map { option in
                      KItem(option.value, checked: filter.values(field).contains(option.value), keepsOpen: true,
                            count: option.count) { setup.filter.wrappedValue.toggle(field, option.value) }
                  },
                  prompt: "Buscar valor…", embedded: true, closesOnPick: false, searchable: true, close: close)
                .id(field)
            if !filter.values(field).isEmpty {
                Button("Limpar seleção") { setup.filter.wrappedValue.clear(field) }
                    .buttonStyle(AeliraButtonStyle(.quiet))
                    .padding(.bottom, 6)
            }
        }
    }
}

/// "Status é A fazer, Em andamento ×": tocar reabre os valores.
struct FilterChips: View {
    var themed = Themed()
    let setup: FilterSetup

    private var filter: PropertyFilter { setup.filter.wrappedValue }

    var body: some View {
        if setup.isOn {
            TLChipFlow(spacing: 8) {
                ForEach(filter.active) { clause in
                    let values = clause.values.sorted { CollectionPrefs.rank($0) < CollectionPrefs.rank($1) }
                    let text = "\(FilterProperty.title(clause.field)) \(clause.negated ? "não é" : "é") "
                        + values.joined(separator: ", ")
                    chip(text, remove: { setup.filter.wrappedValue.clear(clause.field) }) {
                        KPanel(title: text, tall: true) { close in
                            FilterMenu(setup: setup, start: clause.field, close: close)
                        } label: {
                            Text(text).lineLimit(1).frame(maxWidth: 260, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let hideAgents = setup.hideAgents, hideAgents.wrappedValue {
                    chip("Sem tarefas de agentes", remove: { hideAgents.wrappedValue = false }) {
                        Text("Sem tarefas de agentes")
                    }
                }
                KPanel(title: "Adicionar filtro", tall: true) { close in
                    FilterMenu(setup: setup, close: close)
                } label: {
                    Text("+ Filtro").font(.footnote.weight(.semibold)).foregroundStyle(TLColor.accentText)
                        .frame(minHeight: KMetrics.control)
                }
                Button("Limpar") { setup.clear() }
                    .buttonStyle(.plain)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(TLColor.muted)
                    .frame(minHeight: KMetrics.control)
            }
        }
    }

    private func chip<Content: View>(_ text: String, remove: @escaping () -> Void,
                                     @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 4) {
            content()
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    .frame(width: 24, height: KMetrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remover filtro " + text)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(TLColor.text)
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .background(TLColor.accentSoft, in: Capsule())
        .overlay(Capsule().strokeBorder(TLColor.edge))
    }
}

/// Lista esvaziada pelo filtro.
struct FilterEmpty: View {
    var themed = Themed()
    var text = "Nenhuma tarefa com esses filtros."
    let clear: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            KuroeMark(size: 44).foregroundStyle(TLColor.faint)
            Text(text).font(.callout).foregroundStyle(TLColor.muted)
            Button("Limpar filtros", action: clear).buttonStyle(AeliraButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}
#endif
