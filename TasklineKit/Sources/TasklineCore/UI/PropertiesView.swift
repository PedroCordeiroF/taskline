#if canImport(SwiftUI)
import SwiftUI

/// Uma propriedade em linha: alça, nome e valor. A alça e o × só aparecem com o ponteiro ou o foco.
private struct PropertyRow<Content: View>: View {
    let label: String
    let symbol: String
    let draggable: String
    let move: (Int) -> Void
    let drop: (String) -> Void
    @ViewBuilder let content: (Bool) -> Content
    @State private var hovering = false
    @State private var targeted = false
    @FocusState private var handle: Bool

    #if os(iOS)
    private let height: CGFloat = 44
    private let labelWidth: CGFloat = 120
    private static var gap: CGFloat { 8 }
    #else
    private let height: CGFloat = 32
    private let labelWidth: CGFloat = 144
    private static var gap: CGFloat { 0 }
    #endif

    var body: some View {
        HStack(spacing: 0) {
            #if os(macOS)
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(TLColor.faint)
                .frame(width: 20, height: height)
                .contentShape(Rectangle())
                .opacity(hovering || handle ? 1 : 0)
                .focusable()
                .focused($handle)
                .draggable(draggable)
                .help("Arrastar ou ⌥↑↓ para reordenar")
                .accessibilityLabel("Reordenar \(label)")
                .accessibilityAction(named: "Mover para cima") { move(-1) }
                .accessibilityAction(named: "Mover para baixo") { move(1) }
            #endif
            Label(label, systemImage: symbol)
                .font(.callout)
                .foregroundStyle(TLColor.muted)
                .lineLimit(1)
                .frame(width: labelWidth, height: height, alignment: .leading)
                .contentShape(Rectangle())
                .padding(.trailing, Self.gap)
                #if os(iOS)
                .draggable(draggable)
                .contextMenu {
                    Button("Mover para cima", systemImage: "arrow.up") { move(-1) }
                    Button("Mover para baixo", systemImage: "arrow.down") { move(1) }
                }
                #endif
            content(hovering)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        }
        .background(hovering ? TLColor.card2.opacity(0.6) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .top) {
            if targeted { Capsule().fill(TLColor.accent).frame(height: 2) }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .dropDestination(for: String.self) { items, _ in
            guard let key = items.first else { return false }
            drop(key)
            return true
        } isTargeted: { targeted = $0 }
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            guard press.modifiers.contains(.option) else { return .ignored }
            move(press.key == .upArrow ? -1 : 1)
            return .handled
        }
    }
}

/// Propriedades da nota em coluna única, na ordem do arquivo. Tudo salva sozinho no cabeçalho do `.md`.
struct PropertiesEditor: View {
    @ObservedObject var studio: StudioModel
    let doc: StudioDoc
    /// Grava o texto pendente antes de mexer no cabeçalho.
    let flush: () -> Void
    @State private var meta = Frontmatter()
    @State private var loaded = Frontmatter()
    @State private var newType: PropertyType?
    @State private var newName = ""
    @State private var adding: [String: String] = [:]
    @FocusState private var focus: String?
    /// Campo para um responsável que ainda não está na lista.
    @State private var naming = false
    /// Propriedades vazias que a pessoa pediu para preencher.
    @State private var revealed: Set<String> = []

    private static let standard = ["type", "project", "status", "tags", "scope"]
    private var schema: [String] { PropertyNames.schema(meta.text("type") ?? doc.kind.rawValue) }

    private var keys: [String] {
        PropertyNames.visible(type: meta.text("type") ?? doc.kind.rawValue, keys: meta.keys,
                              hidden: meta.list(PropertyNames.hiddenKey))
    }

    private func isEmpty(_ key: String) -> Bool { key != "type" && meta.list(key).isEmpty }

    private var filled: [String] { keys.filter { schema.contains($0) || !isEmpty($0) || revealed.contains($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(filled, id: \.self) { key in row(key) }
            }
            Hairline()
            footer
        }
        .padding(.horizontal, 4)
        .onAppear { load(studio.doc(doc.id)?.meta ?? doc.meta) }
        .onChange(of: doc.meta) { _, value in
            if value["updated"] != meta["updated"] || value.keys != meta.keys { merge(value) }
        }
        .task(id: meta) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled { save() }
        }
        .onDisappear { save() }
    }

    private func load(_ value: Frontmatter) {
        meta = value
        loaded = value
    }

    /// Mudança vinda de fora: mantém o que ainda está sendo digitado aqui.
    private func merge(_ value: Frontmatter) {
        var out = value
        for key in Set(meta.keys + loaded.keys) where meta[key] != loaded[key] { out[key] = meta[key] }
        if meta.keys != loaded.keys { out.reorder(meta.keys) }
        meta = out
        loaded = value
    }

    private func save() {
        guard meta != loaded else { return }
        flush()
        guard var changed = studio.doc(doc.id) else { return }
        for key in Set(meta.keys + loaded.keys) where meta[key] != loaded[key] { changed.meta[key] = meta[key] }
        if meta.keys != loaded.keys { changed.meta.reorder(meta.keys) }
        loaded = meta
        studio.save(changed)
    }

    private func type(_ key: String) -> PropertyType {
        if key == "tags" || key == "scope" || key == "uses" { return .list }
        if key == "review" { return .date }
        return meta[key].map { PropertyType.infer(key: key, value: $0) } ?? .text
    }

    private func row(_ key: String) -> some View {
        PropertyRow(label: PropertyNames.label(key), symbol: symbol(key), draggable: key,
                    move: { step in
                        let shown = filled
                        guard let at = shown.firstIndex(of: key), shown.indices.contains(at + step) else { return }
                        reorder(key, to: shown[at + step])
                    },
                    drop: { reorder($0, to: key) }) { hovering in
            HStack(spacing: 4) {
                value(key, hovering: hovering).frame(maxWidth: .infinity, alignment: .leading)
                // no toque o × ficava colado no das etiquetas: lá, só pelo toque longo
                if key != "type", !Self.touch {
                    Button { drop(key) } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(TLColor.faint)
                            .frame(width: 22, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(hovering ? 1 : 0)
                    .help("Remover propriedade")
                    .accessibilityLabel("Remover propriedade \(PropertyNames.label(key))")
                }
            }
        }
        .contextMenu {
            if key != "type" {
                Button("Limpar propriedade") { meta[key] = nil }
                Button("Remover propriedade", role: .destructive) { drop(key) }
            }
        }
    }

    private func symbol(_ key: String) -> String {
        switch key {
        case "type": return "square.grid.2x2"
        case "project": return "folder"
        case "status": return "circle.dashed"
        case "assignee": return "person"
        default: return type(key).symbol
        }
    }

    /// A ordem vai para o arquivo; o que ainda estava vazio entra vazio para guardar o lugar.
    private func reorder(_ key: String, to target: String) {
        let next = PropertyNames.moved(filled, key, to: target)
        guard next != filled else { return }
        for name in next where meta[name] == nil {
            meta[name] = name == "type" ? .text(doc.kind.rawValue)
                : type(name) == .list ? .list([]) : .text("")
        }
        meta.reorder(next)
    }

    private func drop(_ key: String) {
        let kind = meta.text("type") ?? doc.kind.rawValue
        meta[key] = nil
        adding[key] = nil
        revealed.remove(key)
        // o que o tipo da nota mostra sozinho precisa ficar anotado como removido
        if PropertyNames.schema(kind).contains(key) || Self.standard.contains(key) {
            meta[PropertyNames.hiddenKey] = .list(meta.list(PropertyNames.hiddenKey).filter { $0 != key } + [key])
        }
    }

    @ViewBuilder private func value(_ key: String, hovering: Bool) -> some View {
        switch key {
        case "type":
            let type = meta.text("type") ?? doc.kind.rawValue
            choice(hovering: hovering, current: PropertyNames.types.first { $0.0 == type }?.1 ?? "Nota",
                   title: "Tipo", items: PropertyNames.types.map { id, label in
                       KItem(label, id: id, checked: id == type) { meta["type"] = .text(id) }
                   })
        case "status":
            let status = meta.text("status")
            HStack(spacing: 6) {
                if let status { ColorablePill(studio: studio, property: "status", value: status) }
                KMenu("Status") {
                    PropertyNames.statuses.map { s in KItem(s, checked: s == status) { meta["status"] = .text(s) } }
                        + [KItem("Sem status", id: "__none", checked: status == nil) { meta["status"] = nil }]
                } label: {
                    HStack(spacing: 4) {
                        if status == nil { Text("Vazio").font(.callout).foregroundStyle(TLColor.faint) }
                        Image(systemName: "chevron.down").font(.caption2).foregroundStyle(TLColor.faint)
                            .frame(minWidth: 20, minHeight: 24)
                    }
                }
                .fixedSize()
            }
        case "assignee":
            assignee
        case "project":
            let current = meta.text("project") ?? doc.project
            KMenu("Projeto") {
                projects.map { p in KItem(p, checked: current == p) { meta["project"] = .text(p) } }
                    + [KItem("Sem projeto", id: "__none", checked: current == nil) { meta["project"] = nil }]
            } label: {
                HStack(spacing: 4) {
                    if let current {
                        TagPill(current, color: studio.projects.first { $0.name == current }?.color ?? "slate")
                    } else {
                        Text("Vazio").font(.callout).foregroundStyle(TLColor.faint)
                    }
                    Image(systemName: "chevron.down").font(.caption2).foregroundStyle(TLColor.faint)
                        .opacity(hovering || Self.touch ? 1 : 0)
                }
            }
            .fixedSize()
        default:
            switch type(key) {
            case .list:
                chips(key)
            case .checkbox:
                Toggle(PropertyNames.label(key), isOn: Binding(get: { meta.text(key) == "true" },
                                                              set: { meta[key] = .text($0 ? "true" : "false") }))
                    .toggleStyle(.kuroeHidden)
            case .date:
                dateField(key)
            case .link:
                HStack(spacing: 6) {
                    field(key, placeholder: "[[Nota]]")
                    Button {
                        let name = (meta.text(key) ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                        if let target = studio.doc(titled: name) { studio.open(target.id) }
                    } label: { Image(systemName: "arrow.up.right") }
                        .buttonStyle(.plain)
                        .foregroundStyle(TLColor.accentText)
                        .accessibilityLabel("Abrir nota ligada")
                }
            case .number, .text:
                field(key, placeholder: "Vazio")
            }
        }
    }

    private var assignee: some View {
        let current = meta.text("assignee").map(Assignee.title)
        let known = Array(Set(studio.docs.compactMap { $0.meta.text("assignee") }.map(Assignee.title)
                                + ["Eu"])).sorted()
        return HStack(spacing: 8) {
            KMenu("Responsável") {
                known.map { name in
                    KItem(name, checked: current == name) { meta["assignee"] = Assignee.stored(name).map { .text($0) } }
                } + [KItem(Assignee.none, id: "__none", checked: current == nil) { meta["assignee"] = nil },
                     KItem("Outro nome…", id: "__other", symbol: "plus") {
                         // espera a lista fechar antes de abrir o campo
                         DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { naming = true }
                     }]
            } label: {
                HStack(spacing: 6) {
                    Text(current ?? Assignee.none).font(.callout)
                        .foregroundStyle(current == nil ? TLColor.faint : TLColor.text)
                    Image(systemName: "chevron.down").font(.caption2).foregroundStyle(TLColor.faint)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 24)
                .overlay(Capsule().strokeBorder(TLColor.edge))
            }
            .fixedSize()
        }
        .alert("Outro responsável", isPresented: $naming) {
            TextField("Nome", text: Binding(get: { adding["assignee"] ?? "" }, set: { adding["assignee"] = $0 }))
                .autocorrectionDisabled()
            Button("Usar") {
                if let name = Assignee.stored(adding["assignee"] ?? "") { meta["assignee"] = .text(name) }
                adding["assignee"] = ""
            }
            Button("Cancelar", role: .cancel) { adding["assignee"] = "" }
        }
    }

    #if os(iOS)
    private static let touch = true
    #else
    private static let touch = false
    #endif

    private func choice(hovering: Bool, current: String, title: String, items: [KItem]) -> some View {
        KMenu(title) { items } label: {
            HStack(spacing: 4) {
                Text(current).font(.callout).foregroundStyle(current == "Vazio" ? TLColor.faint : TLColor.text)
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(TLColor.faint)
                    .opacity(hovering || Self.touch ? 1 : 0)
            }
        }
        .fixedSize()
    }

    private func field(_ key: String, placeholder: String) -> some View {
        TextField(placeholder, text: Binding(get: { meta.text(key) ?? "" }, set: { text in
            meta[key] = text.isEmpty && Self.standard.contains(key) ? nil : .text(text)
        }))
        .textFieldStyle(.plain)
        .font(.callout)
        .autocorrectionDisabled()
        .focused($focus, equals: key)
        .accessibilityLabel(PropertyNames.label(key))
    }

    /// Data por extenso fora da edição; ao tocar, volta o AAAA-MM-DD que vai para o arquivo.
    private func dateField(_ key: String) -> some View {
        let shown = focus == key ? nil : Day(meta.text(key) ?? "").readable
        return field(key, placeholder: "AAAA-MM-DD")
            .foregroundStyle(shown == nil ? TLColor.text : Color.clear)
            .overlay(alignment: .leading) {
                if let shown { Text(shown).font(.callout).foregroundStyle(TLColor.text).allowsHitTesting(false) }
            }
    }

    private var projects: [String] {
        Array(Set(studio.docs.compactMap(\.project) + studio.projects.map(\.name))).sorted()
    }

    private func suggestions(_ key: String) -> [String] {
        let known: [String]
        switch key {
        case "tags": known = studio.docs.flatMap(\.tags)
        case "scope": known = ["global"] + projects
        default: known = studio.docs.flatMap { $0.meta.list(key) }
        }
        let typed = (adding[key] ?? "").lowercased()
        let have = Set(meta.list(key))
        return Array(Set(known)).filter { !have.contains($0) && (typed.isEmpty || $0.lowercased().contains(typed)) }
            .sorted().prefix(6).map { $0 }
    }

    private func add(_ key: String, _ item: String) {
        let clean = item.trimmingCharacters(in: .whitespaces)
        adding[key] = ""
        guard !clean.isEmpty, !meta.list(key).contains(clean) else { return }
        meta[key] = .list(meta.list(key) + [clean])
    }

    private func remove(_ key: String, _ item: String) {
        let rest = meta.list(key).filter { $0 != item }
        meta[key] = rest.isEmpty && Self.standard.contains(key) ? nil : .list(rest)
    }

    /// "Skill@2" aparece como "Skill": a versão fica só na dica do ponteiro.
    private static func label(_ item: String, _ key: String) -> String {
        key == "uses" ? item.replacingOccurrences(of: "@[0-9]+$", with: "", options: .regularExpression) : item
    }

    private func chips(_ key: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TLChipFlow {
                    ForEach(meta.list(key), id: \.self) { item in
                        ColorablePill(studio: studio, property: key, value: item, label: Self.label(item, key),
                                      remove: { remove(key, item) })
                    }
                    TextField("", text: Binding(get: { adding[key] ?? "" }, set: { adding[key] = $0 }))
                        .textFieldStyle(.plain)
                        .font(.caption)
                        .autocorrectionDisabled()
                        .focused($focus, equals: key)
                        // o macOS ignora a cor do prompt e desenha quase invisível
                        .overlay(alignment: .leading) {
                            if (adding[key] ?? "").isEmpty {
                                Text("+ adicionar").font(.caption).foregroundStyle(TLColor.muted)
                                    .allowsHitTesting(false).accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(width: 110)
                        .frame(minHeight: 26)
                        .overlay(Capsule().strokeBorder(TLColor.edge).allowsHitTesting(false))
                        .frame(minHeight: Self.touch ? 44 : 26)
                        .contentShape(Rectangle())
                        .onTapGesture { focus = key }
                        .onSubmit { add(key, adding[key] ?? "") }
                        .accessibilityLabel("Adicionar em \(PropertyNames.label(key))")
            }
            if focus == key, !suggestions(key).isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(suggestions(key), id: \.self) { item in
                            Button { add(key, item) } label: { Chip(Self.label(item, key), symbol: "plus") }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let kind = newType {
                Image(systemName: kind.symbol).font(.caption).foregroundStyle(TLColor.faint)
                TextField("Nome da propriedade", text: $newName)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .focused($focus, equals: "__new")
                    .onSubmit { create(kind) }
                Button("Adicionar") { create(kind) }.buttonStyle(AeliraButtonStyle(filled: true))
                Button("Cancelar") { newType = nil; newName = "" }.buttonStyle(.plain).font(.caption)
            } else {
                KMenu("Adicionar propriedade") {
                    Array(Set(meta.list(PropertyNames.hiddenKey) + keys.filter { !schema.contains($0) && isEmpty($0) && !revealed.contains($0) }
                              + (keys.contains("assignee") ? [] : ["assignee"]))).sorted().map { key in
                        KItem(PropertyNames.label(key), id: key) { restore(key) }
                    } + PropertyType.allCases.map { kind in
                        KItem("Nova: " + kind.rawValue, id: "__" + kind.rawValue, symbol: kind.symbol) { newType = kind; focus = "__new" }
                    }
                } label: {
                    Label("Adicionar propriedade", systemImage: "plus").font(.callout.weight(.semibold))
                }
                .fixedSize()
                Spacer(minLength: 8)
                Text(doc.id).font(.caption2).foregroundStyle(TLColor.faint).lineLimit(1).textSelection(.enabled)
            }
        }
        .padding(.vertical, 8)
    }

    private func restore(_ key: String) {
        let hidden = meta.list(PropertyNames.hiddenKey).filter { $0 != key }
        meta[PropertyNames.hiddenKey] = hidden.isEmpty ? nil : .list(hidden)
        revealed.insert(key)
    }

    private func create(_ kind: PropertyType) {
        guard let key = PropertyNames.key(newName), meta[key] == nil,
              key != "title", key != PropertyNames.hiddenKey else { return }
        restore(key)
        meta[key] = kind.emptyValue
        newType = nil
        newName = ""
    }
}
#endif
