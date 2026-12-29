#if canImport(SwiftUI)
import SwiftUI

/// Pastas do Estúdio em árvore recolhível.
public struct FolderTree: View {
    @ObservedObject private var studio: StudioModel
    private let folders: [StudioFolder]

    public init(studio: StudioModel, folders: [StudioFolder] = StudioFolder.allCases) {
        self.studio = studio
        self.folders = folders
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(folders) { folder in
                let docs = studio.docs.filter { $0.folder == folder }
                header(folder, count: docs.count)
                if studio.expanded.contains(folder.rawValue) {
                    ForEach(docs.filter { $0.group == nil }) { row($0, indent: 1) }
                    ForEach(Array(Set(docs.compactMap(\.group))).sorted(), id: \.self) { group in
                        Text(group).font(.caption.weight(.semibold)).foregroundStyle(TLColor.muted)
                            .padding(.leading, 24).padding(.top, 4)
                        ForEach(docs.filter { $0.group == group }) { row($0, indent: 2) }
                    }
                }
            }
        }
    }

    private func header(_ folder: StudioFolder, count: Int) -> some View {
        Button {
            if studio.expanded.contains(folder.rawValue) { studio.expanded.remove(folder.rawValue) }
            else { studio.expanded.insert(folder.rawValue) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: studio.expanded.contains(folder.rawValue) ? "chevron.down" : "chevron.right")
                    .font(.caption2).frame(width: 10)
                Image(systemName: folder.symbol).foregroundStyle(TLColor.accentText).frame(width: 18)
                Text(folder.title).font(.callout.weight(.semibold))
                Spacer(minLength: 4)
                Text(folder.permission).font(.caption2).foregroundStyle(TLColor.faint)
            }
            .padding(.vertical, rowPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue("\(count) arquivos")
    }

    private func row(_ doc: StudioDoc, indent: CGFloat) -> some View {
        Button { studio.open(doc.id) } label: {
            HStack(spacing: 8) {
                Image(systemName: doc.kind.symbol).frame(width: 16).foregroundStyle(TLColor.muted)
                Text(doc.title).font(.callout).lineLimit(1)
                Spacer(minLength: 0)
                if studio.proposals.contains(where: { $0.target == doc.id }) {
                    Circle().fill(TLColor.ai).frame(width: 7, height: 7).accessibilityLabel("Mudança para revisar")
                }
            }
            .padding(.leading, 18 * indent)
            .padding(.vertical, rowPadding)
            .padding(.trailing, 6)
            .background(studio.openDoc == doc.id && studio.section == .studio ? TLColor.accentSoft : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var rowPadding: CGFloat {
        #if os(iOS)
        return 10
        #else
        return 4
        #endif
    }
}

/// Botão "+" do Estúdio: nota em branco, modelos e diário.
public struct NewDocMenu<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host

    public init(studio: StudioModel, host: Host) {
        self.studio = studio
        self.host = host
    }

    public var body: some View {
        Menu {
            Button("Nota em branco") { studio.newNote(today: host.today) }
            Button("Diário de hoje") { studio.daily(host: host) }
            ForEach(studio.docs.filter { $0.folder == .templates }) { template in
                Button("Modelo: \(template.title)") {
                    studio.newNote(title: template.title + " " + host.today.value, template: template, today: host.today)
                }
            }
        } label: {
            Label("Novo", systemImage: "plus")
        }
        .fixedSize()
    }
}

/// ⌘K: uma coluna limpa. Cartões só enquanto não se digita.
public struct PaletteView<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    @State private var query = ""
    @State private var selected = 0
    @State private var peek: String?
    @State private var tag: String?
    @State private var tagLabel = ""
    @FocusState private var focused: Bool

    public init(studio: StudioModel, host: Host) {
        self.studio = studio
        self.host = host
    }

    private var items: [PaletteItem] {
        if let tag { return Palette.tagged(tag, docs: studio.docs, tasks: host.snapshot.tasks, matching: query) }
        return Palette.results(query, docs: studio.docs, tasks: host.snapshot.tasks, projects: host.snapshot.projects)
    }

    public var body: some View {
        let items = items
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(TLColor.muted)
                TextField("Buscar ou agir…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .onSubmit { run(items) }
                    .onChange(of: query) { _, text in
                        selected = 0
                        peek = nil
                        // um novo prefixo troca o filtro
                        if let first = text.first, Palette.prefixes.contains(where: { $0.0 == first }) { tag = nil }
                    }
                    .onKeyPress(.downArrow) { move(1, items) }
                    .onKeyPress(.upArrow) { move(-1, items) }
                    .onKeyPress(.tab) { togglePeek(items) }
                    .onKeyPress(.rightArrow) { cursorAtEnd ? togglePeek(items) : .ignored }
                    .onKeyPress(.escape) { close(); return .handled }
                Button { close() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(TLColor.faint)
                    .accessibilityLabel("Fechar busca")
            }
            .padding(14)
            Divider()
            if query.isEmpty, tag == nil { quickCards }
            if tag != nil {
                HStack {
                    Button { tag = nil; selected = 0; focused = true } label: {
                        Label("Filtro: \(tagLabel)", systemImage: "xmark")
                    }
                    .buttonStyle(AeliraButtonStyle(filled: true))
                    .accessibilityLabel("Remover filtro \(tagLabel)")
                    Spacer(minLength: 0)
                }
                .padding([.horizontal, .top], 12)
            }
            HStack(spacing: 6) {
                ForEach(Palette.prefixes, id: \.0) { prefix in
                    Button("\(String(prefix.0)) \(prefix.1)") { query = String(prefix.0); focused = true }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(TLColor.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        if items.isEmpty { Text("Nada encontrado.").foregroundStyle(TLColor.muted).padding() }
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            row(item, index: index).id(index)
                            if peek == item.id, case .open(let id) = item.action, let doc = studio.doc(id) { preview(doc) }
                        }
                    }
                    .padding(8)
                }
                .onChange(of: selected) { _, index in proxy.scrollTo(index) }
            }
        }
        .foregroundStyle(TLColor.text)
        #if os(macOS)
        .frame(width: 600, height: 480)
        .glass(18)
        .shadow(radius: 30, y: 12)
        #else
        .background(TLColor.bg)
        #endif
        .onAppear { focused = true }
    }

    private var quickCards: some View {
        HStack(spacing: 8) {
            quick("Nova nota", "doc.badge.plus", "newNote")
            quick("Nova tarefa", "plus.circle", "newTask")
            quick("Diário", "calendar.badge.clock", "daily")
            quick("Mapa", "point.3.connected.trianglepath.dotted", "map")
        }
        .padding([.horizontal, .top], 12)
    }

    private func quick(_ title: String, _ symbol: String, _ command: String) -> some View {
        Button { studio.run(.command(command), host: host) } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3).foregroundStyle(TLColor.accentText)
                Text(title).font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func row(_ item: PaletteItem, index: Int) -> some View {
        HStack(spacing: 10) {
            Button { selected = index; run(items) } label: {
                HStack(spacing: 10) {
                    Image(systemName: item.symbol).frame(width: 22).foregroundStyle(TLColor.accentText)
                    Text(item.title).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(item.detail).font(.caption).foregroundStyle(TLColor.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            #if os(iOS)
            if item.canPeek {
                Button { peek = peek == item.id ? nil : item.id } label: { Image(systemName: "eye") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Espiar")
            }
            #endif
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(index == selected ? TLColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 9))
    }

    private func preview(_ doc: StudioDoc) -> some View {
        Text(doc.body.split(separator: "\n").prefix(8).joined(separator: "\n"))
            .font(.caption)
            .foregroundStyle(TLColor.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 9))
    }

    private func move(_ step: Int, _ items: [PaletteItem]) -> KeyPress.Result {
        guard !items.isEmpty else { return .handled }
        selected = (selected + step + items.count) % items.count
        peek = nil
        return .handled
    }

    /// A seta só espia quando não há texto à frente para percorrer.
    private var cursorAtEnd: Bool {
        #if os(macOS)
        if let field = NSApp.keyWindow?.firstResponder as? NSTextView {
            let range = field.selectedRange()
            return range.length == 0 && range.location == (field.string as NSString).length
        }
        #endif
        return query.isEmpty
    }

    private func togglePeek(_ items: [PaletteItem]) -> KeyPress.Result {
        guard items.indices.contains(selected), items[selected].canPeek else { return .ignored }
        peek = peek == items[selected].id ? nil : items[selected].id
        return .handled
    }

    private func run(_ items: [PaletteItem]) {
        guard items.indices.contains(selected) else { return }
        if case .tag(let value) = items[selected].action {
            tag = value
            tagLabel = items[selected].id.hasPrefix("agent:") ? "@" + value : items[selected].title
            query = ""
            selected = 0
            return
        }
        studio.run(items[selected].action, host: host)
    }

    private func close() { studio.paletteOpen = false }
}
#endif
