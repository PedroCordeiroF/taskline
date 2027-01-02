import Foundation

/// O que falta para ligar o segundo repositório ("Seu").
public enum MineCheck: Equatable, Sendable {
    case failed(String)
    /// O token dos agentes também abre este repositório.
    case shared
    /// Não deu para conferir o acesso dos agentes: nunca conta como aprovado.
    case unverified
    /// Repositório sem cofre: criar a chave e mostrar o código.
    case newKey(String)
    /// Já há um cofre (aqui ou lá) e este aparelho não tem a chave.
    case needsKey
    /// A chave guardada abre tudo.
    case ready(String)
}

enum CofreSetup {
    static func sameRepo(_ a: RepoRef, _ b: RepoRef) -> Bool { a.description.lowercased() == b.description.lowercased() }

    static func check(repo: String, token: String, agents: String?, agentsToken: String?, allowShared: Bool,
                      savedCode: String?, root: URL, transport: @escaping HTTPTransport = HTTP.live) async -> MineCheck {
        guard let ref = RepoRef(repo) else { return .failed("Escreva o repositório como dono/nome.") }
        let other = agents.flatMap(RepoRef.init)
        if let other, sameRepo(ref, other) {
            return .failed("Este é o repositório dos agentes. Use outro só para as suas notas.")
        }
        guard !token.isEmpty else { return .failed("Cole o token do GitHub.") }
        let api = GitHubAPI(repo: ref, token: token, transport: transport)
        let holds: Bool
        do {
            let info = try await api.info()
            if info.permissions?.push == false { throw GitHubError.forbidden }
            if !info.isPrivate { return .failed("Este repositório é público. Use um privado para as suas notas.") }
            holds = try await CofreSync.holdsVault(api: api)
        } catch {
            return .failed((error as? GitHubError)?.localizedDescription ?? "Não consegui conferir o repositório.")
        }
        if !allowShared, other != nil {
            guard let agentsToken else { return .unverified }
            do {
                _ = try await GitHubAPI(repo: ref, token: agentsToken, transport: transport).info()
                return .shared
            } catch GitHubError.notFound, GitHubError.forbidden, GitHubError.unauthorized {
                // é o esperado: o token dos agentes não chega aqui
            } catch {
                return .unverified
            }
        }
        if let savedCode, let key = CofreKey(code: savedCode), Cofre.fits(key, root: root),
           (try? await CofreSync.accepts(key, api: api)) == true {
            return .ready(key.code)
        }
        return holds || Cofre.exists(root) ? .needsKey : .newKey(CofreKey.generate().code)
    }

    /// `nil` quando o código abre o que está neste aparelho e no repositório.
    static func verify(code: String, repo: RepoRef, token: String, root: URL,
                       transport: @escaping HTTPTransport = HTTP.live) async -> String? {
        guard let key = CofreKey(code: code) else { return "Confira o código: algum caractere está errado." }
        let wrong = "Este código não abre \(repo). Use o que foi gerado quando você ligou este repositório."
        guard Cofre.fits(key, root: root) else { return wrong }
        do {
            return try await CofreSync.accepts(key, api: GitHubAPI(repo: repo, token: token, transport: transport)) ? nil : wrong
        } catch {
            return (error as? GitHubError)?.localizedDescription ?? "Não consegui conferir o repositório."
        }
    }
}
