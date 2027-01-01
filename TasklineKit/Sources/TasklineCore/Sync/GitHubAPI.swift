import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPReply: Sendable {
    public var status: Int
    public var body: Data
    /// Nomes em minúsculas.
    public var headers: [String: String]
    public init(status: Int, body: Data = Data(), headers: [String: String] = [:]) {
        self.status = status
        self.body = body
        self.headers = headers
    }
}

public typealias HTTPTransport = @Sendable (URLRequest) async throws -> HTTPReply

public enum HTTP {
    /// Sem cache nem cookies: nada da conversa com o GitHub fica em disco.
    public static let live: HTTPTransport = { request in
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        var headers: [String: String] = [:]
        for (key, value) in http?.allHeaderFields ?? [:] { headers["\(key)".lowercased()] = "\(value)" }
        return HTTPReply(status: http?.statusCode ?? 0, body: data, headers: headers)
    }
}

/// Mensagens para a tela. Nunca levam o token nem a resposta crua do servidor.
public enum GitHubError: Error, Equatable, LocalizedError {
    case offline
    case unauthorized
    case forbidden
    case notFound
    case rateLimited(seconds: Int)
    /// O branch andou enquanto enviávamos.
    case moved
    case tooLarge
    case server(Int)

    public var errorDescription: String? {
        switch self {
        case .offline: return "Sem rede. Suas mudanças estão salvas no aparelho."
        case .unauthorized: return "O GitHub recusou o token. Ele pode ter vencido."
        case .forbidden: return "O token não tem permissão de escrita (Contents) neste repositório."
        case .notFound: return "Repositório não encontrado, ou o token não tem acesso a ele."
        case .rateLimited(let seconds): return "O GitHub pediu para esperar \(seconds) s."
        case .moved: return "O repositório mudou durante o envio. Vamos tentar de novo."
        case .tooLarge: return "O repositório é grande demais para sincronizar."
        case .server(let code): return "O GitHub respondeu com erro \(code)."
        }
    }
}

/// `dono/nome`, aceitando também o endereço colado.
public struct RepoRef: Equatable, Sendable, CustomStringConvertible {
    public let owner: String
    public let name: String
    public var description: String { owner + "/" + name }

    public init?(_ text: String) {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://github.com/", "http://github.com/", "git@github.com:", "github.com/"] where value.hasPrefix(prefix) {
            value.removeFirst(prefix.count)
        }
        if value.hasSuffix("/") { value.removeLast() }
        if value.hasSuffix(".git") { value.removeLast(4) }
        let parts = value.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard parts.count == 2, parts.allSatisfy({
            !$0.isEmpty && $0 != "." && $0 != ".." && $0.unicodeScalars.allSatisfy(allowed.contains)
        }) else { return nil }
        owner = parts[0]
        name = parts[1]
    }
}

/// Só as chamadas que a sincronização usa (API REST "Git Data" e uma consulta de histórico). Nunca força o branch.
public struct GitHubAPI: Sendable {
    public let repo: RepoRef
    private let token: String
    private let transport: HTTPTransport

    public init(repo: RepoRef, token: String, transport: @escaping HTTPTransport = HTTP.live) {
        self.repo = repo
        self.token = token
        self.transport = transport
    }

    public struct Info: Decodable, Sendable {
        public struct Permissions: Decodable, Sendable { public var push: Bool }
        public var defaultBranch: String
        public var isPrivate: Bool
        public var permissions: Permissions?
        enum CodingKeys: String, CodingKey { case defaultBranch = "default_branch", isPrivate = "private", permissions }
    }

    struct Object: Decodable { var sha: String }
    private struct Ref: Decodable { var object: Object }
    private struct Commit: Decodable { var tree: Object }
    private struct Blob: Decodable { var content: String }
    private struct Tree: Decodable {
        struct Entry: Decodable { var path: String; var type: String; var sha: String? }
        var tree: [Entry]
        var truncated: Bool
    }

    public func info() async throws -> Info { try decode(await send("GET", "")) }

    /// `nil` quando o repositório ainda está vazio.
    public func head(_ branch: String) async throws -> String? {
        let reply = try await raw("GET", "/git/ref/heads/" + escaped(branch))
        if reply.status == 404 || reply.status == 409 { return nil }
        let ref: Ref = try decode(check(reply))
        return ref.object.sha
    }

    public func treeSHA(of commit: String) async throws -> String {
        let value: Commit = try decode(await send("GET", "/git/commits/" + commit))
        return value.tree.sha
    }

    /// Caminho → sha de todos os arquivos.
    public func files(tree: String) async throws -> [String: String] {
        let value: Tree = try decode(await send("GET", "/git/trees/\(tree)?recursive=1"))
        if value.truncated { throw GitHubError.tooLarge }
        var out: [String: String] = [:]
        for entry in value.tree where entry.type == "blob" { out[entry.path] = entry.sha }
        return out
    }

    /// Uma versão do arquivo no histórico. `blob` nulo: aquele commit apagou o arquivo.
    public struct Version: Equatable, Sendable {
        public var date: Date
        public var blob: String?
    }

    /// Arquivos por consulta de histórico.
    static let historyBatch = 20

    /// Últimas versões de cada arquivo, da mais nova para a mais velha. Uma única chamada (GraphQL) para
    /// cada `historyBatch` arquivos; a API REST de commits não devolve o sha do conteúdo.
    public func history(_ paths: [String], from head: String, limit: Int = 30) async throws -> [String: [Version]] {
        struct Reply: Decodable {
            struct Node: Decodable {
                struct File: Decodable { var oid: String? }
                var committedDate: String
                var file: File?
            }
            struct History: Decodable { var nodes: [Node] }
            struct Repository: Decodable { var object: [String: History]? }
            struct Payload: Decodable { var repository: Repository? }
            struct Failure: Decodable { var type: String? }
            var data: Payload?
            var errors: [Failure]?
        }
        var out: [String: [Version]] = [:]
        let dates = ISO8601DateFormatter()
        for start in stride(from: 0, to: paths.count, by: Self.historyBatch) {
            let batch = Array(paths[start..<min(start + Self.historyBatch, paths.count)])
            var variables: [String: Any] = ["owner": repo.owner, "name": repo.name, "head": head]
            var declared = "", fields = ""
            for (i, path) in batch.enumerated() {
                variables["p\(i)"] = path
                declared += ", $p\(i): String!"
                fields += " f\(i): history(first: \(limit), path: $p\(i)) { nodes { committedDate file(path: $p\(i)) { oid } } }"
            }
            let query = "query($owner: String!, $name: String!, $head: GitObjectID!\(declared)) { "
                + "repository(owner: $owner, name: $name) { object(oid: $head) { ... on Commit {\(fields) } } } }"
            let reply: Reply = try decode(await send("POST", "https://api.github.com/graphql",
                                                     ["query": query, "variables": variables]))
            if reply.errors?.contains(where: { $0.type == "RATE_LIMITED" }) == true {
                throw GitHubError.rateLimited(seconds: 60)
            }
            guard reply.errors == nil, let object = reply.data?.repository?.object else { throw GitHubError.server(200) }
            for (i, path) in batch.enumerated() {
                out[path] = (object["f\(i)"]?.nodes ?? []).compactMap { node in
                    dates.date(from: node.committedDate).map { Version(date: $0, blob: node.file?.oid) }
                }
            }
        }
        return out
    }

    public func blob(_ sha: String) async throws -> Data {
        let value: Blob = try decode(await send("GET", "/git/blobs/" + sha))
        guard let data = Data(base64Encoded: value.content, options: .ignoreUnknownCharacters) else {
            throw GitHubError.server(200)
        }
        return data
    }

    public func createBlob(_ data: Data) async throws -> String {
        let value: Object = try decode(await send("POST", "/git/blobs",
                                                  ["content": data.base64EncodedString(), "encoding": "base64"]))
        return value.sha
    }

    /// `sha` nulo apaga o arquivo.
    public func createTree(base: String, entries: [(path: String, sha: String?)]) async throws -> String {
        let list: [[String: Any]] = entries.map {
            ["path": $0.path, "mode": "100644", "type": "blob", "sha": $0.sha.map { $0 as Any } ?? NSNull()]
        }
        let value: Object = try decode(await send("POST", "/git/trees", ["base_tree": base, "tree": list]))
        return value.sha
    }

    public func createCommit(_ message: String, tree: String, parent: String) async throws -> String {
        let value: Object = try decode(await send("POST", "/git/commits",
                                                  ["message": message, "tree": tree, "parents": [parent]]))
        return value.sha
    }

    public func move(_ branch: String, to commit: String) async throws {
        let reply = try await raw("PATCH", "/git/refs/heads/" + escaped(branch), ["sha": commit, "force": false])
        if reply.status == 409 || reply.status == 422 { throw GitHubError.moved }
        _ = try check(reply)
    }

    /// Só para o primeiro arquivo de um repositório vazio, onde a Git Data API não funciona.
    public func createFirstFile(_ path: String, _ data: Data, message: String) async throws {
        _ = try await send("PUT", "/contents/" + escaped(path), ["message": message, "content": data.base64EncodedString()])
    }

    private func escaped(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
    }

    private func raw(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> HTTPReply {
        let address = path.hasPrefix("https://") ? path : "https://api.github.com/repos/\(repo.owner)/\(repo.name)\(path)"
        guard let url = URL(string: address) else {
            throw GitHubError.notFound
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Kuroe", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        do { return try await transport(request) } catch { throw GitHubError.offline }
    }

    private func check(_ reply: HTTPReply) throws -> Data {
        switch reply.status {
        case 200..<300: return reply.body
        case 401: throw GitHubError.unauthorized
        case 403, 429:
            if let wait = reply.headers["retry-after"].flatMap(Int.init) { throw GitHubError.rateLimited(seconds: wait) }
            if reply.status == 429 || reply.headers["x-ratelimit-remaining"] == "0" {
                throw GitHubError.rateLimited(seconds: 60)
            }
            throw GitHubError.forbidden
        case 404: throw GitHubError.notFound
        default: throw GitHubError.server(reply.status)
        }
    }

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> Data {
        try check(await raw(method, path, body))
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw GitHubError.server(200) }
    }
}
