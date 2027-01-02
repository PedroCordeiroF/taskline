#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

public struct NoteView<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let trailing: CGFloat
    /// Texto na tela (sem o "# Título" repetido do começo).
    @State private var draft = ""
    /// Último corpo conhecido no arquivo.
    @State private var saved = ""
    @State private var prefix = ""
    @State private var title = ""
    @State private var cursorLine: Int?
    /// A linha onde o cursor entrou já era um item escrito: não é "linha nova".
    @State private var cursorEnteredOld = false
    /// Imagem cuja linha está revelada para editar.
    @State private var revealedImage: Int?
    @FocusState private var imageFocused: Bool
    /// Linhas de uma nota privada esperando o "sim" para virar tarefa.
    @State private var privateLines: [Int]?
    @AppStorage("tasks.autoCheckbox") private var autoTasks = false
    /// Linha da tabela que está aberta como texto.
    @State private var editingTable: Int?
    @State private var raw = false
    @State private var connections = false
    /// No Mac a trilha abre sozinha em janela larga; o botão manda (M13).
    @State private var wide = false
    /// Largura da área da nota, sem o painel de Conexões: a tabela pode usá-la toda.
    @State private var pane: CGFloat = 0
    @State private var noteScroll: ScrollViewProxy?
    @AppStorage("note.rail") private var rail = true
    /// Padrão de todas as notas; cada nota pode ter o seu em `width:`.
    @AppStorage("note.fullWidth") private var fullByDefault = false
    #if os(macOS)
    @AppStorage(VimState.key) private var vim = false
    #endif
    /// Imagens desta nota compartilhada que estão (ou ficaram) em `human/assets/`.
    @State private var privateImages: [PrivateImage] = []
    @State private var smokeSheet = false
    @State private var bannerDismissed: Set<String> = []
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
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(doc)
                    ForEach(studio.proposals.filter { $0.target == doc.id }) { proposal in
                        ReviewView(studio: studio, proposal: proposal).id(proposal.id)
                    }
                    if doc.folder == .outputs { OutputActions(studio: studio, doc: doc) }
                    imageBanner(doc)
                    writing(doc)
                    #if os(iOS)
                    Hairline()
                    ConnectionsList(studio: studio, host: host, id: doc.id)
                    #endif
                }
                .frame(maxWidth: full(doc) ? .infinity : 760, alignment: .leading)
                .padding(.vertical, 20)
                .padding(.horizontal, full(doc) ? fullMargin : 20)
                // folga no fim, para a última linha não colar na borda
                .padding(.bottom, 48)
                .padding(.trailing, trailing)
                .frame(maxWidth: .infinity)
                #if os(iOS)
                .padding(.bottom, 24)
                #endif
                .background(ScrollMemory(note: doc.id))
            }
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .onAppear { noteScroll = proxy }
            }
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear { pane = geo.size.width }
                    .onChange(of: geo.size.width) { _, width in pane = width }
            })
            #if os(macOS)
            if connections || (wide && rail) {
                ScrollView {
                    VStack(alignment: .trailing, spacing: 4) {
                        Button { rail = false; connections = false } label: {
                            Label("Recolher", systemImage: "sidebar.right").font(.caption)
                        }
                        .buttonStyle(AeliraButtonStyle(.quiet))
                        ConnectionsList(studio: studio, host: host, id: doc.id)
                    }
                    .padding(12)
                }
                    .frame(width: 260)
                    .glass(0)
            }
            #endif
        }
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if studio.tabs.ids.count > 1 { NoteTabsMenu(studio: studio, showTask: { host.showTask($0) }) }
            }
        }
        #else
        .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) { if vim { VimIndicator() } }
        #endif
        #if os(macOS)
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { wide = geo.size.width >= 860 }
                .onChange(of: geo.size.width) { _, width in wide = width >= 860 }
        })
        #endif
        .foregroundStyle(TLColor.text)
        .sheet(isPresented: $sending) {
            SendSheet(studio: studio, subject: doc.id, title: doc.title, project: doc.project, linked: Markdown.links(doc.body))
        }
        .sheet(isPresented: $history) { HistorySheet(studio: studio, path: doc.id) }
        .sheet(item: Binding(get: { studio.linkWarning.flatMap { $0.note == doc.id ? $0 : nil } },
                             set: { studio.linkWarning = $0 })) { pending in
            LinkWarningView(title: pending.title,
                            proceed: {
                                studio.linkWarning = nil
                                pending.insert()
                            },
                            cancel: { studio.linkWarning = nil })
        }
        .alert("Criar tarefa a partir de nota privada?",
               isPresented: Binding(get: { privateLines != nil }, set: { if !$0 { privateLines = nil } })) {
            Button("Criar tarefa") { if let lines = privateLines { promote(lines) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("A tarefa é compartilhada: os agentes passam a ver o texto dela.")
        }
        .onChange(of: cursorLine) { old, new in
            if let old { autoPromote(line: old) }
            cursorEnteredOld = !(new.flatMap { LineTasks.check(draft, line: $0) } ?? "").isEmpty
        }
        .onAppear {
            load(doc)
            lookForImages(doc)
            if SmokeHarness.string("smokeSheet") != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    smokeSheet = true
                    SmokeHarness.markReady(after: 0.9)
                }
            }
        }
        .sheet(isPresented: $smokeSheet) {
            if SmokeHarness.string("smokeSheet") == "expose", let doc = studio.doc(id) {
                ExposeImagesSheet(studio: studio, note: doc,
                                  images: studio.vault.privateImages(of: id, movingTo: "projects/kuroe"),
                                  confirm: {}, skip: {}, cancel: {})
            } else {
                PrintCaptureSheet(studio: studio, host: host, image: SmokeSample.png)
            }
        }
        .onChange(of: doc) { _, value in lookForImages(value) }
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

    #if os(macOS)
    private var fullMargin: CGFloat { 32 }
    #else
    private var fullMargin: CGFloat { 16 }
    #endif

    private func full(_ doc: StudioDoc) -> Bool {
        doc.meta.text("width").map { $0 == "full" } ?? fullByDefault
    }

    private func setWidth(_ value: String?) {
        flush()
        guard var doc = studio.doc(id) else { return }
        doc.meta["width"] = value.map { .text($0) }
        studio.save(doc)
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
            #if os(macOS)
            Breadcrumb(studio: studio, path: doc.directory, includesLast: true)
            #endif
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField("Título da nota", text: $title, axis: .vertical)
                    .textFieldStyle(.plain)
                    .modifier(NoteTitleFont())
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
                // no iPhone as ligações ficam sempre no fim da nota: não precisa de botão
                #if os(macOS)
                Button {
                    if wide { rail = !(connections || rail); connections = false } else { connections.toggle() }
                } label: { Image(systemName: "point.3.connected.trianglepath.dotted") }
                    .buttonStyle(AeliraButtonStyle())
                    .accessibilityLabel("Conexões")
                #endif
                KMenu("Mais opções da nota") {
                    var items: [KItem] = [KItem(raw ? "Ver formatado" : "Ver Markdown cru", id: "raw") { raw.toggle() },
                     KItem("Largura total nesta nota", id: "width", checked: full(doc)) {
                         setWidth(full(doc) ? "center" : "full")
                     },
                     KItem("Largura total em todas as notas", id: "widthAll", checked: fullByDefault) {
                         fullByDefault.toggle()
                         setWidth(nil)
                     },
                     KItem("Colar imagem") { pasteImage() },
                     KItem("Colar CSV/TSV como tabela") { pasteTable() },
                     KItem("Inserir tabela de tarefas") { insert("/tabela") },
                     KItem("Inserir board de tarefas") { insert("/board") },
                     KItem("Versões anteriores") { flush(); history = true }
                    ]
                    if !doc.isPrivate { items.append(KItem("Enviar ao agente…") { flush(); sending = true }) }
                    return items
                } label: {
                    Image(systemName: "ellipsis").frame(width: KMetrics.control, height: KMetrics.control)
                        .background(TLColor.card2, in: Circle())
                        .overlay(Circle().strokeBorder(TLColor.edge))
                }
                .fixedSize()
            }
            Button { studio.showProperties.toggle() } label: { chips(doc) }
                .buttonStyle(.plain)
                .accessibilityLabel(studio.showProperties ? "Fechar propriedades" : "Abrir propriedades")
            if studio.showProperties { PropertiesEditor(studio: studio, doc: doc, flush: flush).id(doc.id) }
        }
    }

    private func chips(_ doc: StudioDoc) -> some View {
        // quebra de linha: nenhuma pílula fica cortada na borda
        TLChipFlow(spacing: 6) {
            Chip(doc.kind.title, symbol: doc.kind.symbol)
            if doc.isPrivate { Chip("Privado", symbol: "lock") }
            if let scope = doc.scope.first { Chip(scope) }
            if let review = doc.review { Chip("rever em \(review.date(minute: 720).formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "pt_BR"))))") }
            ForEach(doc.tags.prefix(2), id: \.self) { tag in
                TagPill("#" + tag, color: studio.colors.color("tags", tag))
            }
            Image(systemName: studio.showProperties ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(TLColor.muted)
        }
    }

    private func lookForImages(_ doc: StudioDoc) {
        // no Demo nunca se oferece nada de `human/`
        privateImages = host.isDemo || doc.isPrivate ? [] : studio.vault.privateImages(of: doc.id)
    }

    @ViewBuilder private func imageBanner(_ doc: StudioDoc) -> some View {
        if SmokeHarness.bool("smokeBanner") {
            LeftBehindBanner(images: [SmokeSample.png, SmokeSample.png], count: 2, later: {}, copy: {})
        } else if !privateImages.isEmpty, !host.isDemo, !doc.isPrivate, !bannerDismissed.contains(doc.id) {
            LeftBehindBanner(images: privateImages.prefix(2).compactMap { studio.vault.image($0.file, from: doc.id) },
                             count: privateImages.count,
                             later: { bannerDismissed.insert(doc.id) },
                             copy: {
                                 flush()
                                 studio.bringImages(id)
                                 if let fresh = studio.doc(id) { lookForImages(fresh) }
                             })
        }
    }

    /// Bloco sob demanda no fim da nota.
    private func insert(_ block: String) {
        let end = draft.hasSuffix("\n\n") || draft.isEmpty ? "" : draft.hasSuffix("\n") ? "\n" : "\n\n"
        draft += end + block + "\n"
        flush()
    }

    /// Número, no arquivo, da linha que está no editor.
    private func bodyLine(_ line: Int) -> Int { line + prefix.filter { $0 == "\n" }.count }

    /// No iPhone a folga do editor somada ao espaçamento deixava um vão antes de "Ligações".
    private func lastGap(_ text: String) -> CGFloat {
        #if os(iOS)
        // texto que acaba em quebra de linha já mostra uma linha vazia embaixo
        return text.hasSuffix("\n") ? -52 : -30
        #else
        return 0
        #endif
    }

    private func editorHeight(_ index: Int, of count: Int) -> CGFloat {
        #if os(iOS)
        // no iPhone o editor tem a altura do texto: "Ligações" vem logo depois, sem vão
        return count == 1 ? (draft.isEmpty ? 120 : 44) : index == count - 1 ? 44 : 24
        #else
        return count == 1 ? 320 : index == count - 1 ? 120 : 24
        #endif
    }

    @ViewBuilder private func writing(_ doc: StudioDoc) -> some View {
        if raw {
            TextEditor(text: $draft)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 420)
                .glass()
        } else {
            let parts = NoteParts.split(draft)
            ForEach(parts.indices, id: \.self) { index in
                let part = parts[index]
                if part.isMedia, part.text.trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    tableBlock(doc, index: index, part: part)
                } else if part.isMedia {
                    if case .image? = Markdown.blocks(part.text).first?.kind {
                        imageBlock(doc, index: index, part: part)
                    } else {
                        media(doc, part.text)
                    }
                } else {
                    NoteEditor(text: partText(index), minHeight: editorHeight(index, of: parts.count),
                               actions: editorActions(line: part.line))
                        // o editor já traz folga; colado numa imagem sobram só 8 pt
                        .padding(.top, index == 0 ? 0 : isImage(parts, index - 1) ? -12 : -8)
                        .padding(.bottom, index + 1 == parts.count ? lastGap(NoteParts.trimmed(parts, index).text)
                                 : isImage(parts, index + 1) ? -36 : -18)
                }
            }
            if draft.isEmpty {
                Text("Escreva aqui. Digite / para títulos, listas, tabelas e mais.")
                    .font(.callout).foregroundStyle(TLColor.faint)
            }
            LinkedTasks(studio: studio, host: host, doc: doc)
        }
    }

    private func isImage(_ parts: [NoteParts.Part], _ index: Int) -> Bool {
        guard parts.indices.contains(index), parts[index].isMedia,
              case .image? = Markdown.blocks(parts[index].text).first?.kind else { return false }
        return true
    }

    /// A linha vazia que separa o texto de uma imagem fica no arquivo, mas não ocupa a tela.
    private func partText(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                let parts = NoteParts.split(draft)
                guard parts.indices.contains(index) else { return "" }
                return NoteParts.trimmed(parts, index).text
            },
            set: { value in
                var parts = NoteParts.split(draft)
                guard parts.indices.contains(index) else { return }
                let blank = NoteParts.trimmed(parts, index)
                parts[index].text = blank.before + value + blank.after
                draft = NoteParts.join(parts)
            })
    }

    /// Imagem no lugar; tocar nela revela `![](assets/…)` para editar.
    @ViewBuilder private func imageBlock(_ doc: StudioDoc, index: Int, part: NoteParts.Part) -> some View {
        let open = revealedImage == part.line
        VStack(alignment: .leading, spacing: 4) {
            if open {
                TextField("![](assets/imagem.png)", text: sourceLine(index))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(TLColor.muted)
                    .focused($imageFocused)
                    .onSubmit { imageFocused = false }
                    .onAppear { imageFocused = true }
                    .onChange(of: imageFocused) { _, focused in if !focused { revealedImage = nil } }
                    .accessibilityLabel("Linha da imagem")
            }
            media(doc, part.text)
                .overlay {
                    if open { RoundedRectangle(cornerRadius: 12).strokeBorder(TLColor.accent, lineWidth: 2).padding(-3) }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    cursorLine = nil
                    revealedImage = part.line
                }
        }
    }

    private func sourceLine(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                let parts = NoteParts.split(draft)
                return parts.indices.contains(index) ? parts[index].text : ""
            },
            set: { value in
                var parts = NoteParts.split(draft)
                guard parts.indices.contains(index), !value.contains("\n") else { return }
                parts[index].text = value
                draft = NoteParts.join(parts)
            })
    }

    private func editorActions(line first: Int) -> LiveEditorActions {
        var actions = LiveEditorActions(
            link: { name in
                flush()
                studio.follow(name, host: host)
            },
            box: { line in toggle(first + line) },
            cursor: { line in
                let value = line.map { first + $0 }
                if cursorLine != value { DispatchQueue.main.async { cursorLine = value } }
            },
            image: { data in save(image: data) },
            save: {
                flush()
                studio.message = "Nota salva."
            })
        actions.suggest = { query, limit in studio.linkSuggestions(query, from: id, host: host, limit: limit) }
        actions.intercept = { item, insert in
            guard item.kind == .note, LinkWarning.enabled, host.github.repo != nil, !host.isDemo,
                  studio.exposesName(item.title, from: id) else { return false }
            studio.linkWarning = StudioModel.PendingLink(note: id, title: item.title, insert: insert)
            return true
        }
        actions.create = { title in studio.createNote(title, near: id, today: host.today) }
        actions.tasks = { lines in ask(lines.map { first + $0 }) }
        actions.undo = { studio.undoLastPromotion(host: host) }
        actions.typed = { studio.forgetPromotion() }
        return actions
    }

    /// Grava a imagem colada em `assets/` e devolve o link.
    private func save(image data: Data) -> String? {
        guard let prepared = NoteAssets.prepare(data),
              let link = try? studio.vault.addImage(prepared.data, ext: prepared.ext, for: id) else {
            studio.message = "Não consegui guardar a imagem."
            return nil
        }
        return link
    }

    /// Imagem da área de transferência no fim da nota, para quem prefere o menu.
    private func pasteImage() {
        #if os(macOS)
        let data = NSPasteboard.general.data(forType: .png) ?? NSPasteboard.general.data(forType: .tiff)
        #else
        let data = UIPasteboard.general.data(forPasteboardType: "public.png")
            ?? UIPasteboard.general.data(forPasteboardType: "public.jpeg") ?? UIPasteboard.general.image?.pngData()
        #endif
        guard let data else {
            studio.message = "Não há imagem copiada."
            return
        }
        if let link = save(image: data) { insert("![](\(link))") }
    }

    /// Tabela editada no lugar; o Markdown só aparece se a pessoa pedir.
    @ViewBuilder private func tableBlock(_ doc: StudioDoc, index: Int, part: NoteParts.Part) -> some View {
        if editingTable == part.line {
            VStack(alignment: .leading, spacing: 4) {
                NoteEditor(text: partText(index), minHeight: 80, actions: editorActions(line: part.line))
                Button("Voltar à tabela") { editingTable = nil }
                    .buttonStyle(.plain).font(.caption).foregroundStyle(TLColor.accentText)
            }
        } else {
            TableEditor(source: partText(index), key: tableKey(doc, part),
                        editSource: { editingTable = part.line },
                        delete: { partText(index).wrappedValue = "" },
                        pageExtra: full(doc) ? nil : max(0, Double(pane - trailing - 48 - 760) / 2),
                        reveal: { id in
                            withAnimation { noteScroll?.scrollTo(id, anchor: UnitPoint(x: 0, y: 0.15)) }
                        })
                .id(part.line)
        }
    }

    /// Preferência de largura: nota + cabeçalho, para não se perder quando o texto acima cresce.
    private func tableKey(_ doc: StudioDoc, _ part: NoteParts.Part) -> String {
        let header = part.text.components(separatedBy: "\n").first ?? ""
        return "kuroe.table.\(host.isDemo ? "demo." : "")\(doc.id)#\(header)"
    }

    private func pasteTable() {
        guard let text = TableCellField.clipboard, let rows = MarkdownTable.delimited(text, lenient: true) else {
            studio.message = "Copie uma planilha ou um CSV antes."
            return
        }
        insert(MarkdownTable(cells: rows).markdown)
    }

    /// Imagem, desenho ou diagrama no lugar em que está escrito.
    @ViewBuilder private func media(_ doc: StudioDoc, _ source: String) -> some View {
        if let block = Markdown.blocks(source).first {
            switch block.kind {
            case .image(let path, let alt):
                NoteImage(studio: studio, note: doc.id, path: path, alt: alt,
                          locate: { data in
                              guard let link = save(image: data) else { return }
                              draft = draft.replacingOccurrences(of: source, with: "![\(alt)](\(link))")
                              flush()
                          },
                          remove: {
                              draft = NoteAssets.removing(source, from: draft)
                              flush()
                          })
                    .contextMenu {
                        // o arquivo fica em `assets/`; só a linha sai da nota
                        Button("Tirar imagem da nota", role: .destructive) {
                            draft = NoteAssets.removing(source, from: draft)
                            flush()
                        }
                    }
            case .drawing(let path): DrawingView(studio: studio, path: path)
            case .code: MermaidView(source: block.text)
            default: EmptyView()
            }
        }
    }

    /// "Virar tarefa": numa nota privada pergunta antes.
    private func ask(_ lines: [Int]) {
        if studio.doc(id)?.isPrivate == true { privateLines = lines } else { promote(lines) }
    }

    private func promote(_ lines: [Int]) {
        flush()
        if let doc = studio.doc(id) { studio.promote(doc, lines: lines.map(bodyLine), host: host) }
    }

    /// "Toda checkbox vira tarefa": vale para a linha nova, na hora em que o cursor sai dela.
    /// Nota privada nunca: a tarefa é compartilhada.
    private func autoPromote(line: Int) {
        guard autoTasks, !cursorEnteredOld, studio.doc(id)?.isPrivate == false,
              !(LineTasks.check(draft, line: line) ?? "").isEmpty else { return }
        promote([line])
    }

    private func toggle(_ line: Int) {
        flush()
        guard let doc = studio.doc(id),
              let block = Markdown.blocks(doc.body).first(where: { $0.id == bodyLine(line) }) else { return }
        studio.toggle(doc, block: block, host: host)
    }
}

/// Itens que viraram tarefa e tarefas ligadas por `[[…]]`.
/// Vista à parte: só lê a nota salva, então não é refeita a cada tecla.
private struct LinkedTasks<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    @ObservedObject var host: Host
    let doc: StudioDoc
    /// Notas com "Tarefas ligadas" recolhida, neste aparelho.
    @AppStorage("taskline.note.linkedCollapsed") private var collapsedLinked = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            let others = studio.linkedTasks(doc, host: host)
            let count = others.count + Markdown.taskLinks(doc.body).count
            let collapsed = collapsedLinked.components(separatedBy: "\n").contains(doc.id)
            if count > 0 {
                Button { toggleLinked(doc.id) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: collapsed ? "chevron.right" : "chevron.down").frame(width: 12)
                        Label("Tarefas ligadas · \(count)", systemImage: "link")
                    }
                    .font(.caption.weight(.bold)).foregroundStyle(TLColor.muted)
                    #if os(iOS)
                    .frame(minHeight: 44)
                    #else
                    .frame(minHeight: 28)
                    #endif
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(collapsed ? "recolhida" : "aberta")
                .padding(.top, 6)
            }
            MarkdownBody(studio: studio, host: host, doc: doc, previewsOnly: true, showsTaskLinks: !collapsed)
            ForEach(collapsed ? [] : others) { task in
                Button {
                    studio.stayInGroup(TabTarget.task(task.id).id)
                    host.showTask(task.id)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: task.status == .done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(task.status == .done ? TLColor.ok : TLColor.muted)
                        Text(task.title).strikethrough(task.status == .done).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Chip(task.status == .done ? TaskStatus.done.title : "Tarefa", symbol: "link")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func toggleLinked(_ note: String) {
        var closed = collapsedLinked.components(separatedBy: "\n").filter { !$0.isEmpty }
        if let index = closed.firstIndex(of: note) { closed.remove(at: index) } else { closed.append(note) }
        collapsedLinked = closed.joined(separator: "\n")
    }
}

#if os(macOS)
/// `NORMAL` ou `INSERT`. Tocar troca de modo (só no Mac).
struct VimIndicator: View {
    var themed = Themed()
    @ObservedObject private var vim = VimState.shared

    var body: some View {
        Button { vim.engine.toggleMode() } label: {
            Text(vim.engine.indicator)
                .font(.caption2.monospaced().weight(.bold))
                .foregroundStyle(vim.engine.mode == .normal ? TLColor.accentText : TLColor.muted)
                .padding(.horizontal, 8)
                .frame(minHeight: 24)
                .background(TLColor.card, in: Capsule())
                .overlay(Capsule().strokeBorder(TLColor.edge))
        }
        .buttonStyle(.plain)
        .padding(8)
        .accessibilityLabel("Modo Vim: \(vim.engine.indicator). Tocar para trocar.")
    }
}
#endif

/// O texto em modo leitura: itens marcáveis, tarefas, código, diagrama, desenho e tabela.
public struct MarkdownBody<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let doc: StudioDoc
    private let previewsOnly: Bool
    private let showsTaskLinks: Bool

    /// `previewsOnly`: só o que o editor não desenha (diagrama, desenho, tabela e tarefas ligadas).
    public init(studio: StudioModel, host: Host, doc: StudioDoc, previewsOnly: Bool = false, showsTaskLinks: Bool = true) {
        self.showsTaskLinks = showsTaskLinks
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
        case .task: return showsTaskLinks
        case .tasks: return true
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
                Button {
                if let task {
                    studio.stayInGroup(TabTarget.task(task.id).id)
                    host.showTask(task.id)
                }
            } label: {
                    Text(task?.title ?? block.text).strikethrough(task?.status == .done)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
                Chip(task == nil ? "Tarefa de exemplo" : task?.status == .done ? TaskStatus.done.title : "Tarefa", symbol: "link")
            }
        case .code(let language):
            if language == "mermaid" {
                MermaidView(source: block.text)
            } else {
                ScrollView(.horizontal) {
                    Text(block.text).font(.system(.callout, design: .monospaced)).textSelection(.enabled).padding(12)
                }
                .glass()
            }
        case .drawing(let path):
            DrawingView(studio: studio, path: path)
        case .image(let path, let alt):
            NoteImage(studio: studio, note: doc.id, path: path, alt: alt)
        case .table(let rows):
            NoteTable(rows: rows, aligns: block.aligns)
        case .tasks(let board):
            let linked = StudioCollection.tasks(of: [doc], projects: studio.projects, tasks: host.snapshot.liveTasks)
            if linked.isEmpty {
                Text("Nenhuma tarefa ligada a esta nota ou ao projeto dela.").font(.callout).foregroundStyle(TLColor.muted)
            } else if board {
                TaskBoard(host: host, tasks: linked)
            } else {
                TaskTable(host: host, tasks: linked)
            }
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
                if url.scheme == "aelira", let name = url.host(percentEncoded: false) { studio.follow(name, host: host) }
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
            // o SwiftUI não desenha o riscado só pela intenção do Markdown
            for run in part.runs where run.inlinePresentationIntent?.contains(.strikethrough) == true {
                part[run.range].strikethroughStyle = .single
            }
            if let kind = segment.highlight {
                part.backgroundColor = TLColor.highlight(kind)
                part.underlineStyle = Text.LineStyle(color: TLColor.highlightStripe(kind))
            }
            if let link = segment.link {
                let encoded = link.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                part.link = URL(string: "aelira://" + encoded)
                part.foregroundColor = TLColor.accentText
                if Appearance.theme.underlinesLinks { part.underlineStyle = .single }
            }
            // links de fora, do próprio Markdown
            if Appearance.theme.underlinesLinks {
                for run in part.runs where run.link != nil { part[run.range].underlineStyle = .single }
            }
            out += part
        }
        return out
    }
}

/// Imagem da nota: do vault ou de um endereço https.
struct NoteImage: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let note: String
    let path: String
    let alt: String
    /// Só onde a nota é editável.
    var locate: ((Data) -> Void)?
    var remove: (() -> Void)?

    var body: some View {
        Group {
            if let url = URL(string: path), url.scheme == "https" {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() } else {
                        missing(phase.error == nil ? "Carregando imagem…" : "Não consegui abrir a imagem.")
                    }
                }
            } else if let image = local {
                image.resizable().scaledToFit()
            } else {
                // só o nome: o caminho pode revelar o que há em `human/`
                MissingImage(name: ((path.removingPercentEncoding ?? path) as NSString).lastPathComponent,
                             locate: locate, remove: remove)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: 420, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel(alt.isEmpty ? "Imagem da nota" : alt)
    }

    private var local: Image? {
        guard let data = studio.vault.image(path, from: note) else { return nil }
        #if os(macOS)
        return NSImage(data: data).map(Image.init(nsImage:))
        #else
        return UIImage(data: data).map(Image.init(uiImage:))
        #endif
    }

    private func missing(_ text: String) -> some View {
        Label(text, systemImage: "photo").font(.callout).foregroundStyle(TLColor.muted)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).glass()
    }
}

/// Mermaid simples: setas `A --> B` viram passos; o código fica disponível.
struct MermaidView: View {
    var themed = Themed()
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
        .glass()
    }
}

struct NoteTable: View {
    var themed = Themed()
    let rows: [[String]]
    var aligns: [MarkdownTable.Align] = []

    private func side(_ column: Int) -> HorizontalAlignment {
        guard aligns.indices.contains(column) else { return .leading }
        switch aligns[column] {
        case .center: return .center
        case .right: return .trailing
        default: return .leading
        }
    }

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                ForEach(rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(rows[r].indices, id: \.self) { c in
                            Text(rows[r][c]).font(r == 0 ? .callout.weight(.bold) : .callout)
                                .gridColumnAlignment(side(c))
                        }
                    }
                }
            }
            .foregroundStyle(TLColor.text)
            .padding(12)
        }
        .glass()
    }
}

/// Desenho guardado ao lado da nota: lê sempre, edita o arquivo só quando pedir.
struct DrawingView: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let path: String
    @State private var editing = false
    @State private var draft = ""
    @State private var version = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let source = studio.vault.asset(path)
        VStack(alignment: .leading, spacing: 6) {
            if let source, editing {
                TextEditor(text: $draft).font(.system(.caption, design: .monospaced)).frame(height: 180)
                    .onAppear { draft = source }
            } else if let source, path.hasSuffix(".svg") {
                SVGView(svg: source, ink: scheme == .dark ? "#ECEAE6" : "#1F1E1C").frame(height: 160).clipShape(RoundedRectangle(cornerRadius: 8)).id(version)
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
        .glass()
    }
}

/// Leitura leve de `.excalidraw`: retângulos, elipses, linhas, setas e textos.
struct ExcalidrawView: View {
    var themed = Themed()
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
