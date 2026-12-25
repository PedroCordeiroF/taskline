import Foundation

public enum SendError: Error, Equatable, Sendable {
    /// Sem rede ou servidor fora: tentar de novo depois.
    case unavailable
    /// Sessão vencida: pedir login.
    case unauthorized
    /// O banco recusou: tentar de novo não adianta.
    case rejected(String)
}

public protocol MutationSender: Sendable {
    /// Devolve o id criado pelo banco, quando houver.
    func send(_ mutation: Mutation) async throws -> UUID?
}

/// Fila em disco: o que foi feito sem internet sobe depois, na ordem.
public actor SyncEngine {
    public struct Result: Sendable {
        public var sent = 0
        public var rejected: [String] = []
        public var stoppedBy: SendError?
    }

    private let file: URL?
    private var queue: [Mutation]
    private var flushing = false

    public init(file: URL?) {
        self.file = file
        if let file, let data = try? Data(contentsOf: file),
           let saved = try? TLJSON.decoder.decode([Mutation].self, from: data) {
            queue = saved
        } else {
            queue = []
        }
    }

    public var pending: [Mutation] { queue }

    public func enqueue(_ mutation: Mutation) {
        queue.append(mutation)
        save()
    }

    public func clear() {
        queue = []
        save()
    }

    public func flush(using sender: MutationSender) async -> Result {
        var result = Result()
        if flushing { return result }
        flushing = true
        defer { flushing = false }
        while let mutation = queue.first {
            do {
                let serverID = try await sender.send(mutation)
                queue.removeFirst()
                if let serverID, let local = mutation.localTaskID, serverID != local {
                    queue = queue.map { $0.replacingID(local, with: serverID) }
                }
                result.sent += 1
            } catch let error as SendError {
                if case .rejected(let message) = error {
                    queue.removeFirst()
                    result.rejected.append(message)
                } else {
                    result.stoppedBy = error
                    break
                }
            } catch {
                result.stoppedBy = .unavailable
                break
            }
            save()
        }
        save()
        return result
    }

    private func save() {
        guard let file, let data = try? TLJSON.encoder.encode(queue) else { return }
        PrivateFile.write(data, to: file)
    }
}

/// Arquivo só do usuário (0600), fora do repositório.
public enum PrivateFile {
    public static func write(_ data: Data, to url: URL) {
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
