#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Changes: o que mudou no vault, a diferença de cada arquivo e o Commit & Push.
public struct ChangesView: View {
    var themed = Themed()
    /// Arquivo de exemplo do modo Demo, onde nada é enviado.
    private struct Example {
        var change: FileChange
        var old: String
        var new: String
    }

    @ObservedObject private var studio: StudioModel
    @ObservedObject private var sync: GitHubSync
    private let isDemo: Bool
    private let openSettings: () -> Void
    @State private var message = ""
    @State private var opened: Set<String> = []
    @State private var published: [String: Data] = [:]
    @State private var unavailable: Set<String> = []
    @State private var secrets: [String] = []
    @State private var busy = false
    /// Em Demo a lista já vem aberta, para aparecer.
    @State private var showReplaced: Bool?
    @State private var confirmRemoval = false
    /// Na primeira visita, abre o primeiro arquivo para o diff já aparecer.
    @State private var started = false

    public init(studio: StudioModel, sync: GitHubSync, isDemo: Bool, openSettings: @escaping () -> Void) {
        self.studio = studio
        self.sync = sync
        self.isDemo = isDemo
        self.openSettings = openSettings
    }

    private static let examples: [Example] = [
        Example(change: FileChange(path: "projects/kuroe/atualizacao-mac-e-iphone.md", kind: .modified),
                old: "# Atualização\n\n- [ ] Revisar o instalador\n- [ ] Testar no iPhone\n",
                new: "# Atualização\n\n- [x] Revisar o instalador\n- [ ] Testar no iPhone\n- [ ] Escrever as notas da versão\n"),
        Example(change: FileChange(path: "projects/kuroe/ideias-de-abas.md", kind: .added),
                old: "", new: "# Ideias de abas\n\nAbrir o link da nota numa aba nova.\n"),
        Example(change: FileChange(path: "templates/rascunho-antigo.md", kind: .removed),
                old: "# Rascunho antigo\n\nNão é mais usado.\n", new: ""),
    ]

    private static let replacedExample = [
        RepoSync.Replaced(id: "demo", path: "projects/kuroe/ideias-de-abas.md",
                          date: Date().addingTimeInterval(-7200), shown: true),
    ]

    private var replaced: [RepoSync.Replaced] { isDemo ? Self.replacedExample : sync.replaced }

    private var connected: Bool { sync.repo != nil && !sync.needsToken }
    private var changes: [FileChange] { isDemo ? Self.examples.map(\.change) : sync.pending }
    private var suggestion: String { CommitMessage.suggest(changes) }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Alterações").screenTitle()
                if isDemo {
                    note("Modo Demo: exemplo de como fica. Nada é enviado.", symbol: "eye")
                } else if !connected {
                    note("Conecte um repositório privado para ver e enviar as mudanças.", symbol: "key")
                    Button("Abrir Sync / GitHub", action: openSettings).buttonStyle(AeliraButtonStyle(filled: true))
                }
                if isDemo || connected { review }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(20)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(TLColor.text)
        .task {
            if !isDemo { await sync.refreshPending() }
            // na captura de fumaça a lista fica fechada, para a seção de baixo aparecer
            if !started, SmokeHarness.string("smokeDest") == nil, let first = changes.first {
                started = true
                toggle(first)
            }
        }
    }

    @ViewBuilder private var review: some View {
        Toggle("Revisar antes de enviar", isOn: Binding(get: { sync.reviewBeforeSending },
                                                        set: { sync.reviewBeforeSending = $0 }))
            .toggleStyle(.kuroe)
            .disabled(isDemo)
        Text(sync.reviewBeforeSending
             ? "Nada sobe sozinho: o envio só acontece no botão abaixo."
             : "O envio automático está ligado: as mudanças sobem sozinhas em alguns segundos.")
            .font(.caption).foregroundStyle(TLColor.muted)
        Text("Minha área e notas privadas não são enviadas: ficam só neste aparelho.")
            .font(.caption).foregroundStyle(TLColor.muted)
        if !sync.exposed.isEmpty, !isDemo { exposedSection }
        if !sync.returning.isEmpty, secrets.isEmpty, !isDemo {
            note("Eram privados e não foram enviados: \(sync.returning.joined(separator: ", ")). Para entregar aos agentes, use o Commit & Push e confirme.",
                 symbol: "lock.open")
        }
        if !sync.held.isEmpty, secrets.isEmpty, !isDemo {
            note("Não enviados, porque parecem ter uma chave ou senha: \(sync.held.joined(separator: ", ")). Apague o trecho ou, se for engano, use o Commit & Push para confirmar.",
                 symbol: "exclamationmark.shield")
        }
        if changes.isEmpty {
            note("Tudo enviado. Nenhuma mudança por aqui.", symbol: "checkmark.circle")
        } else {
            Text(changes.count == 1 ? "1 arquivo" : "\(changes.count) arquivos")
                .font(.headline)
            VStack(spacing: 0) {
                ForEach(changes) { row($0) }
            }
            .glass()
            commit
        }
        if !replaced.isEmpty { replacedSection }
        if case .failed(let reason) = sync.status { note(reason, symbol: "xmark.circle") }
        if sync.status == .offline { note("Sem rede. As mudanças ficam guardadas aqui.", symbol: "wifi.slash") }
    }

    private var exposedSection: some View {
        let count = sync.exposed.count
        return VStack(alignment: .leading, spacing: 8) {
            Label(count == 1 ? "1 arquivo privado ainda está no GitHub" : "\(count) arquivos privados ainda estão no GitHub",
                  systemImage: "exclamationmark.shield")
                .font(.headline).foregroundStyle(TLColor.warn)
            Text("Eles não são mais enviados, mas quem acessa o repositório ainda consegue ler, inclusive no histórico. Se algum tiver senha ou chave, troque.")
                .font(.callout).foregroundStyle(TLColor.muted)
            Text("Antes de remover, atualize o Kuroe no Mac e no iPhone.").font(.callout).foregroundStyle(TLColor.text)
            Text(sync.exposed.prefix(3).joined(separator: "\n") + (count > 3 ? "\ne mais \(count - 3)" : ""))
                .font(.caption).foregroundStyle(TLColor.faint).textSelection(.enabled)
            Button("Remover do repositório") { confirmRemoval = true }.buttonStyle(AeliraButtonStyle())
                .disabled(sync.status == .offline)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass()
        .confirmationDialog("Atualizou o Kuroe no Mac e no iPhone?", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("Sim, remover do repositório", role: .destructive) {
                Task {
                    if let removed = await sync.removeExposed() {
                        studio.message = "\(removed) removidos do GitHub. As cópias ficam neste aparelho."
                    }
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Um aparelho com versão antiga apaga a cópia dele ao ver a remoção. Faça um backup antes. O histórico do repositório continua guardando os arquivos.")
        }
    }

    private var replacedSection: some View {
        let open = showReplaced ?? isDemo
        return VStack(alignment: .leading, spacing: 0) {
            Button { showReplaced = !open } label: {
                HStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(TLColor.muted)
                    Text("Substituídas recentemente (\(replaced.count))").font(.callout.weight(.semibold))
                    Spacer(minLength: 4)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(TLColor.faint)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                Hairline()
                ForEach(replaced) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text((item.path as NSString).lastPathComponent).font(.callout).lineLimit(1)
                            Text((item.path as NSString).deletingLastPathComponent + " · "
                                 + item.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened,
                                                                              locale: Locale(identifier: "pt_BR"))))
                                .font(.caption).foregroundStyle(TLColor.muted).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if item.isPrivate == true { Chip("Privado", symbol: "lock") }
                        Button("Restaurar") { restore(item) }
                            .buttonStyle(AeliraButtonStyle())
                            .disabled(isDemo)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                Text("Guardadas só neste aparelho por 30 dias. Restaurar também guarda a versão atual.")
                    .font(.caption).foregroundStyle(TLColor.faint).padding(12)
            }
        }
        .glass()
    }

    private func restore(_ item: RepoSync.Replaced) {
        Task {
            if await sync.restore(item) {
                opened = []
                published = [:]
                studio.message = "Versão restaurada."
            } else {
                studio.message = "Não consegui restaurar essa versão."
            }
        }
    }

    private var commit: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mensagem do commit").font(.caption).foregroundStyle(TLColor.muted)
            TextField(suggestion, text: $message, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .padding(10)
                .background(TLColor.card, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(TLColor.line))
            Text("Em branco, vai a sugestão acima.").font(.caption).foregroundStyle(TLColor.faint)
            if !secrets.isEmpty {
                note("Confira antes: \(secrets.joined(separator: ", ")) (parece ter chave ou senha, ou era privado). Toque de novo para enviar assim mesmo.",
                     symbol: "exclamationmark.triangle")
            }
            Button(busy ? "Enviando…" : "Commit & Push") { send() }
                .buttonStyle(AeliraButtonStyle(filled: true))
                .disabled(busy || isDemo)
            if isDemo {
                Text("Desligado no Modo Demo: nada é enviado.").font(.caption).foregroundStyle(TLColor.muted)
            }
        }
    }

    private func send() {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        busy = true
        Task {
            defer { busy = false }
            // o primeiro toque só avisa; o segundo confirma exatamente os arquivos avisados
            let found = await sync.suspects()
            if !found.isEmpty, secrets != found {
                secrets = found
                return
            }
            guard await sync.commit(message: text.isEmpty ? suggestion : text, approved: Set(found)) else { return }
            opened = []
            published = [:]
            secrets = sync.held
            guard sync.held.isEmpty else { return }
            message = ""
            studio.message = "Enviado para o GitHub."
        }
    }

    private func row(_ change: FileChange) -> some View {
        let open = opened.contains(change.path)
        return VStack(alignment: .leading, spacing: 0) {
            Button { toggle(change) } label: {
                HStack(spacing: 10) {
                    Image(systemName: symbol(change.kind)).foregroundStyle(color(change.kind))
                    VStack(alignment: .leading, spacing: 1) {
                        Text((change.path as NSString).lastPathComponent).font(.callout.weight(.semibold)).lineLimit(1)
                        Text(title(change.kind) + " · " + (change.path as NSString).deletingLastPathComponent)
                            .font(.caption).foregroundStyle(TLColor.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(TLColor.faint)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open { detail(change) }
            Hairline()
        }
    }

    private func toggle(_ change: FileChange) {
        if opened.contains(change.path) {
            opened.remove(change.path)
            return
        }
        opened.insert(change.path)
        guard !isDemo, change.kind != .added, published[change.path] == nil else { return }
        unavailable.remove(change.path)
        Task {
            if let data = await sync.published(change.path) {
                published[change.path] = data
            } else {
                unavailable.insert(change.path)
            }
        }
    }

    private func current(_ change: FileChange) -> String? {
        if isDemo { return Self.examples.first { $0.change.path == change.path }?.new }
        return studio.vault.source(change.path)
    }

    @ViewBuilder private func detail(_ change: FileChange) -> some View {
        if change.isImage {
            if let data = studio.vault.data(change.path) {
                preview(data)
            } else {
                hint("Imagem removida.")
            }
        } else if !isDemo, change.kind != .added, published[change.path] == nil {
            hint(unavailable.contains(change.path) ? "Não consegui buscar a versão do GitHub (sem rede?)." : "Buscando a versão do GitHub…")
        } else {
            let old = isDemo ? Self.examples.first { $0.change.path == change.path }?.old ?? ""
                : published[change.path].map { String(decoding: $0, as: UTF8.self) } ?? ""
            let new = change.kind == .removed ? "" : current(change) ?? ""
            // comparar linha a linha arquivo enorme trava a tela
            if max(old.utf8.count, new.utf8.count) > 120_000 {
                hint("Arquivo grande demais para mostrar a diferença.")
            } else {
                DiffView(old: old, new: new)
            }
        }
    }

    @ViewBuilder private func preview(_ data: Data) -> some View {
        #if os(macOS)
        let image = NSImage(data: data).map(Image.init(nsImage:))
        #else
        let image = UIImage(data: data).map(Image.init(uiImage:))
        #endif
        if let image {
            image.resizable().scaledToFit().frame(maxHeight: 180).padding(12)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(TLColor.muted).padding(14)
    }

    private func note(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.callout).foregroundStyle(TLColor.muted)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).glass()
    }

    private func symbol(_ kind: FileChange.Kind) -> String {
        kind == .added ? "plus.circle" : kind == .removed ? "minus.circle" : "pencil.circle"
    }

    private func color(_ kind: FileChange.Kind) -> Color {
        kind == .added ? TLColor.ok : kind == .removed ? TLColor.bad : TLColor.accentText
    }

    private func title(_ kind: FileChange.Kind) -> String {
        kind == .added ? "Criado" : kind == .removed ? "Removido" : "Alterado"
    }
}
#endif
