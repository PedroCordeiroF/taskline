#if canImport(SwiftUI)
import SwiftUI
import UniformTypeIdentifiers

private var deviceName: String {
    #if os(iOS)
    return "iPhone"
    #else
    return "Mac"
    #endif
}

/// Campo com rótulo, como no formulário do GitHub.
struct LabeledField<Content: View>: View {
    var themed = Themed()
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(TLColor.muted)
            content
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .accessibilityLabel(title)
                .padding(10)
                .background(TLColor.card, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(TLColor.line))
        }
    }
}

struct WarnLabel: View {
    var themed = Themed()
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.callout).foregroundStyle(TLColor.warn).textSelection(.enabled)
    }
}

/// Conteúdo que rola, com os botões sempre à vista embaixo.
struct PinnedFooter<Content: View, Footer: View>: View {
    var themed = Themed()
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
        }
    }
}

/// O código em duas linhas, com copiar e salvar.
struct CodeCard: View {
    var themed = Themed()
    let code: String
    @State private var saving = false
    @State private var copied = false

    private var formatted: String { CofreKey(code: code)?.formatted ?? code }

    /// Três grupos por linha, para nunca quebrar no meio de um grupo.
    private var shown: String {
        let groups = formatted.split(separator: "-")
        guard groups.count == 6 else { return formatted }
        return groups.prefix(3).joined(separator: "-") + "-\n" + groups.suffix(3).joined(separator: "-")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Código de recuperação").font(.caption).foregroundStyle(TLColor.muted)
            Text(shown)
                .multilineTextAlignment(.center)
                .font(.title3.monospaced().weight(.bold))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity)
                .padding(12)
                .background(TLColor.card, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(TLColor.line))
            HStack(spacing: 10) {
                Button(copied ? "Copiado" : "Copiar") { Clipboard.copy(formatted); copied = true }
                    .buttonStyle(AeliraButtonStyle())
                Button("Salvar arquivo") { saving = true }.buttonStyle(AeliraButtonStyle())
            }
        }
        .fileExporter(isPresented: $saving, document: CodeFile(text: "Kuroe — código de recuperação\n\n\(formatted)\n"),
                      contentType: .plainText, defaultFilename: "codigo-de-recuperacao-kuroe") { _ in }
    }
}

private struct CodeFile: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

/// "Abra suas notas neste aparelho": a chave não chegou e o código precisa ser digitado.
struct CodeEntryView: View {
    var themed = Themed()
    /// Devolve a mensagem de erro, ou nil.
    let open: (String) async -> String?
    var later: (() -> Void)?
    var keyOnlyHere = false
    @State private var code = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Abra suas notas neste \(deviceName)").font(.title3.weight(.bold))
            Text("Falta a chave: digite o código que você guardou.").font(.callout).foregroundStyle(TLColor.muted)
            LabeledField(title: "Código de recuperação") {
                TextField("XXXX-XXXX-XXXX-XXXX-XXXX-XXXX", text: $code).font(.body.monospaced())
            }
            if let error { WarnLabel(error) }
            if !keyOnlyHere {
                Text("Se a chave chegar sozinha pelo Chaveiro do iCloud, esta tela não aparece.")
                    .font(.caption).foregroundStyle(TLColor.muted)
            }
            HStack(spacing: 10) {
                if let later { Button("Agora não", action: later).buttonStyle(AeliraButtonStyle()) }
                Button(busy ? "Abrindo…" : "Abrir notas") {
                    busy = true
                    error = nil
                    Task {
                        error = await open(code)
                        busy = false
                    }
                }
                .buttonStyle(AeliraButtonStyle(filled: true))
                .disabled(busy || code.isEmpty)
            }
        }
    }
}

/// Os dois campos de ligar um repositório, iguais em "Agentes" e em "Seu":
/// o botão de criar fica ao lado do campo no Mac e logo abaixo no iPhone.
struct RepoFields: View {
    var themed = Themed()
    @Binding var repo: String
    @Binding var token: String
    let placeholder: String
    let newRepository: URL
    let newToken: URL
    @Environment(\.openURL) private var openURL

    var body: some View {
        row("Criar repositório ↗", newRepository) {
            LabeledField(title: "Repositório (dono/nome)") { TextField(placeholder, text: $repo) }
        }
        VStack(alignment: .leading, spacing: 4) {
            row("Criar token ↗", newToken) {
                LabeledField(title: "Token (só deste repositório)") {
                    SecureField("github_pat_…", text: $token).textContentType(.password)
                }
            }
            Text("Contents: Read and write").font(.caption).foregroundStyle(TLColor.muted)
        }
    }

    @ViewBuilder private func row<Field: View>(_ button: String, _ url: URL, @ViewBuilder field: () -> Field) -> some View {
        let create = Button(button) { openURL(url) }.buttonStyle(AeliraButtonStyle())
        #if os(iOS)
        VStack(alignment: .leading, spacing: 8) {
            field()
            create
        }
        #else
        HStack(alignment: .bottom, spacing: 10) {
            field()
            create.fixedSize().padding(.bottom, 2)
        }
        #endif
    }
}

/// Liga o repositório "Seu": formulário, avisos e o código (novo ou digitado).
struct MineConnectView: View {
    var themed = Themed()
    struct Draft: Equatable {
        var repo = ""
        var token = ""
        var remember = true
    }

    private enum Step: Equatable {
        case form, shared, unverified, needsKey
        case newKey(String)
    }

    @ObservedObject var sync: GitHubSync
    @State private var draft: Draft
    @State private var step = Step.form
    @State private var error: String?
    @State private var busy = false
    @State private var shared = false
    @State private var kept = false
    @State private var newAgentsToken = ""
    @State private var changingAgents = false
    /// Já veio preenchido de outra tela: confere sozinho.
    private let automatic: Bool
    /// No primeiro acesso: título próprio e botões fixos embaixo.
    private let onboarding: Bool
    private let done: () -> Void
    private let later: (() -> Void)?

    private static let newToken = URL(string: "https://github.com/settings/personal-access-tokens/new?name=Kuroe%20notas")!
    private static let newRepository = URL(string: "https://github.com/new?name=kuroe-meu&visibility=private")!

    init(sync: GitHubSync, draft: Draft? = nil, onboarding: Bool = false, done: @escaping () -> Void = {}, later: (() -> Void)? = nil) {
        self.sync = sync
        _draft = State(initialValue: draft ?? Draft(repo: sync.mine ?? ""))
        automatic = draft != nil
        self.onboarding = onboarding
        self.done = done
        self.later = later
    }

    var body: some View {
        Group {
            if onboarding {
                PinnedFooter {
                    Text("Gaveta 2 de 2 · Seu").font(.caption).foregroundStyle(TLColor.muted)
                    // a tela do código e a de digitar já têm o título delas
                    if ownTitle { Text("Agora, a sua gaveta").font(.title2.weight(.bold)) }
                    screen
                } footer: {
                    actions
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    screen
                    actions
                }
            }
        }
        .onAppear { if automatic, step == .form, !busy { check() } }
    }

    private var ownTitle: Bool {
        switch step {
        case .form, .shared, .unverified: return true
        case .needsKey, .newKey: return false
        }
    }

    @ViewBuilder private var screen: some View {
        switch step {
        case .form: form
        case .shared: sharedWarning
        case .unverified: WarnLabel("Não consegui conferir o acesso dos agentes.")
        case .needsKey:
            CodeEntryView(open: { await link(code: $0) }, later: later, keyOnlyHere: sync.keyOnlyHere)
        case .newKey(let code): newKey(code)
        }
    }

    @ViewBuilder private var actions: some View {
        switch step {
        case .form:
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                notNow
                Button(busy ? "Conferindo…" : "Conectar") { shared = false; check() }
                    .buttonStyle(AeliraButtonStyle(filled: true))
                    .disabled(busy)
            }
        case .shared:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Button("Continuar assim") { shared = true; check() }.buttonStyle(AeliraButtonStyle())
                    Button("Trocar token dos agentes", action: changeAgentsToken)
                        .buttonStyle(AeliraButtonStyle(filled: true))
                }
                .disabled(busy)
                notNow
            }
        case .unverified:
            HStack(spacing: 10) {
                Button("Voltar") { step = .form }.buttonStyle(AeliraButtonStyle())
                Button("Tentar de novo") { check() }.buttonStyle(AeliraButtonStyle(filled: true)).disabled(busy)
            }
        case .needsKey:
            EmptyView()
        case .newKey(let code):
            HStack(spacing: 10) {
                if onboarding { Spacer(minLength: 0) }
                notNow
                Button(busy ? "Trancando…" : "Continuar") {
                    busy = true
                    Task {
                        error = await link(code: code)
                        busy = false
                    }
                }
                .buttonStyle(AeliraButtonStyle(filled: true))
                .disabled(!kept || busy)
            }
        }
    }

    /// A saída: se a ligação falhar, ninguém fica preso.
    @ViewBuilder private var notNow: some View {
        if let later { Button("Agora não", action: later).buttonStyle(AeliraButtonStyle()).disabled(busy) }
    }

    private func changeAgentsToken() {
        guard changingAgents, !newAgentsToken.isEmpty, let repo = sync.repo else {
            changingAgents = true
            return
        }
        busy = true
        Task {
            error = await sync.connect(repo: repo, token: newAgentsToken, remember: true)
            busy = false
            if error == nil { check() }
        }
    }

    @ViewBuilder private var form: some View {
        Text("Use outro repositório e outro token. Assim o acesso dos agentes não chega aqui.")
            .font(.callout).foregroundStyle(TLColor.muted)
        RepoFields(repo: $draft.repo, token: $draft.token, placeholder: "dono/kuroe-meu",
                   newRepository: Self.newRepository, newToken: Self.newToken)
        Toggle("Lembrar neste aparelho (Chaveiro)", isOn: $draft.remember).toggleStyle(.kuroe)
        WarnLabel("Até ligar, suas notas privadas ficam só neste \(deviceName).")
        if let error { WarnLabel(error) }
    }

    @ViewBuilder private var sharedWarning: some View {
        WarnLabel("O token dos agentes também abre este repositório. Eles não leem o que está trancado, mas podem apagar ou trocar arquivos.")
        if changingAgents {
            LabeledField(title: "Novo token dos agentes (só do repositório deles)") {
                SecureField("github_pat_…", text: $newAgentsToken).textContentType(.password)
            }
        }
        if let error { WarnLabel(error) }
    }

    @ViewBuilder private func newKey(_ code: String) -> some View {
        Text("Guarde o seu código").font(.title3.weight(.bold))
        Text("O Kuroe criou uma chave que tranca suas notas antes do envio. Este código abre as notas se você perder o aparelho.")
            .font(.callout).foregroundStyle(TLColor.muted)
        CodeCard(code: code)
        Toggle("Guardei o código fora do Kuroe", isOn: $kept).toggleStyle(.kuroe)
        WarnLabel("Sem a chave e sem este código, não há como recuperar as notas.")
        if let error { WarnLabel(error) }
    }

    private func check() {
        busy = true
        error = nil
        Task {
            let result = await sync.checkMine(repo: draft.repo, token: draft.token, allowShared: shared)
            busy = false
            switch result {
            case .failed(let message):
                error = message
                step = .form
            case .shared: step = .shared
            case .unverified: step = .unverified
            case .needsKey: step = .needsKey
            case .newKey(let code): step = .newKey(code)
            case .ready(let code): error = await link(code: code)
            }
        }
    }

    private func link(code: String) async -> String? {
        let failure = await sync.linkMine(repo: draft.repo, token: draft.token, remember: draft.remember,
                                          code: code, shared: shared)
        if failure == nil {
            draft.token = ""
            done()
        }
        return failure
    }
}

/// "Ver código", só depois da biometria ou da senha do aparelho.
struct ShowCodeRow: View {
    var themed = Themed()
    @ObservedObject var sync: GitHubSync
    @State private var code: String?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Código de recuperação").font(.callout.weight(.semibold))
                    Text(sync.keyOnlyHere ? "Chave só neste aparelho. No outro, você digita este código."
                                          : "Abre suas notas em outro aparelho.")
                        .font(.caption).foregroundStyle(TLColor.muted)
                }
                Spacer(minLength: 8)
                Button(code == nil ? "Ver código" : "Ocultar") { toggle() }.buttonStyle(AeliraButtonStyle())
            }
            if let code { CodeCard(code: code) }
            if let error { WarnLabel(error) }
        }
        .onDisappear { code = nil }
    }

    private func toggle() {
        error = nil
        if code != nil {
            code = nil
            return
        }
        Task {
            switch await KeyStore.authenticate("ver o código de recuperação") {
            case .ok: code = KeyStore.load().code
            case .unavailable: error = "Ative uma senha neste aparelho para ver o código."
            case .cancelled: break
            }
        }
    }
}

/// Preferência do aviso de ligação.
public enum LinkWarning {
    static let key = "cofre.avisarLigacao"
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// "Os agentes vão ver este nome".
struct LinkWarningView: View {
    var themed = Themed()
    let title: String
    let proceed: () -> Void
    let cancel: () -> Void
    @State private var silence = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Os agentes vão ver este nome").font(.title3.weight(.bold))
            Text("“\(title)” é uma nota sua. Esta nota é dos agentes: eles leem o nome, não o conteúdo.").font(.callout)
            Text("Para não mostrar o nome, faça a ligação a partir da sua nota.").font(.callout).foregroundStyle(TLColor.muted)
            Toggle("Não mostrar este aviso de novo", isOn: $silence).toggleStyle(.kuroe)
            Text("Dá para reativar em Configurações > Sync / GitHub.").font(.caption).foregroundStyle(TLColor.muted)
            HStack(spacing: 10) {
                Spacer()
                Button("Ligar mesmo assim") {
                    if silence { UserDefaults.standard.set(false, forKey: LinkWarning.key) }
                    proceed()
                }
                .buttonStyle(AeliraButtonStyle())
                Button("Não ligar", action: cancel)
                    .buttonStyle(AeliraButtonStyle(filled: true))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .foregroundStyle(TLColor.text)
        #if os(iOS)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents([.medium, .large])
        .presentationBackground(TLColor.bg)
        #else
        .frame(width: 420)
        .background(TLColor.bg)
        #endif
    }
}
#endif
