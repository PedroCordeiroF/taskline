#if canImport(SwiftUI)
import SwiftUI

/// Uma propriedade na grade: nome em cima, valor embaixo; controles só com o ponteiro em cima.
private struct PropertyCell<Content: View>: View {
    let label: String
    let symbol: String
    @ViewBuilder let content: (Bool) -> Content
    @State var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(TLColor.muted)
                .lineLimit(1)
            content(hovering)
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

/// Propriedades da nota em grade, como no Obsidian. Tudo salva sozinho no cabeçalho do `.md`.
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
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .topLeading),
                                GridItem(.flexible(), spacing: 16, alignment: .topLeading)],
                      alignment: .leading, spacing: 4) {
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
        meta = out
        loaded = value
    }

    private func save() {
        guard meta != loaded else { return }
        flush()
        guard var changed = studio.doc(doc.id) else { return }
        for key in Set(meta.keys + loaded.keys) where meta[key] != loaded[key] { changed.meta[key] = meta[key] }
        loaded = meta
        studio.save(changed)
    }

    private func type(_ key: String) -> PropertyType {
        if key == "tags" || key == "scope" || key == "uses" { return .list }
        if key == "review" { return .date }
        return meta[key].map { PropertyType.infer(key: key, value: $0) } ?? .text
    }

    private func row(_ key: String) -> some View {
        PropertyCell(label: PropertyNames.label(key),
                     symbol: key == "type" ? "square.grid.2x2" : key == "project" ? "folder" : key == "status" ? "circle.dashed" : type(key).symbol) { hovering in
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
            choice(hovering: hovering, current: status ?? "Vazio", title: "Status",
                   items: PropertyNames.statuses.map { s in KItem(s, checked: s == status) { meta["status"] = .text(s) } }
                    + [KItem("Sem status", id: "__none", checked: status == nil) { meta["status"] = nil }])
        case "project":
            let current = meta.text("project") ?? doc.project
            choice(hovering: hovering, current: current ?? "Vazio", title: "Projeto",
                   items: projects.map { p in KItem(p, checked: current == p) { meta["project"] = .text(p) } }
                    + [KItem("Sem projeto", id: "__none", checked: current == nil) { meta["project"] = nil }])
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
                        HStack(spacing: 4) {
                            Text(Self.label(item, key)).lineLimit(1).help(item)
                            Button { remove(key, item) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remover \(Self.label(item, key))")
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(TLColor.accentSoft, in: Capsule())
                    }
                    TextField("+ adicionar", text: Binding(get: { adding[key] ?? "" }, set: { adding[key] = $0 }))
                        .textFieldStyle(.plain)
                        .font(.caption)
                        .autocorrectionDisabled()
                        .focused($focus, equals: key)
                        .frame(width: 110)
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
                    (meta.list(PropertyNames.hiddenKey) + keys.filter { !schema.contains($0) && isEmpty($0) && !revealed.contains($0) }).map { key in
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
