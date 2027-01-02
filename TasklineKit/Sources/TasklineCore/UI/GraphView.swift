#if canImport(SwiftUI)
import SwiftUI

/// Mapa por órbita, de borda a borda. O desenho é calculado fora da tela principal e guardado.
struct GraphCanvas<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    @ObservedObject var host: Host
    var focus: String? = nil
    /// Só estes itens (grafo de uma pasta ou projeto).
    var only: Set<String>? = nil
    var project: String? = nil
    var kinds: Set<GraphNode.Kind> = []
    var layered = false
    var reorganize = 0
    /// Arrastar o fundo, beliscar e rolar com dois dedos (tela cheia do Mapa).
    var movable = false
    var onSelect: ((String) -> Void)? = nil
    /// Tela cheia do Mapa: projeto grande vira "+N" e, filtrado, os itens ficam em dois anéis.
    var collapsing = false
    /// Clique no "+N" ou num item de fora: leva o mapa àquele projeto.
    var onProject: ((String) -> Void)? = nil
    /// Proporção da área inteira, para o painel abrir e fechar sem refazer o desenho.
    var shape: Double? = nil

    @State private var scene: GraphScene?
    @State private var shownScope: String?
    /// Depois que a pessoa arrasta ou aproxima, a vista é dela: nada mais reenquadra sozinho.
    @State private var touched = false
    @State private var start: GraphLayout.Point?
    /// A elasticidade em andamento (arraste ou o assentamento depois de soltar).
    @State private var spring: GraphSpring?
    @State private var springScope = ""
    @State private var springRound = 0
    @State private var pan = CGSize.zero
    @State private var panStart: CGSize?
    @State private var zoom: CGFloat = 1
    @State private var zoomStart: CGFloat?
    /// "+N concluídas" aberto, por projeto.
    @State private var expanded: Set<String> = []

    /// O recorte pedido, em texto: muda quando o desenho precisa ser refeito.
    private var scope: String {
        var parts: [String] = []
        parts.append(only.map { $0.sorted().joined(separator: ",") } ?? "")
        parts.append(focus ?? "")
        parts.append(project ?? "")
        parts.append(kinds.map(\.rawValue).sorted().joined(separator: ","))
        parts.append(String(layered))
        parts.append(String(reorganize))
        parts.append(String(collapsing))
        if collapsing { parts.append(studio.graphPinned ?? "") }
        if let project { parts.append(String(expanded.contains(project))) }
        return parts.joined(separator: "|")
    }

    var body: some View {
        GeometryReader { geo in
            // a proporção em degraus, para redimensionar a janela não refazer o desenho a cada ponto
            let aspect = ((shape ?? max(geo.size.width, 1) / max(geo.size.height, 1)) * 4).rounded() / 4
            let scope = scope
            // pedir o mapa aqui é o que mostra se algo mudou (a conta só é refeita quando muda)
            let full = studio.graph(tasks: host.snapshot.tasks)
            let key = "\(studio.graphVersion)|\(aspect)|\(studio.proposals.map(\.target).sorted().joined(separator: ","))|" + scope
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { studio.graphSelection = nil }
                    .gesture(movable ? background : nil)
                if let scene = studio.graphScenes[key] ?? scene { content(scene, scope: scope, size: geo.size) }
            }
            .modifier(ScrollPan(active: movable) { delta in
                touched = true
                pan.width += delta.width
                pan.height += delta.height
            })
            .task(id: key) { await prepare(full, key: key, scope: scope, aspect: aspect, size: geo.size) }
            .task(id: spring != nil) { await simulate() }
            .onChange(of: key) { _, _ in keepSpring() }
            .onDisappear(perform: keepSpring)
            .onChange(of: geo.size) { _, size in
                if !touched, let scene { frame(scene, in: size) }
            }
        }
        .clipped()
    }

    private func prepare(_ full: StudioGraph, key: String, scope: String, aspect: Double, size: CGSize) async {
        var next = studio.graphScenes[key]
        if next == nil {
            let docs = studio.docs, tasks = host.snapshot.tasks, proposals = Set(studio.proposals.map(\.target))
            let only = only, focus = focus, project = project, kinds = kinds, layered = layered
            let collapsing = collapsing, pinned = Set([studio.graphPinned].compactMap { $0 })
            let open = project.map { expanded.contains($0) } ?? false
            next = await Task.detached(priority: .userInitiated) {
                GraphScene(graph: full.filtered(only: only, focus: focus, project: project, hidden: kinds),
                           docs: docs, tasks: tasks, proposals: proposals, layered: layered, aspect: aspect,
                           collapsing: collapsing, project: project, pinned: pinned, expanded: open)
            }.value
        }
        guard !Task.isCancelled, let next else { return }
        studio.keepScene(next, for: key)
        scene = next
        // o primeiro desenho pode chegar com o cofre ainda carregando: enquadra de novo até a pessoa mexer
        if shownScope != scope {
            shownScope = scope
            touched = false
        }
        if !touched { frame(next, in: size) }
    }

    /// Centraliza o que o desenho ocupa (discos e nomes), com folga nas quatro bordas.
    private func frame(_ scene: GraphScene, in size: CGSize) {
        let box = scene.bounds, margin = 24.0
        let fit = min(1, max(size.width - margin * 2, 1) / max(box.maxX - box.minX, 1),
                      max(size.height - margin * 2, 1) / max(box.maxY - box.minY, 1))
        // cofre muito grande não encolhe até sumir: o resto se alcança arrastando
        zoom = max(fit, movable ? 0.5 : 0.4)
        pan = CGSize(width: -(box.minX + box.maxX) / 2 * zoom, height: -(box.minY + box.maxY) / 2 * zoom)
    }

    @ViewBuilder private func content(_ scene: GraphScene, scope: String, size: CGSize) -> some View {
        let center = CGPoint(x: size.width / 2 + pan.width, y: size.height / 2 + pan.height)
        let moved = studio.graphMoved[scope] ?? [:]
        let zoom = zoom
        // afastado, discos e nomes encolhem junto, e nada passa a cair em cima de nada
        let shrink = min(1, zoom)
        let place: (String) -> CGPoint = { id in
            let p = spring?.positions[id] ?? moved[id] ?? scene.positions[id] ?? GraphLayout.Point(0, 0)
            return CGPoint(x: center.x + p.x * zoom, y: center.y + p.y * zoom)
        }
        let selected = focus == nil ? studio.graphSelection.flatMap { scene.positions[$0] == nil ? nil : $0 } : nil
        let marked = highlights(scene.graph, selected)
        // só vira tela o que está à vista: em cofre grande, mover o mapa não redesenha tudo
        let window = CGRect(origin: .zero, size: size).insetBy(dx: -140, dy: -100)
        let names = targetNames(scene, from: selected)
        Canvas { context, _ in
            var plain = Path(), faded = Path(), chosen = Path(), heads = Path()
            var farPlain = Path(), farFaded = Path(), farChosen = Path()
            for edge in scene.lines {
                let a = place(edge.from), b = place(edge.to)
                let box = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x) + 1, height: abs(a.y - b.y) + 1)
                guard box.intersects(window) else { continue }
                let dx = b.x - a.x, dy = b.y - a.y, length = max((dx * dx + dy * dy).squareRoot(), 1)
                // a linha para antes do disco
                let from = (radius(scene, edge.from) + 3) * shrink, to = (radius(scene, edge.to) + 3) * shrink
                guard length > from + to else { continue }
                let head = CGPoint(x: a.x + dx / length * from, y: a.y + dy / length * from)
                var tail = CGPoint(x: b.x - dx / length * to, y: b.y - dy / length * to)
                let hot = selected == edge.from || selected == edge.to
                // a ponta da seta para antes do nome, para não ficar escondida atrás dele
                if hot, edge.kind != .belongs, let box = names[edge.to] {
                    var room = length - from - to - 12
                    while room > 0, box.contains(CGPoint(x: (tail.x - b.x) / shrink, y: (tail.y - b.y) / shrink)) {
                        tail.x -= dx / length * 3
                        tail.y -= dy / length * 3
                        room -= 3
                    }
                }
                let lit = marked.map { $0.contains(edge.from) && $0.contains(edge.to) } ?? true
                let far = scene.crossing.contains(edge)
                if hot {
                    if far {
                        farChosen.move(to: head)
                        farChosen.addLine(to: tail)
                    } else {
                        chosen.move(to: head)
                        chosen.addLine(to: tail)
                    }
                    if edge.kind != .belongs {
                        let ux = dx / length, uy = dy / length
                        heads.move(to: tail)
                        heads.addLine(to: CGPoint(x: tail.x - ux * 9 - uy * 4.5, y: tail.y - uy * 9 + ux * 4.5))
                        heads.addLine(to: CGPoint(x: tail.x - ux * 9 + uy * 4.5, y: tail.y - uy * 9 - ux * 4.5))
                        heads.closeSubpath()
                    }
                } else if far {
                    if lit {
                        farPlain.move(to: head)
                        farPlain.addLine(to: tail)
                    } else {
                        farFaded.move(to: head)
                        farFaded.addLine(to: tail)
                    }
                } else if lit {
                    plain.move(to: head)
                    plain.addLine(to: tail)
                } else {
                    faded.move(to: head)
                    faded.addLine(to: tail)
                }
            }
            context.stroke(plain, with: .color(TLColor.muted.opacity(0.4)), lineWidth: 1)
            context.stroke(faded, with: .color(TLColor.muted.opacity(0.12)), lineWidth: 1)
            context.stroke(chosen, with: .color(TLColor.accent), lineWidth: 1.6)
            context.stroke(farPlain, with: .color(TLColor.muted.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            context.stroke(farFaded, with: .color(TLColor.muted.opacity(0.12)), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            context.stroke(farChosen, with: .color(TLColor.accent), style: StrokeStyle(lineWidth: 1.6, dash: [6, 4]))
            context.fill(heads, with: .color(TLColor.accent))
        }
        .allowsHitTesting(false)
        ForEach(scene.graph.nodes.filter { window.contains(place($0.id)) }) { node in
            let dim = marked.map { !$0.contains(node.id) } ?? false
            GraphDisc(node: node, state: scene.states[node.id], side: scene.labels[node.id] ?? .below,
                      selected: selected == node.id, dim: dim,
                      // muito afastado, os nomes se atropelam: ficam os das pastas e os destacados
                      labeled: !node.title.isEmpty && (zoom >= 0.55 || node.kind == .project || marked?.contains(node.id) == true))
                .equatable()
                .scaleEffect(shrink)
                .position(place(node.id))
                .gesture(drag(node.id, scene: scene, scope: scope))
                .onTapGesture { tap(node) }
        }
    }

    /// O lugar do nome de cada item apontado pelo escolhido, em volta do próprio item.
    private func targetNames(_ scene: GraphScene, from selected: String?) -> [String: CGRect] {
        guard let selected else { return [:] }
        let targets = Set(scene.lines.filter { $0.from == selected || $0.to == selected }.map(\.to))
        var names: [String: CGRect] = [:]
        for node in scene.graph.nodes where targets.contains(node.id) {
            let box = GraphOrbit.boxes(node, side: scene.labels[node.id] ?? .below)[1]
            names[node.id] = CGRect(x: box.minX, y: box.minY, width: box.maxX - box.minX, height: box.maxY - box.minY)
        }
        return names
    }

    private func radius(_ scene: GraphScene, _ id: String) -> CGFloat {
        id.hasPrefix("project:") ? GraphDisc.folder / 2 : GraphDisc.item / 2
    }

    private var background: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                touched = true
                let from = panStart ?? pan
                panStart = from
                pan = CGSize(width: from.width + value.translation.width, height: from.height + value.translation.height)
            }
            .onEnded { _ in panStart = nil }
            .simultaneously(with: MagnifyGesture()
                .onChanged { value in
                    touched = true
                    let from = zoomStart ?? zoom
                    zoomStart = from
                    zoom = min(2.5, max(0.25, from * value.magnification))
                }
                .onEnded { _ in zoomStart = nil })
    }

    private func highlights(_ graph: StudioGraph, _ selected: String?) -> Set<String>? {
        guard let selected else { return nil }
        if studio.graphMode == .impact { return Set(graph.dependents(of: selected).keys).union([selected]) }
        var out = graph.neighbors(selected).union([selected])
        // ligação com outro projeto acende também a pasta de lá
        let home = graph.node(selected)?.project.map(StudioDoc.slug)
        for id in out {
            if let other = graph.node(id)?.project, StudioDoc.slug(other) != home { out.insert(StudioGraph.projectID(other)) }
        }
        return out
    }

    private func tap(_ node: GraphNode) {
        if node.more != nil {
            if node.id.hasPrefix("done:"), let project { expanded.insert(project) }
            else if let name = node.project { onProject?(name) }
        } else if let name = node.outside, let onProject {
            onProject(name)
        } else {
            select(node.id)
        }
    }

    private func select(_ id: String) {
        studio.graphSelection = studio.graphSelection == id ? nil : id
        onSelect?(id)
    }

    /// Arrastar um item o deixa onde foi solto (até "Reorganizar"); os ligados acompanham como molas.
    private func drag(_ id: String, scene: GraphScene, scope: String) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                touched = true
                if spring?.held != id {
                    keepSpring()
                    var positions = scene.positions
                    for (other, at) in studio.graphMoved[scope] ?? [:] where positions[other] != nil { positions[other] = at }
                    start = positions[id]
                    springScope = scope
                    springRound = reorganize
                    spring = GraphSpring(positions: positions, edges: scene.lines, held: id)
                }
                guard let start else { return }
                spring?.drag(to: GraphLayout.Point(start.x + value.translation.width / zoom,
                                                   start.y + value.translation.height / zoom))
            }
            .onEnded { _ in
                spring?.release()
                start = nil
            }
    }

    /// Roda só enquanto há o que mexer; parado, guarda as posições e encerra.
    private func simulate() async {
        while !Task.isCancelled, var next = spring {
            // preso e parado não muda nada: só espera, sem redesenhar
            if !next.settled {
                next.step()
                spring = next
            }
            if next.held == nil && next.settled {
                keepSpring()
                return
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func keepSpring() {
        guard let current = spring else { return }
        spring = nil
        // "Reorganizar" no meio do balanço: as posições antigas não voltam
        guard springRound == reorganize else { return }
        var moved = studio.graphMoved[springScope] ?? [:]
        for id in current.moving { moved[id] = current.positions[id] }
        studio.graphMoved[springScope] = moved
    }
}

/// Disco suave na cor do tipo, com o nome no lado livre. Anel só para estado e seleção.
private struct GraphDisc: View, Equatable {
    var themed = Themed()
    static let item: CGFloat = 30
    static let folder: CGFloat = 40

    let node: GraphNode
    let state: GraphState?
    let side: LabelSide
    let selected: Bool
    let dim: Bool
    let labeled: Bool
    @Environment(\.colorScheme) private var scheme

    static func == (a: Self, b: Self) -> Bool {
        a.node == b.node && a.state == b.state && a.side == b.side && a.selected == b.selected
            && a.dim == b.dim && a.labeled == b.labeled
    }

    private var symbol: String {
        if node.isPrivate { return "lock" }
        return node.kind == .task ? "circle" : node.kind.symbol
    }

    private var ring: Color? {
        if selected { return TLColor.accent }
        switch state {
        case .proposal: return TLColor.ai
        case .done: return TLColor.ok
        case .waiting, .stale: return TLColor.warn
        case .blocked: return TLColor.bad
        case nil: return nil
        }
    }

    var body: some View {
        let width = node.kind == .project ? Self.folder : Self.item
        let tint = node.kind == .task ? TLColor.muted : node.kind.color
        Group {
            if let more = node.more {
                Text("+\(more)").font(.system(size: 11, weight: .bold)).foregroundStyle(TLColor.muted)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: width * 0.44, weight: .medium))
                    .foregroundStyle(tint)
            }
        }
            .frame(width: width, height: width)
            .background(node.more == nil && node.outside == nil ? tint.opacity(0.13) : Color.clear, in: Circle())
            .background(TLColor.bg, in: Circle())
            .overlay {
                if node.outside != nil && ring == nil {
                    Circle().strokeBorder(TLColor.muted, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                } else if node.more != nil {
                    Circle().strokeBorder(TLColor.line)
                }
                if let ring {
                    Circle().strokeBorder(ring, style: StrokeStyle(lineWidth: 2, dash: state == .stale && !selected ? [3, 2] : []))
                        .padding(-3)
                }
            }
            .overlay(alignment: alignment) {
                if labeled { label }
            }
            // no escuro o disco esmaecido some mais: precisa de um pouco mais
            .opacity(dim ? (scheme == .dark ? 0.5 : 0.35) : 1)
            .contentShape(Circle().inset(by: -6))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isButton)
    }

    private var spoken: String {
        if let more = node.more { return "Mais \(more) \(node.title.isEmpty ? "itens de " + (node.project ?? "") : node.title)" }
        return node.title + (node.outside.map { ", em " + $0 } ?? "") + (state == .stale ? ", usa versão antiga" : "")
    }

    private var alignment: Alignment {
        switch side {
        case .below: return .bottom
        case .above: return .top
        case .left: return .leading
        case .right: return .trailing
        }
    }

    private var label: some View {
        // fundo discreto: uma linha que passe perto não encosta nas letras
        let text = VStack(spacing: 0) {
            Text(node.title)
                .font(node.kind == .project ? .callout.weight(.bold) : .caption.weight(.semibold))
                .foregroundStyle(TLColor.text)
                .lineLimit(2)
            if let outside = node.outside {
                Text("em " + outside).font(.caption2).foregroundStyle(TLColor.muted).lineLimit(1)
            }
        }
        .padding(.horizontal, 3)
        .background(TLColor.bg.opacity(0.85), in: RoundedRectangle(cornerRadius: 5))
        return Group {
            switch side {
            case .below:
                text.multilineTextAlignment(.center).frame(width: 128, height: 40, alignment: .top).offset(y: 44)
            case .above:
                text.multilineTextAlignment(.center).frame(width: 128, height: 40, alignment: .bottom).offset(y: -44)
            case .left:
                text.multilineTextAlignment(.trailing).frame(width: 112, height: 40, alignment: .trailing).offset(x: -118)
            case .right:
                text.multilineTextAlignment(.leading).frame(width: 112, height: 40, alignment: .leading).offset(x: 118)
            }
        }
        .allowsHitTesting(false)
    }
}

/// No Mac, rolar com dois dedos move o mapa (o SwiftUI do macOS 14 não entrega esse gesto).
private struct ScrollPan: ViewModifier {
    var themed = Themed()
    let active: Bool
    let move: (CGSize) -> Void
    #if os(macOS)
    @State var monitor: Any? = nil

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                if inside, active, monitor == nil {
                    monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                        move(CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
                        return nil
                    }
                } else if !inside {
                    stop()
                }
            }
            .onDisappear(perform: stop)
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
    #else
    func body(content: Content) -> some View { content }
    #endif
}

/// Mapa Geral: Raio-X de contexto, Mapa de impacto e Pulso do projeto.
public struct MapView<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let trailing: CGFloat
    @State private var project: String?
    @State private var hidden: Set<GraphNode.Kind> = []
    @State private var reorganize = 0
    @State private var layered = false
    @State private var sending = false

    public init(studio: StudioModel, host: Host, trailing: CGFloat = 0) {
        self.studio = studio
        self.host = host
        self.trailing = trailing
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            #if os(macOS)
            HStack(spacing: 12) {
                Text("Mapa Geral").screenTitle()
                Spacer(minLength: 12)
                bar
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Hairline()
            GeometryReader { geo in
                HStack(spacing: 0) {
                    canvas(shape: project == nil ? nil : Double(max(geo.size.width, 1) / max(geo.size.height - 40, 1)))
                        // por cima do mapa: escolher um item não muda o tamanho nem tira nada do lugar
                        .overlay(alignment: .trailing) {
                            if studio.graphMode == .xray && showsPanel { sidePanel }
                        }
                    if studio.graphMode != .xray { sidePanel }
                }
            }
            #else
            VStack(alignment: .leading, spacing: 8) {
                Text("Mapa Geral").screenTitle()
                // no iPhone a linha não cabe: rola em vez de empurrar a tela para os lados
                ScrollView(.horizontal, showsIndicators: false) { bar }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Hairline()
            canvas(shape: nil)
            if showsPanel {
                ScrollView { panel.padding(.horizontal, 16) }.frame(maxHeight: 200)
            }
            #endif
        }
        .foregroundStyle(TLColor.text)
        .padding(.trailing, trailing)
        .onAppear { applyRequestedProject() }
        .onChange(of: studio.mapProject) { _, _ in applyRequestedProject() }
        .sheet(isPresented: $sending) {
            if let id = studio.graphSelection, let subject = subject(id) {
                SendSheet(studio: studio, subject: id, title: subject.title, project: subject.project, linked: subject.linked)
            }
        }
    }

    private func applyRequestedProject() {
        guard let wanted = studio.mapProject else { return }
        project = studio.projects.first { StudioDoc.slug($0.name) == StudioDoc.slug(wanted) }?.name ?? wanted
        studio.mapProject = nil
    }

    private var sidePanel: some View {
        ScrollView { panel.padding(14) }.frame(width: 280).glass().padding([.vertical, .trailing], 12)
    }

    /// No Raio-X, sem nada escolhido não há painel: o mapa fica com a largura toda.
    private var showsPanel: Bool {
        guard studio.graphMode == .xray else { return true }
        return studio.graphSelection.flatMap(subject) != nil
    }

    private func canvas(shape: Double?) -> some View {
        // a legenda tem faixa própria, para nunca cobrir um nó
        VStack(spacing: 0) {
            GraphCanvas(studio: studio, host: host, project: project, kinds: hidden, layered: layered,
                        reorganize: reorganize, movable: true, collapsing: true,
                        onProject: { name in
                            project = studio.projects.first { StudioDoc.slug($0.name) == StudioDoc.slug(name) }?.name ?? name
                            studio.graphSelection = nil
                        }, shape: shape)
            legend.padding(.top, 4)
        }
    }

    /// Lentes, escopo e filtros numa linha só.
    @ViewBuilder private var bar: some View {
        #if os(iOS)
        VStack(alignment: .leading, spacing: 8) {
            lenses
            HStack(spacing: 8) {
                projectFilter
                Spacer(minLength: 0)
                filters
            }
        }
        #else
        HStack(spacing: 8) {
            lenses
            projectFilter
            filters
        }
        #endif
    }

    private var lenses: some View {
        PillSegments("Lente", selection: $studio.graphMode, options: GraphMode.allCases) { $0.title }
            .help(studio.graphMode.help)
    }

    private var projectFilter: some View {
        KDropdown("Projeto", selection: $project,
                  options: [KOption<String?>(nil, "Todos os projetos")]
                    + studio.projects.map { KOption<String?>($0.name, $0.name) })
    }

    private var filters: some View {
        KMenu("Filtros do mapa") {
                [GraphNode.Kind.doc, .knowledge, .skill, .task, .project].map { kind in
                    KItem(kind.title, checked: !hidden.contains(kind)) {
                        if hidden.remove(kind) == nil { hidden.insert(kind) }
                    }
                } + [KItem("Camadas", checked: layered) { layered.toggle() },
                     KItem("Reorganizar") { studio.graphMoved = [:]; reorganize += 1 }]
            } label: {
                Image(systemName: hidden.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    .frame(width: KMetrics.control, height: KMetrics.control)
            }
            .fixedSize()
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([("Esperando você", TLColor.warn), ("Travado", TLColor.bad), ("Versão antiga", TLColor.warn),
                     ("Proposta", TLColor.ai), (TaskStatus.done.title, TLColor.ok)], id: \.0) { name, color in
                HStack(spacing: 4) {
                    Circle().strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: name == "Versão antiga" ? [3, 2] : []))
                        .frame(width: 9, height: 9)
                    Text(name).lineLimit(1)
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(TLColor.muted)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(TLColor.card, in: Capsule())
        .overlay(Capsule().strokeBorder(TLColor.line))
        .padding(.bottom, 8)
        .allowsHitTesting(false)
    }

    private func subject(_ id: String) -> (title: String, project: String?, linked: [String])? {
        if let doc = studio.doc(id) { return (doc.title, doc.project, Markdown.links(doc.body) + doc.uses.map(\.title)) }
        if let task = host.snapshot.tasks.first(where: { StudioGraph.taskID($0.id) == id }) {
            let owner = host.snapshot.project(task.projectID)?.name
            let graph = studio.graph(tasks: host.snapshot.tasks)
            return (task.title, owner, graph.neighbors(id).compactMap { studio.doc($0)?.title }.sorted())
        }
        return nil
    }

    @ViewBuilder private var panel: some View {
        switch studio.graphMode {
        case .xray: xray
        case .impact: impact
        case .pulse: pulse
        }
    }

    private var xray: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let id = studio.graphSelection, let subject = subject(id) {
                Text(subject.title).font(.headline)
                PackList(pack: ContextPack(subject: id, project: subject.project, linked: subject.linked, docs: studio.docs))
                HStack {
                    if studio.doc(id) != nil { Button("Abrir") { studio.open(id) }.buttonStyle(AeliraButtonStyle()) }
                    if studio.doc(id)?.isPrivate != true {
                        Button("Enviar ao agente") { sending = true }.buttonStyle(AeliraButtonStyle(filled: true))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var impact: some View {
        let stale = StudioGraph.stale(studio.docs)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Usando versão antiga").font(.headline)
            if stale.isEmpty { Text("Tudo em dia.").foregroundStyle(TLColor.muted) }
            ForEach(stale.indices, id: \.self) { i in
                Button {
                    studio.graphPinned = stale[i].source.id
                    studio.graphSelection = stale[i].source.id
                } label: {
                    VStack(alignment: .leading) {
                        Text(stale[i].doc.title).font(.callout.weight(.semibold))
                        Text("usa \(stale[i].source.title) rev \(stale[i].used); hoje é rev \(stale[i].source.rev)")
                            .font(.caption).foregroundStyle(TLColor.warn)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pulse: some View {
        let all = ProjectPulse.all(projects: studio.projects, tasks: host.snapshot.tasks,
                                   docs: studio.docs, proposals: studio.proposals)
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(all) { p in
                Button {
                    project = project == p.name ? nil : p.name
                    studio.graphSelection = StudioGraph.projectID(p.name)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(p.name).font(.callout.weight(.bold))
                            Spacer()
                            Text(p.mood).font(.caption.weight(.semibold))
                                .foregroundStyle(p.waiting > 0 ? TLColor.warn : p.blocked > 0 ? TLColor.bad : TLColor.ok)
                        }
                        Text("\(p.open) \(p.open == 1 ? "aberta" : "abertas") · \(p.done) \(p.done == 1 ? "feita" : "feitas") · \(p.blocked) \(p.blocked == 1 ? "travada" : "travadas") · \(p.documents) \(p.documents == 1 ? "nota" : "notas")")
                            .font(.caption).foregroundStyle(TLColor.muted)
                    }
                    .padding(8)
                    .background(project == p.name ? TLColor.accentSoft : TLColor.card2, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
