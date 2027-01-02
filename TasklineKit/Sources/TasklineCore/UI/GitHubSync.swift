#if canImport(SwiftUI)
import SwiftUI

/// Liga a pasta a um repositório e decide quando enviar e receber. O token fica na memória.
@MainActor
public final class GitHubSync: ObservableObject {
    public enum Status: Equatable {
        case off, saved, sending, offline, conflict
        /// Há mudanças esperando o Commit & Push.
        case waiting
        /// Há arquivo parado porque parece ter chave ou senha.
        case held
        case failed(String)

        public var title: String {
            switch self {
            case .off: return "Só neste aparelho"
            case .saved: return "Salvo"
            case .waiting: return "Por enviar"
            case .held: return "Para revisar"
            case .sending: return "Enviando"
            case .offline: return "Sem rede"
            case .conflict: return "Conflito"
            case .failed: return "Não enviou"
            }
        }

        public var symbol: String {
            switch self {
            case .off: return "internaldrive"
            case .saved: return "checkmark.circle"
            case .waiting: return "circle.dashed"
            case .held: return "exclamationmark.shield"
            case .sending: return "arrow.up.circle"
            case .offline: return "wifi.slash"
            case .conflict: return "exclamationmark.triangle"
            case .failed: return "xmark.circle"
            }
        }
    }

    private static let reviewKey = "github.review"
    private static let mineKey = "github.cofre.repo", mineRememberKey = "github.cofre.remember"
    private static let sharedKey = "github.cofre.compartilhado", leftBehindKey = "github.antigo"
    private static let repoKey = "github.repo", rememberKey = "github.remember", referenceKey = "github.opReference"

    @Published public private(set) var status: Status = .off
    @Published public private(set) var repo: String? = UserDefaults.standard.string(forKey: GitHubSync.repoKey)
    @Published public private(set) var conflicts: [String] = []
    /// Versões que saíram do lugar e podem ser restauradas.
    @Published public private(set) var replaced: [RepoSync.Replaced] = []
    /// Arquivos que não subiram porque parecem ter chave ou senha. Só os nomes, nunca o trecho.
    @Published public private(set) var held: [String] = []
    /// Arquivos que eram privados e esperam o OK para voltar a subir.
    @Published public private(set) var returning: [String] = []
    /// Arquivos privados que ainda estão no repositório.
    @Published public private(set) var exposed: [String] = []
    /// Avisa quando um arquivo novo fica retido.
    public var onHeld: ((String) -> Void)?
    /// Há repositório escolhido, mas o token desta sessão ainda não foi informado.
    @Published public private(set) var needsToken = false
    /// Código para digitar no GitHub enquanto a entrada por código espera.
    @Published public private(set) var deviceCode: DeviceFlow.Code?

    /// O Chaveiro não guardou ou não devolveu o token.
    @Published public private(set) var keyWarning: String?

    private static func keyFailure(_ what: String, _ status: Int32) -> String {
        var text = "\(what): \(TokenStore.describe(status)). "
        #if os(macOS)
        text += "Se o macOS perguntar, escolha Permitir Sempre. Outra opção é o endereço do 1Password (op://…)."
        #else
        text += "Cole o token de novo; o preenchimento automático de senhas também serve."
        #endif
        return text
    }

    /// O que ainda não subiu, para a página Changes.
    @Published public private(set) var pending: [FileChange] = []
    /// Ligado: nada sobe sozinho, só pelo Commit & Push. Desligado (padrão): envio automático.
    @Published public var reviewBeforeSending = UserDefaults.standard.bool(forKey: GitHubSync.reviewKey) {
        didSet {
            UserDefaults.standard.set(reviewBeforeSending, forKey: Self.reviewKey)
            if !reviewBeforeSending { Task { await syncNow() } }
        }
    }

    /// Chamado quando chegaram mudanças de outro aparelho.
    public var onPulled: (() -> Void)?

    /// `client_id` público de um app OAuth; sem ele a entrada por código não aparece.
    public static var clientID: String? {
        let value = Bundle.main.object(forInfoDictionaryKey: "GitHubClientID") as? String
        return value.flatMap { $0.isEmpty ? nil : $0 }
    }

    private var root: URL?
    private var token: String?
    private var engine: RepoSync?
    private var waiting: Task<Void, Never>?
    private var firstChange: Date?
    private var notBefore = Date.distantPast

    public init() {}

    // MARK: o segundo repositório, cifrado

    @Published public private(set) var mine: String? = UserDefaults.standard.string(forKey: GitHubSync.mineKey)
    /// O token dos agentes também abre o seu repositório e a pessoa preferiu continuar.
    @Published public private(set) var mineShared = UserDefaults.standard.bool(forKey: GitHubSync.sharedKey)
    @Published public private(set) var mineNeedsToken = false
    /// Há notas trancadas (ou um repositório ligado) e falta o código neste aparelho.
    @Published public private(set) var needsCode = false
    /// A chave não foi pelo Chaveiro do iCloud.
    @Published public private(set) var keyOnlyHere = false
    /// Repositório que deixou de ser usado e ainda guarda arquivos privados.
    @Published public private(set) var leftBehind = UserDefaults.standard.string(forKey: GitHubSync.leftBehindKey)

    private var mineToken: String?
    private var cofre: CofreSync?
    private var minePending = 0

    private func attachMine() {
        cofre = nil
        needsCode = false
        mineNeedsToken = false
        minePending = 0
        guard let root else { return }
        let saved = KeyStore.load()
        keyOnlyHere = saved.code != nil && !saved.synced
        if let code = saved.code, let key = CofreKey(code: code), Cofre.fits(key, root: root),
           mine != nil || Cofre.exists(root) {
            Cofre.unlock(root, key: key)
        }
        let open = Cofre.store(root) != nil
        needsCode = !open && (mine != nil || Cofre.exists(root))
        guard let mine, let ref = RepoRef(mine) else { return }
        if mineToken == nil, UserDefaults.standard.bool(forKey: Self.mineRememberKey) {
            mineToken = TokenStore.load(.mine).token
        }
        guard let mineToken else {
            mineNeedsToken = true
            return
        }
        if open { cofre = CofreSync(root: root, api: GitHubAPI(repo: ref, token: mineToken), device: device) }
    }

    /// Primeiro passo de ligar: confere o repositório e diz o que falta.
    public func checkMine(repo text: String, token value: String, allowShared: Bool) async -> MineCheck {
        guard let root else { return .failed("Saia do modo Demo para ligar um repositório.") }
        let secret = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return await CofreSetup.check(repo: text, token: secret, agents: repo, agentsToken: token,
                                      allowShared: allowShared, savedCode: KeyStore.load().code, root: root)
    }

    /// Último passo: guarda a chave, tranca as notas e envia. Devolve a mensagem de erro, ou nil.
    public func linkMine(repo text: String, token value: String, remember: Bool, code: String, shared: Bool) async -> String? {
        guard let root, let ref = RepoRef(text) else { return "Escreva o repositório como dono/nome." }
        let secret = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let error = await CofreSetup.verify(code: code, repo: ref, token: secret, root: root) { return error }
        guard let key = CofreKey(code: code) else { return "Confira o código: algum caractere está errado." }
        if case .failed = KeyStore.save(key.code) {
            return "Não consegui guardar a chave neste aparelho. Suas notas continuam só aqui."
        }
        Cofre.unlock(root, key: key)
        do {
            try Vault(root: root).reseal()
        } catch {
            return "Não consegui trancar as notas neste aparelho. Nada foi enviado."
        }
        mine = ref.description
        mineToken = secret
        mineShared = shared
        UserDefaults.standard.set(ref.description, forKey: Self.mineKey)
        UserDefaults.standard.set(remember, forKey: Self.mineRememberKey)
        UserDefaults.standard.set(shared, forKey: Self.sharedKey)
        if remember {
            let status = TokenStore.save(secret, .mine)
            if status != 0 {
                keyWarning = Self.keyFailure("Conectado, mas o Chaveiro não guardou o token: ele vale só até fechar o app", status)
            }
        } else {
            TokenStore.clear(.mine)
        }
        attachMine()
        onPulled?()
        await syncNow()
        return nil
    }

    /// Digitar o código num aparelho onde a chave não chegou.
    public func enterCode(_ code: String) async -> String? {
        guard let root, let key = CofreKey(code: code) else { return "Confira o código: algum caractere está errado." }
        if let mine, let ref = RepoRef(mine), let mineToken {
            if let error = await CofreSetup.verify(code: code, repo: ref, token: mineToken, root: root) { return error }
        } else if !Cofre.fits(key, root: root) {
            return "Este código não abre as notas deste aparelho."
        }
        if case .failed = KeyStore.save(key.code) { return "Não consegui guardar a chave neste aparelho." }
        Cofre.unlock(root, key: key)
        attachMine()
        onPulled?()
        await syncNow()
        return nil
    }

    /// Para de enviar. As notas continuam trancadas neste aparelho, com a mesma chave.
    public func disconnectMine() {
        TokenStore.clear(.mine)
        for key in [Self.mineKey, Self.mineRememberKey, Self.sharedKey] { UserDefaults.standard.removeObject(forKey: key) }
        mine = nil
        mineToken = nil
        mineShared = false
        attachMine()
    }

    private func leave(_ old: String?) {
        guard let old, !exposed.isEmpty else { return }
        leftBehind = old
        UserDefaults.standard.set(old, forKey: Self.leftBehindKey)
    }

    public func forgetLeftBehind() {
        leftBehind = nil
        UserDefaults.standard.removeObject(forKey: Self.leftBehindKey)
    }

    private var device: String {
        #if os(iOS)
        return "iPhone"
        #else
        return "Mac"
        #endif
    }

    /// Endereço salvo, para preencher o campo.
    public var opReference: String { UserDefaults.standard.string(forKey: Self.referenceKey) ?? "" }

    /// `nil` no modo Demo: dados de exemplo nunca vão para um repositório.
    public func attach(root: URL?) {
        self.root = root
        waiting?.cancel()
        if token == nil, UserDefaults.standard.bool(forKey: Self.rememberKey) {
            let saved = TokenStore.load()
            token = saved.token
            keyWarning = saved.token == nil ? Self.keyFailure("Não consegui ler o token no Chaveiro", saved.status) : nil
        }
        rebuild()
        attachMine()
        Task { await syncNow() }
    }

    private func rebuild() {
        engine = nil
        pending = []
        replaced = []
        held = []
        returning = []
        exposed = []
        needsToken = false
        guard let root, let repo, let ref = RepoRef(repo) else {
            status = .off
            return
        }
        guard let token else {
            needsToken = true
            status = .off
            return
        }
        engine = RepoSync(root: root, api: GitHubAPI(repo: ref, token: token), device: device)
        status = .saved
    }

    /// Confere o acesso e liga. Devolve a mensagem de erro, ou nil.
    public func connect(repo text: String, token value: String, remember: Bool) async -> String? {
        guard let ref = RepoRef(text) else { return "Escreva o repositório como dono/nome." }
        let secret = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty else { return "Cole o token do GitHub." }
        do {
            let info = try await GitHubAPI(repo: ref, token: secret).info()
            if info.permissions?.push == false { throw GitHubError.forbidden }
            if !info.isPrivate { return "Este repositório é público. Use um privado para as suas notas." }
        } catch {
            return error.localizedDescription
        }
        if let mine, mine.lowercased() == ref.description.lowercased() {
            return "Este é o seu repositório cifrado. Os agentes precisam de outro."
        }
        if let repo, repo.lowercased() != ref.description.lowercased() { leave(repo) }
        token = secret
        repo = ref.description
        UserDefaults.standard.set(ref.description, forKey: Self.repoKey)
        UserDefaults.standard.set(remember, forKey: Self.rememberKey)
        keyWarning = nil
        if remember {
            let status = TokenStore.save(secret)
            if status != 0 {
                keyWarning = Self.keyFailure("Conectado, mas o Chaveiro não guardou o token: ele vale só até fechar o app", status)
            }
        } else {
            TokenStore.clear()
        }
        rebuild()
        await syncNow()
        return nil
    }

    #if os(macOS)
    /// Lê o token do 1Password na hora (`op read op://...`). Só o endereço fica salvo.
    public func connect(repo: String, reference: String) async -> String? {
        let address = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.hasPrefix("op://") else { return "O endereço do 1Password começa com op://." }
        guard let secret = await Self.read(address) else {
            return "Não consegui ler do 1Password. Confira se o comando `op` está instalado e liberado."
        }
        let error = await connect(repo: repo, token: secret, remember: false)
        if error == nil { UserDefaults.standard.set(address, forKey: Self.referenceKey) }
        return error
    }

    private nonisolated static func read(_ reference: String) async -> String? {
        await Task.detached {
            guard let tool = ["/opt/homebrew/bin/op", "/usr/local/bin/op"]
                .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return nil }
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = ["read", reference]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }
    #endif

    /// Entrada por código: mostra o código, espera a autorização e conecta.
    public func signIn(repo: String, remember: Bool, open: @escaping (URL) -> Void) async -> String? {
        guard let clientID = Self.clientID else { return DeviceFlow.Failure.unavailable.localizedDescription }
        guard RepoRef(repo) != nil else { return "Escreva o repositório como dono/nome." }
        defer { deviceCode = nil }
        do {
            let flow = DeviceFlow(clientID: clientID)
            let code = try await flow.start()
            deviceCode = code
            open(code.verificationURI)
            return await connect(repo: repo, token: try await flow.token(code), remember: remember)
        } catch {
            return error.localizedDescription
        }
    }

    public func disconnect() {
        waiting?.cancel()
        leave(repo)
        TokenStore.clear()
        for key in [Self.repoKey, Self.rememberKey, Self.referenceKey] { UserDefaults.standard.removeObject(forKey: key) }
        token = nil
        repo = nil
        keyWarning = nil
        conflicts = []
        rebuild()
    }

    /// Algo mudou aqui: envia 5 s depois da última mudança, no máximo 30 s depois da primeira.
    public func changed() {
        guard engine != nil || cofre != nil else { return }
        let started = firstChange ?? Date()
        firstChange = started
        let delay = max(0, min(5, 30 - Date().timeIntervalSince(started)))
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await refreshPending()
            guard !pending.isEmpty || minePending > 0 else { return }
            await syncNow()
        }
    }

    public func refreshPending() async {
        minePending = await cofre?.pending() ?? 0
        guard let engine else {
            if let root { replaced = SetAside(vault: Vault(root: root)).list() }
            return
        }
        let found = await engine.changes()
        let saved = await engine.replaced()
        let left = await engine.exposed()
        guard engine === self.engine else { return }
        if exposed.isEmpty, !left.isEmpty {
            onHeld?("Há arquivos privados ainda guardados no GitHub. Veja em Alterações.")
        }
        exposed = left
        pending = found
        replaced = saved
        // apagou o arquivo retido: o aviso sai junto
        held = held.filter { path in found.contains { $0.path == path } }
        returning = returning.filter { path in found.contains { $0.path == path } }
        if status == .held, held.isEmpty, returning.isEmpty, exposed.isEmpty { status = .saved }
        if status == .saved, !exposed.isEmpty { status = .held }
        if status == .saved, reviewBeforeSending, !found.isEmpty { status = .waiting }
        if status == .waiting, found.isEmpty { status = .saved }
    }

    /// A versão do arquivo que está no GitHub.
    public func published(_ path: String) async -> Data? {
        guard let engine else { return nil }
        return try? await engine.published(path)
    }

    /// Volta uma versão substituída; ela sobe como uma edição daqui.
    public func restore(_ item: RepoSync.Replaced) async -> Bool {
        if let engine {
            guard (try? await engine.restore(item.id)) == true else { return false }
        } else {
            guard let root, (try? SetAside(vault: Vault(root: root)).restore(item.id)) == true else { return false }
        }
        onPulled?()
        await refreshPending()
        changed()
        return true
    }

    public func syncNow() async {
        _ = await run(message: nil)
    }

    /// Commit & Push com a mensagem da pessoa. `true` quando a rodada terminou; o que ficou retido está em `held`.
    public func commit(message: String, approved: Set<String> = []) async -> Bool {
        await run(message: message, approved: approved)
    }

    /// O que parece ter chave ou senha entre o que ainda não subiu.
    public func suspects() async -> [String] {
        await engine?.suspects() ?? []
    }

    /// O repositório cifrado não passa por revisão: só há blocos ilegíveis nele.
    private func runMine() async {
        guard let cofre else { return }
        if await cofre.pending() > 0 { status = .sending }
        do {
            let outcome = try await cofre.sync()
            guard cofre === self.cofre else { return }
            conflicts += outcome.conflicts.filter { !conflicts.contains($0) }
            if !outcome.conflicts.isEmpty { status = .conflict }
            else if status == .off || status == .sending { status = .saved }
            if outcome.pulled > 0 || !outcome.conflicts.isEmpty { onPulled?() }
        } catch GitHubError.offline {
            status = .offline
        } catch GitHubError.moved {
            changed()
        } catch {
            status = .failed((error as? LocalizedError)?.errorDescription ?? "Não consegui gravar os arquivos.")
        }
    }

    private func run(message: String?, approved: Set<String> = []) async -> Bool {
        guard Date() >= notBefore else { return false }
        guard let engine else {
            await runMine()
            await refreshPending()
            return cofre != nil
        }
        firstChange = nil
        let push = message != nil || !reviewBeforeSending
        if push, await engine.pending() > 0 { status = .sending }
        var done = false
        do {
            let outcome = try await engine.sync(push: push, message: message, approved: approved)
            guard engine === self.engine else { return false }
            conflicts += outcome.conflicts.filter { !conflicts.contains($0) }
            let new = outcome.held.filter { !held.contains($0) }
            held = outcome.held
            returning = outcome.returning
            status = !conflicts.isEmpty ? .conflict : held.isEmpty && returning.isEmpty ? .saved : .held
            if !new.isEmpty {
                onHeld?("Não enviei \(new.count == 1 ? "1 arquivo" : "\(new.count) arquivos"): parece haver uma chave ou senha. Veja em Alterações.")
            }
            if outcome.pulled > 0 || !outcome.conflicts.isEmpty { onPulled?() }
            done = true
        } catch GitHubError.offline {
            status = .offline
        } catch GitHubError.moved {
            status = .saved
            changed()
        } catch GitHubError.rateLimited(let seconds) {
            notBefore = Date().addingTimeInterval(TimeInterval(seconds))
            status = .failed(GitHubError.rateLimited(seconds: seconds).localizedDescription)
        } catch {
            status = .failed((error as? GitHubError)?.localizedDescription
                ?? (error is Vault.VaultError ? "Falta o código de recuperação neste aparelho." : "Não consegui gravar os arquivos."))
        }
        if status != .offline { await runMine() }
        await refreshPending()
        return done
    }

    /// Remove do repositório os arquivos privados, depois da confirmação. Devolve quantos saíram.
    public func removeExposed() async -> Int? {
        guard let engine else { return nil }
        do {
            let count = try await engine.removeExposed()
            status = .saved
            onPulled?()
            await refreshPending()
            return count
        } catch {
            status = .failed((error as? GitHubError)?.localizedDescription ?? "Não consegui remover os arquivos.")
            return nil
        }
    }

    /// A pessoa viu o aviso de conflito.
    public func clearConflicts() {
        conflicts = []
        if status == .conflict { status = held.isEmpty ? .saved : .held }
    }
}

/// Indicador discreto: Salvo, Enviando, Sem rede ou Conflito.
public struct SyncBadge: View {
    var themed = Themed()
    @ObservedObject private var sync: GitHubSync
    private let open: () -> Void

    public init(sync: GitHubSync, open: @escaping () -> Void) {
        self.sync = sync
        self.open = open
    }

    public var body: some View {
        if sync.status != .off || sync.needsToken {
            Button(action: open) {
                Label(sync.needsToken ? "Entrar no GitHub" : sync.status.title,
                      systemImage: sync.needsToken ? "key" : sync.status.symbol)
                    .font(.caption)
                    .foregroundStyle(sync.status == .conflict || sync.status == .held ? TLColor.warn : TLColor.faint)
                    .lineLimit(1)
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Formulário de conexão, igual no primeiro acesso e nas Configurações.
public struct GitHubConnectView: View {
    var themed = Themed()
    /// No primeiro acesso: título junto, e os botões presos embaixo, fora da rolagem.
    struct Onboarding {
        let skip: () -> Void
        let back: () -> Void
    }

    @ObservedObject private var sync: GitHubSync
    private let onboarding: Onboarding?
    private let connected: () -> Void
    @State private var repo = ""
    @State private var token = ""
    @State private var reference = ""
    @State private var remember = true
    @State private var error: String?
    @State private var busy = false
    @Environment(\.openURL) private var openURL

    public init(sync: GitHubSync, connected: @escaping () -> Void = {}) {
        self.sync = sync
        self.onboarding = nil
        self.connected = connected
    }

    init(sync: GitHubSync, onboarding: Onboarding, connected: @escaping () -> Void) {
        self.sync = sync
        self.onboarding = onboarding
        self.connected = connected
    }

    private static let newRepository = URL(string: "https://github.com/new?name=kuroe-agentes&visibility=private")!
    private static let newToken = URL(string: "https://github.com/settings/personal-access-tokens/new?name=Kuroe")!

    public var body: some View {
        Group {
            if let onboarding {
                PinnedFooter {
                    Text("Gaveta 1 de 2 · Agentes").font(.caption).foregroundStyle(TLColor.muted)
                    Text("Onde os agentes trabalham").font(.title2.weight(.bold))
                    Text("Eles leem tudo o que estiver neste repositório.").font(.callout).foregroundStyle(TLColor.muted)
                    form
                } footer: {
                    HStack(spacing: 10) {
                        Button("Usar sem GitHub", action: onboarding.skip).buttonStyle(AeliraButtonStyle(.quiet))
                        Spacer(minLength: 0)
                        Button("Voltar", action: onboarding.back).buttonStyle(AeliraButtonStyle())
                        actions
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    form
                    HStack(spacing: 10) {
                        Spacer(minLength: 0)
                        actions
                    }
                }
            }
        }
        .onAppear {
            repo = sync.repo ?? ""
            reference = sync.opReference
        }
    }

    @ViewBuilder private var form: some View {
        RepoFields(repo: $repo, token: $token, placeholder: "dono/kuroe-agentes",
                   newRepository: Self.newRepository, newToken: Self.newToken)
        Toggle("Lembrar neste aparelho (Chaveiro)", isOn: $remember).toggleStyle(.kuroe)
        if !remember {
            Text("Só nesta sessão: ao fechar o app, o token é esquecido.").font(.caption).foregroundStyle(TLColor.muted)
        }
        #if os(macOS)
        LabeledField(title: "Ou leia do 1Password (opcional)") { TextField("op://Cofre/Item/token", text: $reference) }
        #endif
        if let code = sync.deviceCode {
            Text("Digite no GitHub: \(code.userCode)").font(.title3.monospaced().weight(.bold)).textSelection(.enabled)
        }
        if let error { Text(error).font(.callout).foregroundStyle(TLColor.warn) }
    }

    @ViewBuilder private var actions: some View {
        if GitHubSync.clientID != nil {
            Button("Entrar com o GitHub") {
                run { await sync.signIn(repo: repo, remember: remember) { openURL($0) } }
            }
            .buttonStyle(AeliraButtonStyle())
            .disabled(busy)
        }
        Button(busy ? "Conectando…" : "Conectar") { run { await connect() } }
            .buttonStyle(AeliraButtonStyle(filled: true))
            .disabled(busy)
    }

    private func connect() async -> String? {
        #if os(macOS)
        if token.isEmpty, !reference.isEmpty { return await sync.connect(repo: repo, reference: reference) }
        #endif
        return await sync.connect(repo: repo, token: token, remember: remember)
    }

    private func run(_ action: @escaping () async -> String?) {
        busy = true
        error = nil
        Task {
            error = await action()
            busy = false
            if error == nil {
                token = ""
                connected()
            }
        }
    }
}
#endif
