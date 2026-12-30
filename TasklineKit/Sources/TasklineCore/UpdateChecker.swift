import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Versão "1.2.3" (aceita "v1.2.3"). Sufixos como "-beta" são recusados.
public struct SemVer: Comparable, CustomStringConvertible, Sendable {
    public let major, minor, patch: Int

    public init?(_ text: String) {
        var body = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if body.first == "v" || body.first == "V" { body = body.dropFirst() }
        let parts = body.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(part) else { return nil }
            numbers.append(value)
        }
        while numbers.count < 3 { numbers.append(0) }
        (major, minor, patch) = (numbers[0], numbers[1], numbers[2])
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (a: SemVer, b: SemVer) -> Bool {
        (a.major, a.minor, a.patch) < (b.major, b.minor, b.patch)
    }
}

public struct AppRelease: Codable, Equatable, Sendable {
    public var version: String
    public var notes: String
    public var pageURL: URL
    public var zipURL: URL?
    public var checksumsURL: URL?
}

public enum UpdateError: LocalizedError, Equatable {
    case offline, rateLimited, invalidResponse, unsafeAddress, checksumMissing, checksumMismatch

    public var errorDescription: String? {
        switch self {
        case .offline: return "Não foi possível falar com o GitHub. Confira a internet."
        case .rateLimited: return "O GitHub pediu uma pausa. Tente de novo daqui a uma hora."
        case .invalidResponse: return "O GitHub respondeu de um jeito inesperado."
        case .unsafeAddress: return "O endereço da atualização não é do GitHub. Nada foi baixado."
        case .checksumMissing: return "A Release não traz a conferência do arquivo (SHA256SUMS.txt)."
        case .checksumMismatch: return "O arquivo baixado não confere com o publicado. Nada foi instalado."
        }
    }
}

/// Regras de endereço: só HTTPS e só servidores oficiais do GitHub.
public enum UpdateHosts {
    public static let download: Set<String> = [
        "github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com",
    ]
    public static let api: Set<String> = ["api.github.com"]

    public static func isSafe(_ url: URL, hosts: Set<String> = download) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return false }
        return hosts.contains(host)
    }

    /// O primeiro endereço precisa ser do repositório oficial; os redirecionamentos, só de host oficial.
    public static func isOfficial(_ url: URL, under folder: String) -> Bool {
        isSafe(url, hosts: ["github.com"])
            && url.path.hasPrefix("/\(UpdateChecker.repository)/releases/\(folder)/")
            && !url.pathComponents.contains("..")
    }
}

/// Segue no máximo 5 redirecionamentos, todos HTTPS e dentro da lista permitida.
public final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let hosts: Set<String>
    private let lock = NSLock()
    private var count = 0

    public init(hosts: Set<String>) { self.hosts = hosts }

    public func urlSession(_ session: URLSession, task: URLSessionTask,
                           willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                           completionHandler: @escaping (URLRequest?) -> Void) {
        lock.lock()
        count += 1
        let tooMany = count > 5
        lock.unlock()
        guard !tooMany, let url = request.url, UpdateHosts.isSafe(url, hosts: hosts) else {
            return completionHandler(nil)
        }
        completionHandler(request)
    }
}

public enum Checksums {
    /// Formato do `shasum -a 256`: "<64 hex>  <nome>". Nome repetido com valores diferentes é descartado.
    public static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var conflicts: Set<String> = []
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 2 else { continue }
            let hash = parts[0].lowercased()
            guard hash.count == 64, hash.allSatisfy({ $0.isHexDigit }) else { continue }
            var name = parts[1].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            if let old = result[name], old != hash { conflicts.insert(name) }
            result[name] = hash
        }
        conflicts.forEach { result[$0] = nil }
        return result
    }

    public static func verify(_ data: Data, named name: String, checksums: String) throws {
        guard let expected = parse(checksums)[name] else { throw UpdateError.checksumMissing }
        guard SHA256.hex(bytes: [UInt8](data)) == expected else { throw UpdateError.checksumMismatch }
    }
}

public struct UpdateChecker: Sendable {
    public static let repository = "PedroCordeiroF/taskline"
    public static let zipName = "taskline-macos.zip"
    public static let checksumsName = "SHA256SUMS.txt"
    public static let releasesPage = URL(string: "https://github.com/\(repository)/releases")!
    static let latest = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!

    public typealias Fetch = @Sendable (URLRequest) async throws -> (Data, Int)
    private let fetch: Fetch

    public init(fetch: @escaping Fetch = UpdateChecker.network) { self.fetch = fetch }

    public static let network: Fetch = { request in
        let session = URLSession(configuration: .ephemeral,
                                 delegate: RedirectGuard(hosts: UpdateHosts.api), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Nova versão, ou nil quando já está na mais recente (inclusive sem nenhuma Release publicada).
    public func check(current: String) async throws -> AppRelease? {
        var request = URLRequest(url: Self.latest, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("taskline", forHTTPHeaderField: "User-Agent")
        let data: Data
        let status: Int
        do { (data, status) = try await fetch(request) } catch { throw UpdateError.offline }
        switch status {
        case 200: return try Self.newer(than: current, in: data)
        case 404: return nil
        case 403, 429: throw UpdateError.rateLimited
        default: throw UpdateError.invalidResponse
        }
    }

    /// Checagem automática: no máximo uma vez por dia.
    public static func isDue(last: Date?, now: Date = Date()) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= 86_400 || last > now
    }

    public static func isNewer(_ version: String, than current: String) -> Bool {
        guard let a = SemVer(version), let b = SemVer(current) else { return false }
        return a > b
    }

    private struct Payload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let html_url: String
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]?
    }

    static func newer(than current: String, in data: Data) throws -> AppRelease? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { throw UpdateError.invalidResponse }
        guard payload.draft != true, payload.prerelease != true,
              let version = SemVer(payload.tag_name), isNewer(version.description, than: current) else { return nil }
        guard let page = URL(string: payload.html_url), UpdateHosts.isSafe(page, hosts: ["github.com"]) else {
            throw UpdateError.unsafeAddress
        }
        func asset(_ name: String) throws -> URL? {
            guard let found = payload.assets?.first(where: { $0.name == name }) else { return nil }
            guard let url = URL(string: found.browser_download_url),
                  UpdateHosts.isOfficial(url, under: "download") else { throw UpdateError.unsafeAddress }
            return url
        }
        return AppRelease(version: version.description, notes: shortNotes(payload.body ?? ""), pageURL: page,
                          zipURL: try asset(zipName), checksumsURL: try asset(checksumsName))
    }

    /// Até 5 linhas de texto simples, para caber no cartão.
    static func shortNotes(_ body: String) -> String {
        let lines = body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " #\t")).replacingOccurrences(of: "**", with: "") }
            .filter { !$0.isEmpty && !$0.hasPrefix("Full Changelog") && !$0.hasPrefix("<!--") }
        return String(lines.prefix(5).joined(separator: "\n").prefix(400))
    }
}

/// Script que troca o app depois que ele fecha. Fica aqui para ser testado também no Linux.
public enum UpdateScript {
    /// Argumentos: PID, app atual, app novo (no mesmo disco), pasta temporária, [comando que abre o app].
    public static let swap = #"""
    #!/bin/sh
    pid="$1"; app="$2"; new="$3"; work="$4"; opener="${5:-/usr/bin/open}"
    bak="$app.$pid.bak"
    i=0
    while kill -0 "$pid" 2>/dev/null; do
      i=$((i + 1))
      if [ "$i" -gt 300 ]; then rm -rf "$new" "$work"; exit 1; fi
      sleep 0.1
    done
    if [ ! -d "$new" ] || ! mv "$app" "$bak"; then
      rm -rf "$new" "$work"; "$opener" "$app"; exit 1
    fi
    if mv "$new" "$app" && "$opener" "$app"; then
      rm -rf "$bak" "$work"; exit 0
    fi
    rm -rf "$app" "$new"
    mv "$bak" "$app"
    rm -rf "$work"
    "$opener" "$app"
    exit 1
    """#
}

/// Acha o app dentro do pacote baixado, seja qual for o nome: trocar a marca não quebra a atualização.
public enum UpdateBundle {
    public static func find(in folder: URL) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return items.filter { $0.hasSuffix(".app") && !$0.hasPrefix(".") }.sorted().first
            .map { folder.appendingPathComponent($0) }
    }
}
