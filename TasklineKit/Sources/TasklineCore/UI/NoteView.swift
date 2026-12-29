#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Lentes do mesmo conteúdo.
public enum Lens: String, CaseIterable, Sendable {
    case note = "Nota", table = "Tabela", board = "Board", graph = "Grafo"
}

public struct NoteView<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let trailing: CGFloat
    @State private var lens = Lens.note
    @State private var editing = false
    @State private var draft = ""
    @State private var connections = false
    @State private var sending = false
    @State private var history = false
    private let id: String

    public init(studio: StudioModel, host: Host, id: String, trailing: CGFloat = 0) {
        self.studio = studio
        self.host = host
        self.id = id
        self.trailing = trailing
    }

    public var body: some View {
        if let doc = studio.doc(id) {
            content(doc)
        } else {
            Text("Documento não encontrado.").foregroundStyle(TLColor.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func content(_ doc: StudioDoc) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(doc)
                    ForEach(studio.proposals.filter { $0.target == doc.id }) { proposal in
                        ReviewView(studio: studio, proposal: proposal).id(proposal.id)
                    }
                    if doc.folder == .outputs { OutputActions(studio: studio, doc: doc) }
                    PillSegments("Lente", selection: $lens, options: Lens.allCases) { $0.rawValue }
                    lensBody(doc)
                    #if os(iOS)
                    if connections { ConnectionsList(studio: studio, host: host, id: doc.id) }
                    #endif
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(20)
                .padding(.trailing, trailing)
                .frame(maxWidth: .infinity)
                #if os(iOS)
                .padding(.bottom, 24)
                #endif
            }
            #if os(macOS)
            if connections {
                ScrollView { ConnectionsList(studio: studio, host: host, id: doc.id).padding(12) }
                    .frame(width: 250)
                    .glass(0)
            }
            #endif
        }
        .foregroundStyle(TLColor.text)
        .sheet(isPresented: $sending) {
            SendSheet(studio: studio, subject: doc.id, title: doc.title, project: doc.project, linked: Markdown.links(doc.body))
        }
        .sheet(isPresented: $history) { HistorySheet(studio: studio, path: doc.id) }
        .onDisappear { commit() }
    }

    private func header(_ doc: StudioDoc) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(doc.title).font(.largeTitle.weight(.heavy)).textSelection(.enabled)
            HStack(spacing: 8) {
                Button {
                    if editing { commit() } else { draft = doc.body; lens = .note }
                    editing.toggle()
                } label: { Label(editing ? "Pronto" : "Editar", systemImage: editing ? "checkmark" : "pencil") }
                    .buttonStyle(AeliraButtonStyle(filled: editing))
                Button { connections.toggle() } label: { Image(systemName: "point.3.connected.trianglepath.dotted") }
                    .buttonStyle(AeliraButtonStyle())
                    .accessibilityLabel("Conexões")
                Button { history = true } label: { Image(systemName: "clock.arrow.circlepath") }
                    .buttonStyle(AeliraButtonStyle())
                    .accessibilityLabel("Versões anteriores")
                Button { sending = true } label: { Image(systemName: "paperplane") }
                    .buttonStyle(AeliraButtonStyle())
                    .accessibilityLabel("Enviar ao agente")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Button { studio.showProperties.toggle() } label: { chips(doc) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(studio.showProperties ? "Fechar propriedades" : "Abrir propriedades")
            }
            if studio.showProperties { PropertiesEditor(studio: studio, doc: doc).id(doc.id) }
        }
    }

    private func chips(_ doc: StudioDoc) -> some View {
        HStack(spacing: 6) {
            Chip(doc.kind.title, symbol: doc.kind.symbol)
            if doc.isPrivate { Chip("Privado", symbol: "lock") }
            if let scope = doc.scope.first { Chip(scope) }
            if let review = doc.review { Chip("rever em \(review.value)") }
            ForEach(doc.tags.prefix(2), id: \.self) { Chip("#" + $0) }
            Image(systemName: studio.showProperties ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(TLColor.muted)
        }
    }

    @ViewBuilder private func lensBody(_ doc: StudioDoc) -> some View {
        switch lens {
        case .note:
            if editing {
                editor
            } else {
                MarkdownBody(studio: studio, host: host, doc: doc)
            }
        case .table:
            DocTable(studio: studio, docs: studio.docs.filter { $0.folder == doc.folder })
        case .board:
            TaskBoard(host: host, tasks: boardTasks(doc))
        case .graph:
            GraphCanvas(studio: studio, host: host, focus: doc.id).frame(height: 420).glass()
        }
    }

    private func boardTasks(_ doc: StudioDoc) -> [TaskItem] {
        let refs = Set(Markdown.taskLinks(doc.body).map(\.slug))
        let project = host.snapshot.projects.first { p in doc.project.map(StudioDoc.slug) == StudioDoc.slug(p.name) }
        return host.snapshot.liveTasks.filter { task in
            task.externalRef.map(refs.contains) == true || (project != nil && task.projectID == project?.id)
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            #if os(macOS)
            HStack(spacing: 6) {
                Text("Marca-texto:").font(.caption).foregroundStyle(TLColor.muted)
                ForEach(Highlight.allCases, id: \.self) { kind in
                    Button(kind.title) { wrapSelection(kind) }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(TLColor.highlight(kind), in: Capsule())
                }
                Button("") { wrapSelection(.focus) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                    .opacity(0)
                    .frame(width: 0)
                    .accessibilityHidden(true)
            }
            #endif
            TextEditor(text: $draft)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 420)
                .glass(12)
        }
    }

    #if os(macOS)
    /// Envolve o trecho selecionado no editor com o marca-texto.
    private func wrapSelection(_ kind: Highlight) {
        guard let view = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
        let range = view.selectedRange()
        guard range.length > 0 else { return }
        let text = (view.string as NSString).substring(with: range)
        view.insertText("=={\(kind.rawValue)}\(text)==", replacementRange: range)
    }
    #endif

    private func commit() {
        guard editing, var doc = studio.doc(id), doc.body != draft else { return }
        doc.body = draft
        doc.meta["updated"] = .text(host.today.value)
        studio.save(doc)
    }
}

/// O texto em modo leitura: itens marcáveis, tarefas, código, diagrama, desenho e tabela.
public struct MarkdownBody<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let doc: StudioDoc

    public init(studio: StudioModel, host: Host, doc: StudioDoc) {
        self.studio = studio
        self.host = host
        self.doc = doc
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Markdown.blocks(doc.body)) { view($0) }
        }
    }

    @ViewBuilder private func view(_ block: Markdown.Block) -> some View {
        switch block.kind {
        case .heading(let level):
            // o título já está no topo
            if level > 1 || block.text != doc.title {
                line(block).font(level < 3 ? .title2.weight(.bold) : .headline).padding(.top, 6)
            }
        case .paragraph:
            line(block)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•")
                line(block)
            }
        case .quote:
            line(block)
                .foregroundStyle(TLColor.muted)
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Capsule().fill(TLColor.accent).frame(width: 3) }
        case .check(let done):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                checkButton(block, done: done)
                line(block).strikethrough(done)
                Spacer(minLength: 4)
                Button("Virar tarefa") { studio.promote(doc, line: block.id, host: host) }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TLColor.accentText)
            }
        case .task(let slug, let done):
            let task = studio.task(slug: slug, host: host)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                checkButton(block, done: task.map { $0.status == .done } ?? done)
                Button { if let task { host.showTask(task.id) } } label: {
                    Text(task?.title ?? block.text).strikethrough(task?.status == .done)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
                Chip(task == nil ? "Tarefa de exemplo" : task?.status == .done ? "Feito" : "Tarefa", symbol: "link")
            }
        case .code(let language):
            if language == "mermaid" {
                MermaidView(source: block.text)
            } else {
                ScrollView(.horizontal) {
                    Text(block.text).font(.system(.callout, design: .monospaced)).textSelection(.enabled).padding(12)
                }
                .glass(10)
            }
        case .drawing(let path):
            DrawingView(studio: studio, path: path)
        case .table(let rows):
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    ForEach(rows.indices, id: \.self) { r in
                        GridRow {
                            ForEach(rows[r].indices, id: \.self) { c in
                                Text(rows[r][c]).font(r == 0 ? .callout.weight(.bold) : .callout)
                            }
                        }
                    }
                }
                .padding(12)
            }
            .glass(10)
        case .divider:
            Divider()
        }
    }

    private func checkButton(_ block: Markdown.Block, done: Bool) -> some View {
        Button { studio.toggle(doc, block: block, host: host) } label: {
            Image(systemName: done ? "checkmark.square.fill" : "square").foregroundStyle(done ? TLColor.ok : TLColor.muted)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(done ? "Desmarcar \(block.text)" : "Marcar \(block.text)")
    }

    private func line(_ block: Markdown.Block) -> some View {
        Text(attributed(block.text))
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                if url.scheme == "aelira", let name = url.host(percentEncoded: false), let target = studio.doc(titled: name) {
                    studio.open(target.id)
                }
                return .handled
            })
            .contextMenu {
                ForEach(Highlight.allCases, id: \.self) { kind in
                    Button("Marcar linha: \(kind.title)") { mark(block, kind) }
                }
                Button("Tirar marca-texto") { mark(block, nil) }
            }
    }

    private func mark(_ block: Markdown.Block, _ kind: Highlight?) {
        let plain = Markdown.segments(block.text).map(\.text).joined()
        let marked = Markdown.segments(block.text).first { $0.highlight != nil }?.text
        var changed = doc
        changed.body = Markdown.highlight(doc.body, line: block.id, text: marked ?? plain, kind: kind)
        studio.save(changed)
    }

    private func attributed(_ text: String) -> AttributedString {
        var out = AttributedString()
        for segment in Markdown.segments(text) {
            var part = (try? AttributedString(markdown: segment.text,
                                              options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(segment.text)
            // links de fora do app só por https
            for run in part.runs where run.link != nil && run.link?.scheme != "https" { part[run.range].link = nil }
            if let kind = segment.highlight { part.backgroundColor = TLColor.highlight(kind) }
            if let link = segment.link {
                let encoded = link.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                part.link = URL(string: "aelira://" + encoded)
                part.foregroundColor = TLColor.accentText
            }
            out += part
        }
        return out
    }
}

/// Mermaid simples: setas `A --> B` viram passos; o código fica disponível.
struct MermaidView: View {
    let source: String
    @State private var raw = false

    private var arrows: [(String, String)] {
        source.components(separatedBy: "\n").compactMap { line in
            let parts = line.components(separatedBy: "-->")
            guard parts.count == 2 else { return nil }
            func label(_ s: String) -> String {
                let t = s.trimmingCharacters(in: .whitespaces)
                if let a = t.firstIndex(of: "["), let b = t.lastIndex(of: "]"), a < b { return String(t[t.index(after: a)..<b]) }
                return t
            }
            return (label(parts[0]), label(parts[1]))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if raw || arrows.isEmpty {
                Text(source).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            } else {
                ForEach(arrows.indices, id: \.self) { i in
                    HStack(spacing: 8) {
                        Chip(arrows[i].0, color: TLColor.text)
                        Image(systemName: "arrow.right").foregroundStyle(TLColor.accentText)
                        Chip(arrows[i].1, color: TLColor.text)
                    }
                }
            }
            Button(raw ? "Ver diagrama" : "Ver código") { raw.toggle() }
                .buttonStyle(.plain).font(.caption).foregroundStyle(TLColor.accentText)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(10)
    }
}

/// Desenho guardado ao lado da nota: lê sempre, edita o arquivo só quando pedir.
struct DrawingView: View {
    @ObservedObject var studio: StudioModel
    let path: String
    @State private var editing = false
    @State private var draft = ""
    @State private var version = 0

    var body: some View {
        let source = studio.vault.asset(path)
        VStack(alignment: .leading, spacing: 6) {
            if let source, editing {
                TextEditor(text: $draft).font(.system(.caption, design: .monospaced)).frame(height: 180)
                    .onAppear { draft = source }
            } else if let source, path.hasSuffix(".svg") {
                SVGView(svg: source).frame(height: 160).clipShape(RoundedRectangle(cornerRadius: 8)).id(version)
            } else if let source, path.hasSuffix(".excalidraw") {
                ExcalidrawView(json: source).frame(height: 220).id(version)
            } else {
                Text("Desenho não encontrado: \(path)").foregroundStyle(TLColor.muted)
            }
            if source != nil {
                Button(editing ? "Salvar desenho" : "Editar arquivo do desenho") {
                    if editing {
                        try? studio.vault.write(path, draft)
                        version += 1
                    }
                    editing.toggle()
                }
                .buttonStyle(.plain).font(.caption).foregroundStyle(TLColor.accentText)
            }
        }
        .padding(10)
        .glass(10)
    }
}

/// Leitura leve de `.excalidraw`: retângulos, elipses, linhas, setas e textos.
struct ExcalidrawView: View {
    private struct File: Decodable { var elements: [Element] }
    private struct Element: Decodable {
        var type: String
        var x: Double
        var y: Double
        var width: Double?
        var height: Double?
        var text: String?
        var points: [[Double]]?
        var isDeleted: Bool?
    }

    let json: String

    var body: some View {
        let elements = ((try? JSONDecoder().decode(File.self, from: Data(json.utf8)))?.elements ?? [])
            .filter { $0.isDeleted != true }
        Canvas { context, size in
            guard !elements.isEmpty else { return }
            let minX = elements.map(\.x).min() ?? 0, minY = elements.map(\.y).min() ?? 0
            let maxX = elements.map { $0.x + ($0.width ?? 0) }.max() ?? 1, maxY = elements.map { $0.y + ($0.height ?? 0) }.max() ?? 1
            let scale = min(1, min(size.width / max(maxX - minX, 1), size.height / max(maxY - minY, 1)))
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -minX, y: -minY)
            for e in elements {
                let rect = CGRect(x: e.x, y: e.y, width: e.width ?? 0, height: e.height ?? 0)
                var path = Path()
                switch e.type {
                case "rectangle": path.addRoundedRect(in: rect, cornerSize: CGSize(width: 8, height: 8))
                case "ellipse": path.addEllipse(in: rect)
                case "diamond":
                    path.addLines([CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.midY),
                                   CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.midY)])
                    path.closeSubpath()
                case "line", "arrow", "freedraw":
                    path.addLines((e.points ?? []).filter { $0.count == 2 }.map { CGPoint(x: e.x + $0[0], y: e.y + $0[1]) })
                case "text":
                    context.draw(Text(e.text ?? "").font(.callout), at: CGPoint(x: e.x, y: e.y), anchor: .topLeading)
                default: break
                }
                context.stroke(path, with: .color(TLColor.text), lineWidth: 1.5)
            }
        }
        .accessibilityLabel("Desenho: " + elements.compactMap(\.text).joined(separator: ", "))
    }
}
#endif
