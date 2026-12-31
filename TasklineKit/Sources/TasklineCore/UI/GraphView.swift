#if canImport(SwiftUI)
import SwiftUI

/// Grafo com física de molas, de borda a borda e ajustado à área. `layered` organiza em andares.
struct GraphCanvas<Host: StudioHost>: View {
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

    /// Posições em pontos de tela, a partir do centro.
    @State private var positions: [String: GraphLayout.Point] = [:]
    @State private var dragging: String?
    @State private var start: GraphLayout.Point?
    @State private var pan = CGSize.zero
    @State private var panStart: CGSize?
    @State private var zoom: CGFloat = 1
    @State private var zoomStart: CGFloat?

    private var graph: StudioGraph {
        var g = StudioGraph(docs: studio.docs, projects: studio.projects, tasks: host.snapshot.tasks, refs: studio.taskRefs)
        var keep = Set(g.nodes.map(\.id))
        if let only {
            keep = only
        } else if let focus {
            keep = g.neighbors(focus).union([focus])
        } else {
            if let project {
                keep = Set(g.nodes.filter { $0.project.map(StudioDoc.slug) == StudioDoc.slug(project) }.map(\.id))
                keep.formUnion(keep.flatMap { g.neighbors($0) })
            }
            if !kinds.isEmpty { keep = Set(g.nodes.filter { keep.contains($0.id) && !kinds.contains($0.kind) }.map(\.id)) }
        }
        g.nodes.removeAll { !keep.contains($0.id) }
        g.edges.removeAll { !keep.contains($0.from) || !keep.contains($0.to) }
        return g
    }

    var body: some View {
        let graph = graph
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2 + pan.width, y: geo.size.height / 2 + pan.height)
            let marked = highlights(graph)
            let place: (String) -> CGPoint = { id in
                let p = positions[id] ?? GraphLayout.Point(0, 0)
                return CGPoint(x: center.x + p.x * zoom, y: center.y + p.y * zoom)
            }
            // no iPhone, rótulo só nos principais, para não virar um borrão
            let compact = geo.size.width < 500 && graph.nodes.count > 8
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { studio.graphSelection = nil }
                    .gesture(movable ? background : nil)
                Canvas { context, _ in
                    for edge in graph.edges {
                        let a = place(edge.from), b = place(edge.to)
                        var path = Path()
                        path.move(to: a)
                        path.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2 - (b.y - a.y) * 0.12,
                                                                  y: (a.y + b.y) / 2 + (b.x - a.x) * 0.12))
                        let chosen = studio.graphSelection == edge.from || studio.graphSelection == edge.to
                        let lit = marked.map { $0.contains(edge.from) && $0.contains(edge.to) } ?? true
                        context.stroke(path, with: .color(chosen ? TLColor.accent : TLColor.muted.opacity(lit ? 0.38 : 0.1)),
                                       style: StrokeStyle(lineWidth: chosen ? 1.4 : 0.8, dash: chosen ? [4, 4] : []))
                    }
                }
                .allowsHitTesting(false)
                ForEach(graph.nodes) { node in
                    nodeView(node, dim: marked.map { !$0.contains(node.id) } ?? false,
                             labeled: !compact || node.kind == .project || node.kind == .knowledge
                                 || marked?.contains(node.id) == true)
                        .position(place(node.id))
                        .gesture(drag(node.id))
                        #if os(macOS)
                        .onTapGesture(count: 2) { togglePin(node.id) }
                        #endif
                        .onTapGesture { select(node.id) }
                }
            }
            .modifier(ScrollPan(active: movable) { delta in
                pan.width += delta.width
                pan.height += delta.height
            })
            .task(id: "\(layered)|\(reorganize)|\(Int(geo.size.width / 80))x\(Int(geo.size.height / 80))|" + graph.nodes.map(\.id).joined()) {
                arrange(graph, in: geo.size)
            }
        }
        .clipped()
    }

    private var background: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let from = panStart ?? pan
                panStart = from
                pan = CGSize(width: from.width + value.translation.width, height: from.height + value.translation.height)
            }
            .onEnded { _ in panStart = nil }
            .simultaneously(with: MagnifyGesture()
                .onChanged { value in
                    let from = zoomStart ?? zoom
                    zoomStart = from
                    zoom = min(2.5, max(0.4, from * value.magnification))
                }
                .onEnded { _ in zoomStart = nil })
    }

    /// Molas (ou andares), depois ajusta à área e separa o que ficou em cima.
    private func arrange(_ graph: StudioGraph, in size: CGSize) {
        let ids = graph.nodes.map(\.id)
        var next: [String: GraphLayout.Point]
        if layered {
            next = Self.layers(graph.nodes)
        } else {
            next = GraphLayout.seed(ids)
            var cool = 1.0
            for _ in 0..<220 {
                if GraphLayout.step(&next, edges: graph.edges, pinned: [], heat: cool) < 0.3 { break }
                cool = max(cool * 0.985, 0.08)
            }
        }
        let compact = size.width < 500 && ids.count > 8
        let half = GraphLayout.Point(max(size.width / 2 - (compact ? 30 : 64), 40), max(size.height / 2 - 44, 40))
        next = GraphLayout.fit(next, half: half)
        if !layered {
            next = GraphLayout.separate(next, cell: compact ? GraphLayout.Point(48, 52) : GraphLayout.Point(112, 52), half: half)
        }
        for id in ids where studio.pinned.contains(id) { next[id] = positions[id] ?? next[id] }
        let first = positions.isEmpty
        withAnimation(first ? nil : .spring(duration: 0.5)) {
            positions = next
            pan = .zero
            zoom = 1
        }
    }

    private func highlights(_ graph: StudioGraph) -> Set<String>? {
        guard focus == nil, let selected = studio.graphSelection, graph.node(selected) != nil else { return nil }
        if studio.graphMode == .impact { return Set(graph.dependents(of: selected).keys).union([selected]) }
        return graph.neighbors(selected).union([selected])
    }

    /// Anel do estado: esperando você, travado, versão antiga ou feito.
    private func ring(_ node: GraphNode) -> Color? {
        if studio.proposals.contains(where: { $0.target == node.id }) { return TLColor.ai }
        if node.kind == .task, let task = host.snapshot.tasks.first(where: { StudioGraph.taskID($0.id) == node.id }) {
            if task.status == .done { return TLColor.ok }
            if task.agentState == .awaitingOK { return TLColor.warn }
            if task.blocker != nil { return TLColor.bad }
        }
        return StudioGraph.stale(studio.docs).contains { $0.doc.id == node.id } ? TLColor.warn : nil
    }

    private func nodeView(_ node: GraphNode, dim: Bool, labeled: Bool) -> some View {
        let selected = studio.graphSelection == node.id
        let state = ring(node)
        let side: CGFloat = node.kind == .project ? 36 : 28
        let isTask = node.kind == .task
        let done = isTask && host.snapshot.tasks.contains { StudioGraph.taskID($0.id) == node.id && $0.status == .done }
        let outdated = StudioGraph.stale(studio.docs).contains { $0.doc.id == node.id }
        return Image(systemName: node.isPrivate ? "lock.fill" : isTask ? (done ? "checkmark.circle.fill" : "circle") : node.kind.symbol)
            .font(.system(size: side * 0.42))
            .foregroundStyle(isTask && !done ? TLColor.muted : node.kind.color)
            .frame(width: side, height: side)
            .background(TLColor.card, in: Circle())
            .overlay(Circle().strokeBorder(selected ? TLColor.accent : state ?? TLColor.edge,
                                           style: StrokeStyle(lineWidth: selected || state != nil ? 2 : 1,
                                                              dash: outdated && !selected ? [3, 2] : [])))
            .overlay(alignment: .topTrailing) {
                if studio.pinned.contains(node.id) { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(TLColor.accentText) }
            }
            .overlay(alignment: .bottom) {
                if labeled {
                    Text(node.title).font(.caption2).lineLimit(1).frame(width: 108).offset(y: 16)
                        .allowsHitTesting(false)
                }
            }
            .padding(6)
            .foregroundStyle(TLColor.text)
            .opacity(dim ? 0.3 : 1)
            .contentShape(Circle())
            .accessibilityLabel(node.title + (outdated ? ", usa versão antiga" : ""))
            .accessibilityAddTraits(.isButton)
    }

    private func select(_ id: String) {
        studio.graphSelection = studio.graphSelection == id ? nil : id
        onSelect?(id)
    }

    private func togglePin(_ id: String) {
        if studio.pinned.contains(id) { studio.pinned.remove(id) } else { studio.pinned.insert(id) }
    }

    private func drag(_ id: String) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragging != id { dragging = id; start = positions[id] }
                guard let start else { return }
                positions[id] = GraphLayout.Point(start.x + value.translation.width / zoom,
                                                  start.y + value.translation.height / zoom)
            }
            .onEnded { _ in
                dragging = nil
                start = nil
            }
    }

    /// Andares: projetos, conhecimento e skills, notas, tarefas.
    static func layers(_ nodes: [GraphNode]) -> [String: GraphLayout.Point] {
        let order: [[GraphNode.Kind]] = [[.project], [.knowledge, .skill], [.doc], [.task]]
        var out: [String: GraphLayout.Point] = [:]
        var y = -260.0
        for kinds in order {
            let row = nodes.filter { kinds.contains($0.kind) }
            for (i, node) in row.enumerated() {
                out[node.id] = GraphLayout.Point((Double(i % 3) - Double(min(row.count, 3) - 1) / 2) * 120, y + Double(i / 3) * 62)
            }
            y += Double((row.count + 2) / 3) * 62 + 40
        }
        let middle = ((out.values.map(\.y).max() ?? 0) + (out.values.map(\.y).min() ?? 0)) / 2
        return out.mapValues { GraphLayout.Point($0.x, $0.y - middle) }
    }
}

/// No Mac, rolar com dois dedos move o mapa (o SwiftUI do macOS 14 não entrega esse gesto).
private struct ScrollPan: ViewModifier {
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
            HStack(spacing: 0) {
                canvas
                ScrollView { panel.padding(14) }.frame(width: 280).glass().padding([.vertical, .trailing], 12)
            }
            #else
            VStack(alignment: .leading, spacing: 8) {
                Text("Mapa Geral").screenTitle()
                // no iPhone a linha não cabe: rola em vez de empurrar a tela para os lados
                ScrollView(.horizontal, showsIndicators: false) { bar }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Hairline()
            canvas
            ScrollView { panel.padding(.horizontal, 16) }.frame(maxHeight: studio.graphSelection == nil ? 72 : 200)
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

    private var canvas: some View {
        // a legenda tem faixa própria, para nunca cobrir um nó
        VStack(spacing: 0) {
            GraphCanvas(studio: studio, host: host, project: project, kinds: hidden, layered: layered,
                        reorganize: reorganize, movable: true)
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
                     KItem("Reorganizar") { studio.pinned = []; reorganize += 1 }]
            } label: {
                Image(systemName: hidden.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    .frame(width: KMetrics.control, height: KMetrics.control)
            }
            .fixedSize()
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([("Esperando você", TLColor.warn), ("Travado", TLColor.bad), ("Versão antiga", TLColor.warn),
                     (TaskStatus.done.title, TLColor.ok)], id: \.0) { name, color in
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
            let graph = StudioGraph(docs: studio.docs, projects: studio.projects, tasks: host.snapshot.tasks, refs: studio.taskRefs)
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
            } else {
                #if os(macOS)
                Text("Clique num item do mapa para ver o que o agente receberia.").foregroundStyle(TLColor.muted)
                #else
                Text("Toque num item do mapa para ver o que o agente receberia.").foregroundStyle(TLColor.muted)
                #endif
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
