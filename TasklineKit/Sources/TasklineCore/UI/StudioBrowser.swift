#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Pedido de nome ou de confirmação feito por um menu da árvore.
private enum FolderAsk: Identifiable {
    case newFolder(String), renameFolder(String), renameNote(StudioDoc), deleteFolder(String), deleteNote(StudioDoc)
    var id: String {
        switch self {
        case .newFolder(let p): return "new" + p
        case .renameFolder(let p): return "rf" + p
        case .renameNote(let d): return "rn" + d.id
        case .deleteFolder(let p): return "df" + p
        case .deleteNote(let d): return "dn" + d.id
        }
    }
}

/// Pastas do Estúdio em árvore recolhível. Botão direito (ou toque longo) abre as ações.
public struct FolderTree<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let folders: [StudioFolder]
    @State private var name = ""
    @State private var naming: FolderAsk?
    @State private var deleting: FolderAsk?
    @State private var sending: StudioDoc?
    @State private var history: StudioDoc?
    @State private var dropTarget: String?
    @State private var exposing: (doc: StudioDoc, path: String, images: [PrivateImage])?

    public init(studio: StudioModel, host: Host, folders: [StudioFolder] = StudioFolder.allCases) {
        self.studio = studio
        self.host = host
        self.folders = folders
    }

    private struct Line: Identifiable {
        var id: String
        var depth: Int
        var folder: String?
        var doc: StudioDoc?
    }

    /// A árvore aberta, já achatada: cada pasta seguida das notas e subpastas dela.
    private func lines(_ path: String, depth: Int) -> [Line] {
        guard studio.expanded.contains(path) else { return [] }
        var out = studio.docs.filter { $0.directory == path }.map { Line(id: $0.id, depth: depth, doc: $0) }
        let inside = Set(studio.folders + studio.docs.map(\.directory))
            .filter { $0.hasPrefix(path + "/") && !$0.dropFirst(path.count + 1).contains("/") }
        let visible = inside.filter { studio.project(folder: $0)?.project.archivedAt == nil }
        for child in visible.sorted(by: { StudioDoc.slug(studio.folderTitle($0)) < StudioDoc.slug(studio.folderTitle($1)) }) {
            out.append(Line(id: child + "/", depth: depth, folder: child))
            out += lines(child, depth: depth + 1)
        }
        return out
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(folders) { folder in
                header(folder)
                ForEach(lines(folder.rawValue, depth: 1)) { line in
                    if let doc = line.doc {
                        row(doc, indent: CGFloat(line.depth))
                    } else if let path = line.folder {
                        subfolder(path, indent: CGFloat(line.depth))
                    }
                }
            }
        }
        .alert(namingTitle, isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Nome", text: $name)
            Button("Cancelar", role: .cancel) {}
            Button("OK") { confirmName() }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { confirmDelete() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("A última versão de cada nota fica guardada no histórico do app.")
        }
        .confirmationDialog("Tirar esta nota da Minha área?",
                            isPresented: Binding(get: { exposing?.images.isEmpty == true }, set: { if !$0 { exposing = nil } }),
                            titleVisibility: .visible) {
            Button("Mover") { expose(images: false) }
            Button("Cancelar", role: .cancel) { exposing = nil }
        } message: {
            Text("Fora da Minha área, a nota deixa de ser privada e os agentes podem recebê-la.")
        }
        .sheet(isPresented: Binding(get: { exposing?.images.isEmpty == false }, set: { if !$0 { exposing = nil } })) {
            if let exposing {
                ExposeImagesSheet(studio: studio, note: exposing.doc, images: exposing.images,
                                  confirm: { expose(images: true) }, skip: { expose(images: false) },
                                  cancel: { self.exposing = nil })
            }
        }
        .sheet(item: $sending) { doc in
            SendSheet(studio: studio, subject: doc.id, title: doc.title, project: doc.project, linked: Markdown.links(doc.body))
        }
        .sheet(item: $history) { HistorySheet(studio: studio, path: $0.id) }
    }

    private var namingTitle: String {
        switch naming {
        case .newFolder(let parent): return parent == "projects" ? "Novo projeto" : "Nova subpasta"
        case .renameFolder: return "Renomear pasta"
        default: return "Renomear nota"
        }
    }

    private var deleteTitle: String {
        switch deleting {
        case .deleteFolder(let path):
            let count = studio.docs.filter { $0.id.hasPrefix(path + "/") }.count
            return "Excluir a pasta \"\(studio.folderTitle(path))\" e \(count) nota(s)?"
        case .deleteNote(let doc): return "Excluir a nota \"\(doc.title)\"?"
        default: return "Excluir?"
        }
    }

    private func ask(_ value: FolderAsk, _ initial: String) {
        name = initial
        naming = value
    }

    private func confirmName() {
        switch naming {
        case .newFolder(let parent): studio.newFolder(in: parent, name: name)
        case .renameFolder(let path):
            let before = studio.project(folder: path)
            studio.renameFolder(path, to: name)
            // o banco continua valendo para as tarefas: leva o nome novo também para lá
            if let before, let after = studio.project(folder: path)?.project.name, after != before.project.name,
               host.snapshot.project(before.id) != nil {
                host.perform([.patch(.projects, id: before.id.uuidString.lowercased(), ["name": .string(after)])])
            }
        case .renameNote(let doc): studio.rename(doc.id, to: name)
        default: break
        }
        naming = nil
    }

    private func confirmDelete() {
        switch deleting {
        case .deleteFolder(let path): studio.removeFolder(path)
        case .deleteNote(let doc): studio.delete(doc.id)
        default: break
        }
        deleting = nil
    }

    /// Sair da Minha área, ou tirar imagem de `human/`, muda quem pode ler: pede confirmação.
    private func move(_ doc: StudioDoc, to path: String) {
        guard path != doc.directory else { return }
        let images = studio.vault.privateImages(of: doc.id, movingTo: path)
        if !images.isEmpty || (doc.folder == .mine && path.split(separator: "/").first != "human") {
            exposing = (doc, path, images)
        } else {
            studio.move(doc.id, to: path)
        }
    }

    private func expose(images: Bool) {
        if let exposing { studio.move(exposing.doc.id, to: exposing.path, includingPrivateImages: images) }
        exposing = nil
    }

    private func drop(_ ids: [String], into path: String) -> Bool {
        dropTarget = nil
        guard let doc = ids.first.flatMap({ studio.doc($0) }), !doc.fileName.hasPrefix("_"), doc.fileName != "SKILL.md",
              doc.directory != path else { return false }
        move(doc, to: path)
        return true
    }

    private func targeted(_ path: String, _ over: Bool) {
        if over { dropTarget = path } else if dropTarget == path { dropTarget = nil }
    }

    private func leaf(_ path: String) -> String { String(path.split(separator: "/").last ?? "") }

    private func toggle(_ path: String) {
        if studio.expanded.contains(path) { studio.expanded.remove(path) }
        else { studio.expanded.insert(path) }
    }

    /// A seta abre e fecha; o nome mostra a pasta como coleção.
    private func header(_ folder: StudioFolder) -> some View {
        let path = folder.rawValue
        let open = studio.expanded.contains(path)
        return HStack(spacing: 2) {
            arrow(path) {
                Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(TLColor.faint)
            }
            Button { studio.show(folder: path) } label: {
                HStack(spacing: 7) {
                    Text(folder.title).font(.callout.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(folder.permission).font(.caption2).foregroundStyle(TLColor.faint).lineLimit(1)
                }
                .padding(.vertical, rowPadding)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 2)
        .background(selected(path))
        .dropDestination(for: String.self) { ids, _ in drop(ids, into: path) } isTargeted: { targeted(path, $0) }
        .contextMenu { folderMenu(path) }
        .accessibilityValue("\(studio.docs.filter { $0.folder == folder }.count) arquivos")
    }

    private func subfolder(_ path: String, indent: CGFloat) -> some View {
        HStack(spacing: 2) {
            arrow(path) {
                Image(systemName: studio.expanded.contains(path) ? "folder.fill" : "folder")
                    .font(.caption).foregroundStyle(TLColor.accentText)
            }
            Button { studio.show(folder: path) } label: {
                HStack(spacing: 6) {
                    Text(studio.folderTitle(path)).font(.callout.weight(.medium)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, rowPadding)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 2 + 14 * indent)
        .background(selected(path))
        .dropDestination(for: String.self) { ids, _ in drop(ids, into: path) } isTargeted: { targeted(path, $0) }
        .contextMenu { folderMenu(path) }
    }

    private func arrow<Icon: View>(_ path: String, @ViewBuilder icon: () -> Icon) -> some View {
        Button { toggle(path) } label: {
            icon().frame(width: 22).padding(.vertical, rowPadding).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(studio.expanded.contains(path) ? "Fechar \(studio.folderTitle(path))" : "Abrir \(studio.folderTitle(path))")
    }

    private func selected(_ path: String) -> some View {
        let on = studio.section == .studio && studio.openDoc == nil && studio.openFolder == path
        return RoundedRectangle(cornerRadius: 8).fill(on || dropTarget == path ? TLColor.accentSoft : Color.clear)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(dropTarget == path ? TLColor.accent : Color.clear, lineWidth: 2))
    }

    @ViewBuilder private func folderMenu(_ path: String) -> some View {
        let isTop = !path.contains("/")
        let project = path.hasPrefix("projects/")
            ? studio.docs.first { $0.id.hasPrefix(path + "/") }?.project ?? studio.folderTitle(path) : nil
        if studio.project(folder: path) != nil {
            Button("Abrir em nova aba") { studio.openInNewTab(TabTarget.folder(path).id) }
            Divider()
        }
        Button("Nova nota aqui") {
            studio.expanded.insert(path)
            studio.newNote(in: path, today: host.today)
        }
        Menu("Nova nota de modelo…") {
            ForEach(studio.docs.filter { $0.folder == .templates }) { template in
                Button(template.title) {
                    studio.expanded.insert(path)
                    studio.newNote(in: path, title: template.title + " " + host.today.value, template: template, today: host.today)
                }
            }
        }
        Button(path == "projects" ? "Novo projeto" : "Nova subpasta") { ask(.newFolder(path), "") }
        if !isTop { Button("Renomear") { ask(.renameFolder(path), studio.folderTitle(path)) } }
        Divider()
        if StudioModel.hasMap { Button("Ver no Mapa Geral") { studio.showOnMap(project: project) } }
        Button("Copiar caminho") { Clipboard.copy(path) }
        #if os(macOS)
        Button("Abrir no Finder") {
            if let url = studio.vault.location(path) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        #endif
        if !isTop {
            Divider()
            Button("Excluir pasta…", role: .destructive) { deleting = .deleteFolder(path) }
        }
    }

    @ViewBuilder private func noteMenu(_ doc: StudioDoc) -> some View {
        Button("Abrir") { studio.open(doc.id) }
        Button("Abrir em nova aba") { studio.openInNewTab(doc.id) }
        Button(studio.favorites.contains(doc.id) ? "Tirar do Início" : "Fixar no Início") { studio.toggleFavorite(doc.id) }
        Button("Duplicar") { studio.duplicate(doc.id) }
        Menu("Mover para…") {
            ForEach(destinations.filter { $0 != doc.directory }, id: \.self) { path in
                Button(display(path)) { move(doc, to: path) }
            }
        }
        Button("Renomear") { ask(.renameNote(doc), doc.title) }
        Divider()
        if StudioModel.hasMap { Button("Ver no Raio-X (Grafo)") { studio.xray(doc.id) } }
        if !doc.isPrivate { Button("Enviar ao agente…") { sending = doc } }
        Button("Histórico de versões") { history = doc }
        Button("Copiar link interno") { Clipboard.copy("[[\(doc.title)]]") }
        #if os(macOS)
        Button("Abrir no Finder") {
            if let url = studio.vault.location(doc.id) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        #endif
        Divider()
        Button("Excluir nota…", role: .destructive) { deleting = .deleteNote(doc) }
    }

    private var destinations: [String] {
        Set(StudioFolder.allCases.map(\.rawValue) + studio.folders + studio.docs.map(\.directory)).sorted()
    }

    private func display(_ path: String) -> String {
        let parts = path.split(separator: "/").map(String.init)
        return parts.indices.map { i in
            let prefix = parts[...i].joined(separator: "/")
            return StudioFolder(rawValue: prefix)?.title ?? studio.folderTitle(prefix)
        }
        .joined(separator: " / ")
    }

    private func row(_ doc: StudioDoc, indent: CGFloat) -> some View {
        let on = studio.openDoc == doc.id && studio.section == .studio
        return HStack(spacing: 7) {
                Image(systemName: doc.kind.symbol).font(.caption).frame(width: 16).foregroundStyle(TLColor.muted)
                Text(doc.title).font(.callout).lineLimit(1)
                Spacer(minLength: 0)
                if studio.proposals.contains(where: { $0.target == doc.id }) {
                    Circle().fill(TLColor.ai).frame(width: 7, height: 7).accessibilityLabel("Mudança para revisar")
                }
                #if os(iOS)
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(TLColor.faint)
                #endif
            }
            .padding(.leading, 6 + 14 * indent)
            .padding(.vertical, rowPadding)
            .padding(.trailing, 6)
            .background(on ? TLColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? TLColor.edge : Color.clear))
            .contentShape(Rectangle())
            .kOpensOnPress { studio.open(doc.id) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { studio.open(doc.id) }
            .draggable(doc.id)
            // soltar em cima de uma nota vale como soltar na pasta dela
            .dropDestination(for: String.self) { ids, _ in drop(ids, into: doc.directory) } isTargeted: { targeted(doc.directory, $0) }
            .contextMenu { noteMenu(doc) }
    }

    private var rowPadding: CGFloat {
        #if os(iOS)
        return 12
        #else
        return 5
        #endif
    }
}

/// Área de transferência nos dois aparelhos.
public enum Clipboard {
    public static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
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

    @State private var keepingPrint = false

    public var body: some View {
        KMenu("Novo") {
            [KItem("Nota em branco") { studio.newNote(today: host.today) },
             KItem("Diário de hoje") { studio.daily(host: host) },
             KItem("Guardar print…") {
                 if let refusal = PrintCapture.refusal(demo: host.isDemo) { studio.message = refusal } else { keepingPrint = true }
             }]
                + studio.docs.filter { $0.folder == .templates }.map { template in
                    KItem("Modelo: \(template.title)", id: template.id) {
                        studio.newNote(title: template.title + " " + host.today.value, template: template, today: host.today)
                    }
                }
        } label: {
            KCapsule("Novo", symbol: "plus")
        }
        .fixedSize()
        .sheet(isPresented: $keepingPrint) { PrintCaptureSheet(studio: studio, host: host) }
    }
}

/// ⌘K: lista e prévia no Mac, uma coluna no iPhone.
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
        return Palette.results(query, docs: studio.docs, tasks: host.snapshot.tasks, projects: studio.projects,
                               recents: studio.recents, shortcuts: ShortcutMap.load())
    }

    public var body: some View {
        let items = items
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(TLColor.muted)
                TextField("", text: $query)
                    .textFieldStyle(.plain)
                    .tint(TLColor.accentText)
                    .background(alignment: .leading) {
                        // texto de ajuda próprio: o do sistema some no tema escuro
                        if query.isEmpty { Text("Buscar ou agir…").font(.title3).foregroundStyle(TLColor.muted).allowsHitTesting(false) }
                    }
                    .accessibilityLabel("Buscar ou agir")
                    .font(.title3)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .onSubmit { run(items) }
                    .onChange(of: query) { _, text in
                        // "/" ou "tema" trocam a busca pelo leque de temas
                        if text.hasPrefix("/") || text.lowercased() == "tema" {
                            studio.openThemeHud(text.hasPrefix("/") ? String(text.dropFirst()) : "", host: host)
                            return
                        }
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
                Chip("em " + context)
                Button { close() } label: {
                    #if os(macOS)
                    Keycap("esc")
                    #else
                    Image(systemName: "xmark.circle.fill")
                    #endif
                }
                .buttonStyle(.plain)
                .foregroundStyle(TLColor.muted)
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
            HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        if items.isEmpty { Text("Nada encontrado.").foregroundStyle(TLColor.muted).padding() }
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            if !item.section.isEmpty, index == 0 || items[index - 1].section != item.section {
                                Text(item.section.uppercased())
                                    .font(.caption2.weight(.bold)).foregroundStyle(TLColor.muted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 10).padding(.top, index == 0 ? 0 : 8)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            row(item, index: index).id(index)
                            #if os(iOS)
                            if peek == item.id, case .open(let id) = item.action, let doc = studio.doc(id) { preview(doc) }
                            #endif
                        }
                    }
                    .padding(8)
                }
                .onChange(of: selected) { _, index in proxy.scrollTo(index) }
                .onChange(of: focusedTheme(items)) { _, id in previewLook(id) }
            }
            #if os(macOS)
            if hasPreview(items) {
                Rectangle().fill(TLColor.line).frame(width: 1)
                detail(items).frame(width: 300)
            }
            #endif
            }
            #if os(macOS)
            Hairline()
            HStack {
                Text("↑↓ · ↵ · esc")
                Spacer()
                Text(items.count == 1 ? "1 resultado" : "\(items.count) resultados")
            }
            .font(.caption2)
            .foregroundStyle(TLColor.muted)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            #endif
        }
        .foregroundStyle(TLColor.text)
        #if os(macOS)
        .frame(width: 680, height: 520)
        .background(TLColor.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(TLColor.edge).allowsHitTesting(false))
        .shadow(color: Color.black.opacity(0.28), radius: 28, y: 14)
        #else
        .background(TLColor.bg)
        #endif
        .onAppear { focused = true }
    }

    /// Tema sob a seleção, só quando a pessoa está buscando.
    private func focusedTheme(_ items: [PaletteItem]) -> String? {
        guard !query.isEmpty, items.indices.contains(selected), case .theme(let id) = items[selected].action else { return nil }
        return id
    }

    /// Prévia ao vivo enquanto o tema está selecionado; sair dele desfaz.
    private func previewLook(_ id: String?) {
        if let id {
            studio.beginLook(host)
            studio.previewTheme(id)
        } else if studio.paletteOpen {
            studio.cancelLook()
        }
    }

    private var quickCards: some View {
        HStack(spacing: 8) {
            quick("Nova nota", "doc.badge.plus", "newNote")
            quick("Nova tarefa", "plus.circle", "newTask")
            quick("Diário", "calendar.badge.clock", "daily")
            if StudioModel.hasMap { quick("Mapa", "point.3.connected.trianglepath.dotted", "map") }
        }
        .padding([.horizontal, .top], 12)
    }

    private func quick(_ title: String, _ symbol: String, _ command: String) -> some View {
        Button { studio.run(.command(command), host: host) } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.callout).foregroundStyle(TLColor.accentText)
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(TLColor.line))
            .contentShape(Rectangle())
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
                    #if os(macOS)
                    Text(item.detail).font(.caption).foregroundStyle(TLColor.muted)
                    #else
                    if !item.id.hasPrefix("cmd:") { Text(item.detail).font(.caption).foregroundStyle(TLColor.muted) }
                    #endif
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

    /// Onde a busca foi aberta.
    private var context: String {
        if studio.section == .studio, let id = studio.openDoc, let doc = studio.doc(id) { return doc.title }
        if studio.section == .studio, let folder = studio.openFolder { return studio.folderTitle(folder) }
        return studio.section.title
    }

    /// A coluna da direita só existe quando há um texto de nota para mostrar.
    private func previewDoc(_ items: [PaletteItem]) -> StudioDoc? {
        guard items.indices.contains(selected), case .open(let id) = items[selected].action,
              let doc = studio.doc(id), !doc.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return doc
    }

    private func hasPreview(_ items: [PaletteItem]) -> Bool { previewDoc(items) != nil }

    /// A prévia do item escolhido, na coluna da direita.
    private func detail(_ items: [PaletteItem]) -> some View {
        ScrollView {
            if let doc = previewDoc(items) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(doc.title).font(.headline)
                    if !doc.tags.isEmpty {
                        HStack(spacing: 4) { ForEach(doc.tags.prefix(3), id: \.self) { Chip("#" + $0) } }
                    }
                    preview(doc)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
        }
    }

    private func preview(_ doc: StudioDoc) -> some View {
        Text(doc.body.split(separator: "\n").map { Markdown.withoutImages(String($0)) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.prefix(8).map(Markdown.plain).joined(separator: "\n"))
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
