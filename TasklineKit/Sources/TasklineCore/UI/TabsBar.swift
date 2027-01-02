#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

private func symbol(for id: String) -> String {
    switch TabTarget(id) {
    case .note: return "doc.text"
    case .task: return "checkmark.circle"
    case .folder: return "folder"
    }
}

/// Menu de contexto de uma aba: grupo e fechar. O mesmo no Mac e no iPhone.
private struct TabMenu: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let id: String
    let close: () -> Void

    var body: some View {
        let current = studio.tabs.group(of: id)
        Menu("Mover para grupo") {
            ForEach(studio.tabs.groups.filter { $0.id != current?.id }) { group in
                Button(group.name) { studio.editTabs { $0.add(id, to: group.id) } }
            }
            Button("Novo grupo", systemImage: "plus") { studio.editTabs { $0.newGroup(for: id) } }
        }
        Divider()
        #if os(macOS)
        move("Mover para a esquerda", "arrow.left", -1)
        move("Mover para a direita", "arrow.right", 1)
        #else
        move("Mover para cima", "arrow.up", -1)
        move("Mover para baixo", "arrow.down", 1)
        #endif
        Divider()
        if current != nil {
            Button("Tirar do grupo", systemImage: "rectangle.badge.minus") { studio.editTabs { $0.ungroup(id) } }
        }
        Divider()
        Button("Fechar aba", systemImage: "xmark", action: close)
    }

    private func move(_ title: String, _ symbol: String, _ step: Int) -> some View {
        Button(title, systemImage: symbol) { studio.editTabs { $0.shift(id, by: step) } }
            .disabled(!studio.tabs.canShift(id, by: step))
    }
}

/// Cor, recolher e desfazer de um grupo.
private struct GroupMenu: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let group: TabGroup
    let rename: () -> Void

    var body: some View {
        Button("Renomear", systemImage: "pencil", action: rename)
        #if os(macOS)
        move("Mover grupo para a esquerda", "arrow.left", -1)
        move("Mover grupo para a direita", "arrow.right", 1)
        #else
        move("Mover grupo para cima", "arrow.up", -1)
        move("Mover grupo para baixo", "arrow.down", 1)
        #endif
        Menu("Cor") {
            ForEach(TLPalette.names, id: \.self) { name in
                Button {
                    studio.editTabs { $0.update(group.id) { $0.color = name } }
                } label: {
                    if name == group.color {
                        Label(TLPalette.title(name), systemImage: "checkmark")
                    } else {
                        Text(TLPalette.title(name))
                    }
                }
            }
        }
        Button("Desfazer grupo", systemImage: "rectangle.stack.badge.minus") { studio.editTabs { $0.dissolve(group.id) } }
        Button("Fechar grupo", systemImage: "xmark", role: .destructive) { studio.editTabs { $0.closeGroup(group.id) } }
    }

    private func move(_ title: String, _ symbol: String, _ step: Int) -> some View {
        Button(title, systemImage: symbol) { studio.editTabs { $0.shiftGroup(group.id, by: step) } }
            .disabled(!studio.tabs.canShiftGroup(group.id, by: step))
    }
}

#if os(macOS)
/// Arraste sobre uma aba ou nome de grupo, com a posição do ponteiro (para o marcador).
private struct TabDrop: DropDelegate {
    let hover: @MainActor (Double) -> Void
    let leave: @MainActor () -> Void
    let perform: @MainActor @Sendable (String, Double) -> Void

    func dropEntered(info: DropInfo) { hover(info.location.x) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        hover(info.location.x)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { leave() }

    func performDrop(info: DropInfo) -> Bool {
        leave()
        guard let provider = info.itemProviders(for: [UTType.plainText]).first else { return false }
        let x = info.location.x
        let perform = perform
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? String else { return }
            Task { @MainActor in perform(text, x) }
        }
        return true
    }
}

/// A faixa única do topo, 40 pt: abas à esquerda, ⌘K à direita.
public struct NoteTabsBar: View {
    var themed = Themed()
    @AppStorage(ShortcutMap.key) private var shortcuts = ""
    @ObservedObject private var studio: StudioModel
    private let showTask: (UUID) -> Void
    @State private var widths: [String: CGFloat] = [:]
    @State private var contentWidth: CGFloat = 0
    @State private var visibleWidth: CGFloat = 0
    /// Onde a fila começa em relação à área visível (negativo quando rolada).
    @State private var offset: CGFloat = 0
    @State private var hovered: String?
    @FocusState private var focusedTab: String?
    @State private var renaming: String?
    /// O que saiu desta faixa no arraste, e onde cairia se fosse solto agora.
    @State private var dragged: String?
    @State private var watching: Task<Void, Never>?
    @State private var mark: NoteTabs.DropMark?
    /// Aba arrastada por cima do nome de um grupo.
    @State private var overGroup: String?

    public init(studio: StudioModel, showTask: @escaping (UUID) -> Void) {
        self.studio = studio
        self.showTask = showTask
    }

    private var front: String? { studio.currentTab(task: nil) }

    public var body: some View {
        HStack(spacing: 8) {
            strip
            if contentWidth > visibleWidth + 1 { overflow }
            plus
            search
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(TLColor.bg)
        .overlay(alignment: .bottom) { Hairline() }
        .background { keys }
        .onDisappear { NSApp.keyWindow?.isMovable = true }
    }

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(studio.tabs.segments) { segment in
                        if let group = segment.group {
                            grouped(group, segment.ids)
                        } else {
                            ForEach(segment.ids, id: \.self) { tab($0) }
                        }
                    }
                }
                // folga para o marcador de arraste nas pontas
                .padding(.horizontal, 3)
                .background(GeometryReader { geo in
                    let start = geo.frame(in: .named("abas")).minX
                    Color.clear
                        .onAppear {
                            contentWidth = geo.size.width
                            offset = start
                        }
                        .onChange(of: geo.size.width) { _, value in contentWidth = value }
                        .onChange(of: start) { _, value in offset = value }
                })
                // arrastar uma aba não pode arrastar a janela junto
                .onHover { NSApp.keyWindow?.isMovable = !$0 }
            }
            .scrollIndicators(.never)
            .coordinateSpace(name: "abas")
            .mask { EdgeFade(leading: offset < -1, trailing: offset + contentWidth > visibleWidth + 1) }
            // a aba ativa fica sempre à vista, fora da borda esmaecida
            .onAppear { DispatchQueue.main.async { reveal(proxy) } }
            // com o botão apertado a faixa não anda, senão o arraste começaria fora da aba
            .onChange(of: front) { _, _ in if NSEvent.pressedMouseButtons & 1 == 0 { reveal(proxy) } }
            .onChange(of: contentWidth) { _, _ in reveal(proxy) }
            .onChange(of: visibleWidth) { _, _ in reveal(proxy) }
        }
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { visibleWidth = geo.size.width }
                .onChange(of: geo.size.width) { _, value in visibleWidth = value }
        })
    }

    private func reveal(_ proxy: ScrollViewProxy) {
        if let front { proxy.scrollTo(front, anchor: .center) }
    }

    private func grouped(_ group: TabGroup, _ ids: [String]) -> some View {
        let color = TLColor.project(group.color)
        let toggle = { studio.editTabs { $0.update(group.id) { $0.collapsed.toggle() } } }
        return HStack(spacing: 2) {
            // sem `Button`, como na aba: é o que deixa o arraste do grupo começar
            Text(group.collapsed ? "\(group.name) · \(ids.count)" : group.name)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(TLColor.text)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(color.opacity(0.45), in: Capsule())
                .contentShape(Capsule())
                .onTapGesture(perform: toggle)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, toggle)
                .accessibilityLabel("Grupo \(group.name), \(ids.count) abas")
                .accessibilityValue(group.collapsed ? "recolhido" : "aberto")
                .focusable(interactions: .activate)
                .focused($focusedTab, equals: "g:" + group.id)
                .kFocusRing(Capsule(), focused: focusedTab == "g:" + group.id)
                .onKeyPress(keys: [.return, .space]) { _ in
                    toggle()
                    return .handled
                }
            .contextMenu { GroupMenu(studio: studio, group: group) { renaming = group.id } }
            .popover(isPresented: Binding(get: { renaming == group.id }, set: { if !$0 { renaming = nil } })) {
                TextField("Nome do grupo", text: Binding(
                    get: { group.name },
                    set: { value in studio.editTabs { $0.update(group.id) { $0.name = value } } }))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                    .padding(12)
                    .onSubmit { renaming = nil }
            }
            .onDrag { begin(NoteTabs.dragPayload(group: group.id)) }
            .overlay(Capsule().strokeBorder(TLColor.accent, lineWidth: overGroup == group.id ? 2 : 0))
            // aba solta no nome entra no grupo; outro grupo troca de lugar com este
            .onDrop(of: [UTType.plainText], delegate: TabDrop(
                hover: { _ in
                    guard let dragged, let first = ids.first else { return }
                    if NoteTabs.draggedGroup(dragged) != nil {
                        mark = studio.tabs.dropMark(of: dragged, over: first, x: 0, width: 1)
                    } else if !ids.contains(dragged) {
                        overGroup = group.id
                    }
                },
                leave: clearMarks,
                perform: { item, _ in
                    guard let first = ids.first else { return }
                    if NoteTabs.draggedGroup(item) != nil {
                        if let spot = studio.tabs.dropMark(of: item, over: first, x: 0, width: 1) {
                            studio.editTabs { $0.drop(item, at: spot) }
                        }
                    } else if !ids.contains(item) {
                        studio.editTabs { $0.add(item, to: group.id) }
                    }
                }))
            if !group.collapsed { ForEach(ids, id: \.self) { tab($0) } }
        }
        .padding(2)
        .background(color.opacity(0.18), in: Capsule())
    }

    private func tab(_ id: String) -> some View {
        let active = front == id
        let title = studio.tabTitle(id)
        return HStack(spacing: 0) {
            // sem `Button`: no Mac ele engole o clique e o arraste não começa
            HStack(spacing: 6) {
                Image(systemName: symbol(for: id)).font(.system(size: 11)).foregroundStyle(TLColor.muted)
                Text(title)
                    .font(.system(size: 12, weight: active ? .bold : .medium))
                    .foregroundStyle(active ? TLColor.text : TLColor.muted)
                    .lineLimit(1)
                    .frame(maxWidth: 180)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.leading, 12)
            .frame(height: 28)
            .contentShape(Rectangle())
            .kOpensOnPress { studio.activate(id, showTask: showTask) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { studio.activate(id, showTask: showTask) }
            // foco pelo teclado sem roubar o clique nem o arraste
            .focusable(interactions: .activate)
            .focused($focusedTab, equals: id)
            .kFocusRing(Capsule(), focused: focusedTab == id)
            .onKeyPress(keys: [.return, .space]) { _ in
                studio.activate(id, showTask: showTask)
                return .handled
            }
            Button { close(id) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(TLColor.muted)
                    .frame(width: 24, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(active || hovered == id ? 1 : 0)
            .accessibilityLabel("Fechar aba \(title)")
        }
        .background(active ? TLColor.accentSoft : (hovered == id ? TLColor.card2 : Color.clear), in: Capsule())
        .overlay(Capsule().strokeBorder(active ? TLColor.edge : Color.clear))
        .onHover { inside in
            if inside { hovered = id } else if hovered == id { hovered = nil }
        }
        .background(GeometryReader { geo in
            Color.clear.onAppear { widths[id] = geo.size.width }
                .onChange(of: geo.size.width) { _, value in widths[id] = value }
        })
        .contextMenu { TabMenu(studio: studio, id: id) { close(id) } }
        .onDrag { begin(id) }
        .overlay(alignment: .leading) { if mark == NoteTabs.DropMark(id, .before) { insertion.offset(x: -3.5) } }
        .overlay(alignment: .trailing) { if mark == NoteTabs.DropMark(id, .after) { insertion.offset(x: 3.5) } }
        .overlay { if mark == NoteTabs.DropMark(id, .join) { Capsule().strokeBorder(TLColor.accent, lineWidth: 2) } }
        // nas pontas reordena; no meio de outra aba, agrupa
        .onDrop(of: [UTType.plainText], delegate: TabDrop(
            hover: { x in
                mark = dragged.flatMap { studio.tabs.dropMark(of: $0, over: id, x: x, width: widths[id] ?? 0) }
            },
            leave: clearMarks,
            perform: { item, x in
                guard let spot = studio.tabs.dropMark(of: item, over: id, x: x, width: widths[id] ?? 0) else { return }
                studio.editTabs { $0.drop(item, at: spot) }
            }))
        .id(id)
    }

    private var insertion: some View {
        Capsule().fill(TLColor.accent).frame(width: 3, height: 24).allowsHitTesting(false)
    }

    private func begin(_ payload: String) -> NSItemProvider {
        dragged = payload
        // o `onDrag` não avisa quando o arraste acaba: sem isto, um texto arrastado
        // de fora depois acenderia o marcador do arraste antigo
        watching?.cancel()
        watching = Task { @MainActor in
            while NSEvent.pressedMouseButtons & 1 != 0, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard !Task.isCancelled else { return }
            dragged = nil
            clearMarks()
        }
        return NSItemProvider(object: payload as NSString)
    }

    private func clearMarks() {
        mark = nil
        overGroup = nil
    }

    private var overflow: some View {
        KMenu("Todas as abas", items: {
            studio.tabs.ids.map { id in
                KItem(studio.tabTitle(id), id: id, symbol: symbol(for: id), checked: front == id) {
                    studio.activate(id, showTask: showTask)
                }
            }
        }) {
            Image(systemName: "chevron.down").foregroundStyle(TLColor.muted).frame(width: 28, height: 28)
        }
    }

    private var plus: some View {
        Button { studio.newTab() } label: {
            Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(TLColor.muted)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Nova aba (ou ⌘-clique num item)")
        .accessibilityLabel("Nova aba")
    }

    private var search: some View {
        Button { studio.paletteOpen = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 13))
                Keycap(ShortcutMap(stored: shortcuts).combo(.palette).display)
            }
            .foregroundStyle(TLColor.muted)
            .padding(.horizontal, 6)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Buscar ou agir")
        .accessibilityLabel("Buscar ou agir")
    }

    private func close(_ id: String) {
        studio.closeTab(id, showTask: showTask)
    }

    /// Fechar a aba e passar para a próxima ou a anterior (⌘W, ⌘⇧] e ⌘⇧[ por padrão).
    /// Com uma aba só, ⌘W continua fechando a janela.
    private var keys: some View {
        Group {
            if studio.tabs.ids.count >= 2, let front {
                Button("Fechar aba") { close(front) }.kShortcut(.closeTab, ShortcutMap(stored: shortcuts))
                Button("Próxima aba") { studio.stepTab(1, showTask: showTask) }
                    .kShortcut(.nextTab, ShortcutMap(stored: shortcuts))
                Button("Aba anterior") { studio.stepTab(-1, showTask: showTask) }
                    .kShortcut(.previousTab, ShortcutMap(stored: shortcuts))
                Button("Mover aba para a esquerda") { studio.editTabs { $0.shift(front, by: -1) } }
                    .kShortcut(.moveTabLeft, ShortcutMap(stored: shortcuts))
                Button("Mover aba para a direita") { studio.editTabs { $0.shift(front, by: 1) } }
                    .kShortcut(.moveTabRight, ShortcutMap(stored: shortcuts))
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}
#else
/// No iPhone o alternador é um contador no alto da nota; abre a folha com os grupos.
struct NoteTabsMenu: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let showTask: (UUID) -> Void
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Text("\(studio.tabs.ids.count)")
                .font(.caption.weight(.bold))
                .frame(width: 24, height: 24)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(TLColor.text, lineWidth: 1.5))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("\(studio.tabs.ids.count) abas abertas")
        .onAppear {
            if SmokeHarness.bool("smokeTabsSheet") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    open = true
                    SmokeHarness.markReady(after: 0.9)
                }
            }
        }
        .sheet(isPresented: $open) {
            TabsSheet(studio: studio, showTask: showTask, close: { open = false })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(TLColor.bg)
        }
    }
}

private struct TabsSheet: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let showTask: (UUID) -> Void
    let close: () -> Void
    @State private var renaming: TabGroup?
    @State private var name = ""

    var body: some View {
        List {
            HStack {
                Text("Abas").font(.system(.title2, design: .serif, weight: .semibold))
                Spacer()
                Button("Fechar as outras") { studio.closeOtherTabs() }
                    .buttonStyle(AeliraButtonStyle(.quiet))
            }
            .listRowBackground(Color.clear)
            ForEach(studio.tabs.segments) { segment in
                if let group = segment.group {
                    Section {
                        if !group.collapsed { ForEach(segment.ids, id: \.self) { row($0) } }
                    } header: {
                        header(group, count: segment.ids.count)
                    }
                } else {
                    ForEach(segment.ids, id: \.self) { row($0) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .foregroundStyle(TLColor.text)
        .alert("Nome do grupo", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nome", text: $name)
            Button("Cancelar", role: .cancel) {}
            Button("Guardar") {
                if let group = renaming, !name.isEmpty { studio.editTabs { $0.update(group.id) { $0.name = name } } }
            }
        }
    }

    private func header(_ group: TabGroup, count: Int) -> some View {
        Button {
            studio.editTabs { $0.update(group.id) { $0.collapsed.toggle() } }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: group.collapsed ? "chevron.right" : "chevron.down")
                Text("\(group.name) · \(count)").font(.callout.weight(.bold)).textCase(nil)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(TLColor.project(group.color).opacity(0.45), in: Capsule())
                Spacer()
            }
            .foregroundStyle(TLColor.text)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .contextMenu {
            GroupMenu(studio: studio, group: group) {
                name = group.name
                renaming = group
            }
        }
    }

    private func row(_ id: String) -> some View {
        let active = studio.currentTab(task: nil) == id
        return Button {
            close()
            studio.activate(id, showTask: showTask)
        } label: {
            Label {
                Text(studio.tabTitle(id)).font(.callout.weight(active ? .bold : .regular)).lineLimit(1)
            } icon: {
                Image(systemName: symbol(for: id)).foregroundStyle(active ? TLColor.accentText : TLColor.muted)
            }
            .foregroundStyle(TLColor.text)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .listRowBackground(active ? TLColor.accentSoft : TLColor.card)
        .accessibilityAddTraits(active ? .isSelected : [])
        .swipeActions { Button("Fechar", role: .destructive) { studio.closeTab(id, showTask: showTask) } }
        .contextMenu { TabMenu(studio: studio, id: id) { studio.closeTab(id, showTask: showTask) } }
    }
}
#endif

/// `Projetos / x`: linha pequena acima do título; cada pasta abre a coleção dela (M13).
struct Breadcrumb: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    /// Pasta do que está aberto (a da nota) ou a própria coleção.
    let path: String
    let includesLast: Bool

    var body: some View {
        var parts = path.split(separator: "/").map(String.init)
        if !includesLast { parts = Array(parts.dropLast()) }
        return HStack(spacing: 6) {
            ForEach(parts.indices, id: \.self) { i in
                let prefix = parts[...i].joined(separator: "/")
                if i > 0 { Text("/").foregroundStyle(TLColor.faint).accessibilityHidden(true) }
                Button(StudioFolder(rawValue: prefix)?.title ?? studio.folderTitle(prefix)) { studio.show(folder: prefix) }
                    .buttonStyle(.plain)
            }
        }
        .font(.caption)
        .foregroundStyle(TLColor.muted)
        .lineLimit(1)
    }
}
#endif
