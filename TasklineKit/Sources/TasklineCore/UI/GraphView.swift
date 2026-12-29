#if canImport(SwiftUI)
import SwiftUI

/// Grafo com física de molas. `layered` organiza em andares (padrão no iPhone).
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
    var onSelect: ((String) -> Void)? = nil

    @State private var positions: [String: GraphLayout.Point] = [:]
    @State private var dragging: String?
    @State private var start: GraphLayout.Point?
    /// Depois de arrumado, os itens não encolhem mais: a área rola.
    @State private var settled = false

    private var graph: StudioGraph {
        var g = StudioGraph(docs: studio.docs, projects: host.snapshot.projects, tasks: host.snapshot.tasks)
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
            // arrumado ou em andares, os itens não encolhem: a área cresce e rola
            let shown = layered ? Self.layers(graph.nodes) : settled ? positions : [:]
            let wide = shown.values.map { abs($0.x) }.max() ?? 0, tall = shown.values.map { abs($0.y) }.max() ?? 0
            let size = CGSize(width: max(geo.size.width, CGFloat(wide * 2 + (layered ? 0 : 120))),
                              height: max(geo.size.height, CGFloat(tall * 2 + 80)))
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let marked = highlights(graph)
            let scale = layered || settled ? 1 : fit(size)
            let place: (String) -> CGPoint = { id in
                let p = positions[id] ?? GraphLayout.Point(0, 0)
                return CGPoint(x: center.x + p.x * scale, y: center.y + p.y * scale)
            }
            ScrollView([.horizontal, .vertical]) {
                ZStack {
                    Canvas { context, _ in
                        for edge in graph.edges {
                            var path = Path()
                            path.move(to: place(edge.from))
                            path.addLine(to: place(edge.to))
                            let lit = marked.map { $0.contains(edge.from) && $0.contains(edge.to) } ?? true
                            context.stroke(path, with: .color(TLColor.muted.opacity(lit ? 0.6 : 0.15)),
                                           style: StrokeStyle(lineWidth: 1.2, dash: edge.kind == .belongs ? [3, 4] : []))
                        }
                    }
                    ForEach(graph.nodes) { node in
                        nodeView(node, dim: marked.map { !$0.contains(node.id) } ?? false)
                            .position(place(node.id))
                            .gesture(drag(node.id, scale: scale))
                            #if os(macOS)
                            .onTapGesture(count: 2) { togglePin(node.id) }
                            #endif
                            .onTapGesture { select(node.id) }
                    }
                }
                .frame(width: size.width, height: size.height)
            }
            .scrollDisabled(size.width <= geo.size.width && size.height <= geo.size.height)
            .task(id: "\(layered)|\(reorganize)|\(Int(geo.size.width / 80))x\(Int(geo.size.height / 80))|" + graph.nodes.map(\.id).joined()) {
                await run(graph, in: geo.size)
            }
        }
        .clipped()
    }

    /// Encolhe para caber.
    private func fit(_ size: CGSize) -> Double {
        let x = positions.values.map { abs($0.x) }.max() ?? 0, y = positions.values.map { abs($0.y) }.max() ?? 0
        return min(1.3, min((size.width / 2 - 60) / max(x, 60), (size.height / 2 - 40) / max(y, 40)))
    }

    private func highlights(_ graph: StudioGraph) -> Set<String>? {
        guard focus == nil, let selected = studio.graphSelection, graph.node(selected) != nil else { return nil }
        if studio.graphMode == .impact { return Set(graph.dependents(of: selected).keys).union([selected]) }
        return graph.neighbors(selected).union([selected])
    }

    private func nodeView(_ node: GraphNode, dim: Bool) -> some View {
        let old = studio.graphMode == .impact && StudioGraph.stale(studio.docs).contains { $0.doc.id == node.id }
        return VStack(spacing: 2) {
            Image(systemName: node.isPrivate ? "lock.fill" : node.kind.symbol)
                .foregroundStyle(node.kind.color)
                .frame(width: 30, height: 30)
                .background(TLColor.card2, in: Circle())
                .overlay(Circle().strokeBorder(studio.graphSelection == node.id ? TLColor.accent : old ? TLColor.warn : TLColor.edge,
                                               lineWidth: studio.graphSelection == node.id || old ? 2.5 : 1))
                .overlay(alignment: .topTrailing) {
                    if studio.pinned.contains(node.id) { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(TLColor.accentText) }
                }
            Text(node.title).font(.caption2).lineLimit(1).frame(maxWidth: 110)
        }
        .foregroundStyle(TLColor.text)
        .opacity(dim ? 0.3 : 1)
        .contentShape(Rectangle())
        .accessibilityLabel(node.title + (old ? ", usa versão antiga" : ""))
        .accessibilityAddTraits(.isButton)
    }

    private func select(_ id: String) {
        studio.graphSelection = studio.graphSelection == id ? nil : id
        onSelect?(id)
    }

    private func togglePin(_ id: String) {
        if studio.pinned.contains(id) { studio.pinned.remove(id) } else { studio.pinned.insert(id) }
    }

    private func drag(_ id: String, scale: Double) -> some Gesture {
        let move = DragGesture(minimumDistance: 4)
        #if os(iOS)
        // segurar e arrastar, para não brigar com a rolagem
        return LongPressGesture(minimumDuration: 0.25).sequenced(before: move)
            .onChanged { value in
                if case .second(true, let drag?) = value { moved(id, drag.translation, scale) }
            }
            .onEnded { _ in released() }
        #else
        return move.onChanged { moved(id, $0.translation, scale) }.onEnded { _ in released() }
        #endif
    }

    private func moved(_ id: String, _ translation: CGSize, _ scale: Double) {
        if dragging != id { dragging = id; start = positions[id] }
        guard let start, scale > 0 else { return }
        positions[id] = GraphLayout.Point(start.x + translation.width / scale, start.y + translation.height / scale)
    }

    private func released() {
        dragging = nil
        start = nil
    }

    @MainActor private func run(_ graph: StudioGraph, in size: CGSize) async {
        let ids = graph.nodes.map(\.id)
        if layered {
            positions = Self.layers(graph.nodes)
            return
        }
        var next = GraphLayout.seed(ids)
        for id in ids where studio.pinned.contains(id) { next[id] = positions[id] ?? next[id] }
        settled = false
        positions = next
        var cool = 1.0
        for _ in 0..<150 {
            if Task.isCancelled { return }
            var current = positions
            var pinned = studio.pinned
            if let dragging { pinned.insert(dragging); cool = max(cool, 0.5) }
            let moved = GraphLayout.step(&current, edges: graph.edges, pinned: pinned, heat: cool)
            positions = current
            cool = max(cool * 0.985, 0.08)
            if moved < 0.3, dragging == nil { break }
            try? await Task.sleep(nanoseconds: 16_000_000)
        }
        if Task.isCancelled { return }
        let half = GraphLayout.Point(size.width / 2, size.height / 2)
        withAnimation(.spring(duration: 0.6)) {
            positions = GraphLayout.declutter(positions, pinned: studio.pinned, half: half)
            settled = true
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

/// Mapa Geral: Raio-X de contexto, Mapa de impacto e Pulso do projeto.
public struct MapView<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let trailing: CGFloat
    @State private var project: String?
    @State private var hidden: Set<GraphNode.Kind> = []
    @State private var reorganize = 0
    #if os(iOS)
    @State private var layered = true
    #else
    @State private var layered = false
    #endif
    @State private var sending = false

    public init(studio: StudioModel, host: Host, trailing: CGFloat = 0) {
        self.studio = studio
        self.host = host
        self.trailing = trailing
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mapa Geral").font(.largeTitle.weight(.heavy))
            PillSegments("Modo", selection: $studio.graphMode, options: GraphMode.allCases, expands: true) { $0.title }
            Text(studio.graphMode.help).font(.callout).foregroundStyle(TLColor.muted)
            filters
            #if os(macOS)
            HStack(spacing: 12) {
                canvas
                ScrollView { panel }.frame(width: 280).padding(12).glass()
            }
            #else
            canvas
            ScrollView { panel }.frame(maxHeight: studio.graphSelection == nil ? 56 : 190)
            #endif
        }
        .foregroundStyle(TLColor.text)
        .padding(16)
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
        project = host.snapshot.projects.first { StudioDoc.slug($0.name) == StudioDoc.slug(wanted) }?.name ?? wanted
        studio.mapProject = nil
    }

    private var canvas: some View {
        GraphCanvas(studio: studio, host: host, project: project, kinds: hidden, layered: layered, reorganize: reorganize)
            .glass()
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu(project ?? "Todos os projetos") {
                    Button("Todos os projetos") { project = nil }
                    ForEach(host.snapshot.projects) { p in Button(p.name) { project = p.name } }
                }
                .fixedSize()
                ForEach([GraphNode.Kind.doc, .knowledge, .skill, .task, .project], id: \.self) { kind in
                    PillToggle(kind.title, isOn: Binding(get: { !hidden.contains(kind) },
                                                         set: { on in if on { hidden.remove(kind) } else { hidden.insert(kind) } }))
                }
                PillToggle("Camadas", isOn: $layered)
                Button("Reorganizar") { studio.pinned = []; reorganize += 1 }.buttonStyle(AeliraButtonStyle())
            }
            .padding(.vertical, 2)
            .padding(.trailing, 36)
        }
        // o que passa da borda esmaece, em vez de parecer cortado
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.9),
                                     .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
    }

    private func subject(_ id: String) -> (title: String, project: String?, linked: [String])? {
        if let doc = studio.doc(id) { return (doc.title, doc.project, Markdown.links(doc.body) + doc.uses.map(\.title)) }
        if let task = host.snapshot.tasks.first(where: { StudioGraph.taskID($0.id) == id }) {
            let owner = host.snapshot.project(task.projectID)?.name
            return (task.title, owner, studio.docs.filter { d in
                Markdown.taskLinks(d.body).contains { $0.slug == task.externalRef }
            }.map(\.title))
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
                    Button("Enviar ao agente") { sending = true }.buttonStyle(AeliraButtonStyle(filled: true))
                }
            } else {
                Text("Toque num item do mapa para ver o que o agente receberia.").foregroundStyle(TLColor.muted)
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
        let all = ProjectPulse.all(projects: host.snapshot.projects, tasks: host.snapshot.tasks,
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
                        Text("\(p.open) abertas · \(p.done) feitas · \(p.blocked) travadas · \(p.documents) notas")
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
