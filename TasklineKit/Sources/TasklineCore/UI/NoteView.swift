#if canImport(SwiftUI)
import SwiftUI

/// Lentes do mesmo conteúdo.
public enum Lens: String, CaseIterable, Sendable {
    case note = "Nota", table = "Tabela", board = "Board", graph = "Grafo"
}

public struct NoteView<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let trailing: CGFloat
    @State private var lens = Lens.note
    /// Texto na tela (sem o "# Título" repetido do começo).
    @State private var draft = ""
    /// Último corpo conhecido no arquivo.
    @State private var saved = ""
    @State private var prefix = ""
    @State private var title = ""
    @State private var cursorLine: Int?
    @State private var raw = false
    @State private var connections = false
    @State private var sending = false
    @State private var history = false
    @FocusState private var titleFocused: Bool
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
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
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
        .onAppear { load(doc) }
        .onChange(of: doc.body) { _, body in
            // mudou por fora (tarefa, versão antiga, proposta aceita)
            if body != saved { load(doc) }
        }
        .onChange(of: doc.title) { _, value in title = value }
        .task(id: draft) {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if !Task.isCancelled { flush() }
        }
        .onDisappear {
            flush()
            commitTitle()
        }
    }

    private func load(_ doc: StudioDoc) {
        title = doc.title
        saved = doc.body
        let heading = "# \(doc.title)\n"
        if doc.body.hasPrefix(heading) {
            var rest = doc.body.dropFirst(heading.count)
            var head = heading
            while rest.first == "\n" { head.append("\n"); rest = rest.dropFirst() }
            prefix = head
            draft = String(rest)
        } else {
            prefix = ""
            draft = doc.body
        }
    }

    /// Salva sozinho no `.md`.
    private func flush() {
        guard var doc = studio.doc(id), !saved.isEmpty || !draft.isEmpty else { return }
        let body = prefix + draft
        guard body != saved else { return }
        saved = body
        doc.body = body
        doc.meta["updated"] = .text(host.today.value)
        studio.save(doc)
    }

    private func commitTitle() {
        let wanted = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let doc = studio.doc(id), !wanted.isEmpty, wanted != doc.title else { return }
        flush()
        studio.rename(id, to: wanted)
    }

    private func header(_ doc: StudioDoc) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField("Título da nota", text: $title, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.largeTitle.weight(.heavy))
                    .focused($titleFocused)
                    .onSubmit { commitTitle() }
                    // o título quebra em linhas; Enter confirma em vez de abrir linha
                    .onChange(of: title) { _, value in
                        guard value.contains("\n") else { return }
                        title = value.replacingOccurrences(of: "\n", with: "")
                        titleFocused = false
                    }
                    .onChange(of: titleFocused) { _, focused in if !focused { commitTitle() } }
                    .accessibilityLabel("Título da nota")
                Button { connections.toggle() } label: { Image(systemName: "point.3.connected.trianglepath.dotted") }
                    .buttonStyle(AeliraButtonStyle())
                    .accessibilityLabel("Conexões")
                Menu {
                    Button(raw ? "Ver formatado" : "Ver Markdown cru") { raw.toggle(); lens = .note }
                    Button("Versões anteriores") { flush(); history = true }
                    Button("Enviar ao agente…") { flush(); sending = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .buttonStyle(AeliraButtonStyle())
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Mais opções da nota")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Button { studio.showProperties.toggle() } label: { chips(doc) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(studio.showProperties ? "Fechar propriedades" : "Abrir propriedades")
            }
            if studio.showProperties { PropertiesEditor(studio: studio, doc: doc, flush: flush).id(doc.id) }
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
            writing(doc)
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

    /// Número, no arquivo, da linha que está no editor.
    private func bodyLine(_ line: Int) -> Int { line + prefix.filter { $0 == "\n" }.count }

    @ViewBuilder private func writing(_ doc: StudioDoc) -> some View {
        if raw {
            TextEditor(text: $draft)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 420)
                .glass(12)
        } else {
            promoteBar
            LiveEditor(text: $draft, actions: LiveEditorActions(
                link: { name in
                    flush()
                    if let target = studio.doc(titled: name) { studio.open(target.id) }
                },
                box: { line in toggle(line) },
                cursor: { line in if cursorLine != line { DispatchQueue.main.async { cursorLine = line } } }))
            if draft.isEmpty {
                Text("Escreva aqui. Use # para título, - para lista e - [ ] para itens.")
                    .font(.callout).foregroundStyle(TLColor.faint)
            }
            MarkdownBody(studio: studio, host: host, doc: doc, previewsOnly: true)
        }
    }

    /// Aparece quando o cursor está num item que ainda não é tarefa.
    @ViewBuilder private var promoteBar: some View {
        if let line = cursorLine, let block = Markdown.blocks(prefix + draft).first(where: { $0.id == bodyLine(line) }),
           case .check = block.kind, !block.text.isEmpty {
            HStack {
                Spacer()
                Button {
                    flush()
                    if let doc = studio.doc(id) { studio.promote(doc, line: block.id, host: host) }
                } label: { Label("Virar tarefa", systemImage: "arrow.up.forward.square") }
                    .buttonStyle(AeliraButtonStyle())
            }
        }
    }

    private func toggle(_ line: Int) {
        flush()
        guard let doc = studio.doc(id),
              let block = Markdown.blocks(doc.body).first(where: { $0.id == bodyLine(line) }) else { return }
        studio.toggle(doc, block: block, host: host)
    }
}

/// O texto em modo leitura: itens marcáveis, tarefas, código, diagrama, desenho e tabela.
public struct MarkdownBody<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let doc: StudioDoc
    private let previewsOnly: Bool

    /// `previewsOnly`: só o que o editor não desenha (diagrama, desenho, tabela e tarefas ligadas).
    public init(studio: StudioModel, host: Host, doc: StudioDoc, previewsOnly: Bool = false) {
        self.studio = studio
        self.host = host
        self.doc = doc
        self.previewsOnly = previewsOnly
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Markdown.blocks(doc.body).filter { !previewsOnly || isPreview($0) }) { view($0) }
        }
    }

    private func isPreview(_ block: Markdown.Block) -> Bool {
        switch block.kind {
        case .code(let language): return language == "mermaid"
        case .drawing, .table, .task: return true
        default: return false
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
