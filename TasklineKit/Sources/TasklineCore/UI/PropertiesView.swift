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

    private var keys: [String] {
        Self.standard + meta.keys.filter { !Self.standard.contains($0) && $0 != "title" }
    }

    private func isEmpty(_ key: String) -> Bool { key != "type" && meta.list(key).isEmpty }

    private var filled: [String] { keys.filter { !isEmpty($0) || revealed.contains($0) } }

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
        if key == "tags" || key == "scope" { return .list }
        return meta[key].map { PropertyType.infer(key: key, value: $0) } ?? .text
    }

    private func row(_ key: String) -> some View {
        PropertyCell(label: PropertyNames.label(key),
                     symbol: key == "type" ? "square.grid.2x2" : key == "project" ? "folder" : key == "status" ? "circle.dashed" : type(key).symbol) { hovering in
            value(key, hovering: hovering)
        }
        .contextMenu {
            if key != "type" {
                Button("Limpar propriedade", role: .destructive) { meta[key] = nil; revealed.remove(key) }
            }
        }
    }

    @ViewBuilder private func value(_ key: String, hovering: Bool) -> some View {
        switch key {
        case "type":
            choice(hovering: hovering, current: PropertyNames.types.first { $0.0 == (meta.text("type") ?? doc.kind.rawValue) }?.1 ?? "Nota") {
                ForEach(PropertyNames.types, id: \.0) { id, label in
                    Button(label) { meta["type"] = .text(id) }
                }
            }
        case "status":
            choice(hovering: hovering, current: meta.text("status") ?? "Vazio") {
                ForEach(PropertyNames.statuses, id: \.self) { s in Button(s) { meta["status"] = .text(s) } }
                Button("Sem status") { meta["status"] = nil }
            }
        case "project":
            HStack(spacing: 6) {
                field(key, placeholder: "Vazio")
                Menu {
                    ForEach(projects, id: \.self) { p in Button(p) { meta["project"] = .text(p) } }
                    Button("Sem projeto") { meta["project"] = nil }
                } label: {
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .opacity(hovering || Self.touch ? 1 : 0)
                .accessibilityLabel("Escolher projeto")
            }
        default:
            switch type(key) {
            case .list:
                chips(key)
            case .checkbox:
                Toggle(PropertyNames.label(key), isOn: Binding(get: { meta.text(key) == "true" },
                                                              set: { meta[key] = .text($0 ? "true" : "false") }))
                    .labelsHidden()
            case .date:
                field(key, placeholder: "AAAA-MM-DD")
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

    private func choice<Items: View>(hovering: Bool, current: String, @ViewBuilder items: () -> Items) -> some View {
        Menu { items() } label: {
            HStack(spacing: 4) {
                Text(current).font(.callout).foregroundStyle(current == "Vazio" ? TLColor.faint : TLColor.text)
                Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(TLColor.faint)
                    .opacity(hovering || Self.touch ? 1 : 0)
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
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

    private var projects: [String] {
        Array(Set(studio.docs.compactMap(\.project))).sorted()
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
                Menu {
                    let hidden = keys.filter { isEmpty($0) && !revealed.contains($0) }
                    ForEach(hidden, id: \.self) { key in
                        Button(PropertyNames.label(key)) { revealed.insert(key) }
                    }
                    if !hidden.isEmpty { Divider() }
                    ForEach(PropertyType.allCases) { kind in
                        Button { newType = kind; focus = "__new" } label: { Label(kind.rawValue, systemImage: kind.symbol) }
                    }
                } label: {
                    Label("Adicionar propriedade", systemImage: "plus").font(.callout.weight(.semibold))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                Spacer(minLength: 8)
                Text(doc.id).font(.caption2).foregroundStyle(TLColor.faint).lineLimit(1).textSelection(.enabled)
            }
        }
        .padding(.vertical, 8)
    }

    private func create(_ kind: PropertyType) {
        guard let key = PropertyNames.key(newName), meta[key] == nil, key != "title" else { return }
        meta[key] = kind.emptyValue
        revealed.insert(key)
        newType = nil
        newName = ""
    }
}
#endif
