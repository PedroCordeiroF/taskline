import Foundation
#if canImport(CryptoKit)
import CryptoKit
/// O módulo tem o próprio `SHA256` (conferência de download); aqui vale o do sistema.
private typealias Digest256 = CryptoKit.SHA256
#else
import Crypto
private typealias Digest256 = Crypto.SHA256
#endif

/// A chave do cofre. Há um segredo só: o código de recuperação. A chave AES-256 e a chave dos nomes saem
/// dele por HKDF-SHA256, então guardar o código é guardar tudo, e nada cifrado precisa ir para o GitHub.
///
/// Código: 24 caracteres Crockford Base32, em grupos de 4. São 22 sorteados (110 bits) e 2 de conferência.
public struct CofreKey: Sendable {
    public let code: String
    private let cipher: SymmetricKey
    private let naming: SymmetricKey

    static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let randomCount = 22

    public init?(code text: String) {
        guard let code = Self.normalize(text) else { return nil }
        self.code = code
        let seed = SymmetricKey(data: Data(code.utf8))
        func derive(_ use: String) -> SymmetricKey {
            HKDF<Digest256>.deriveKey(inputKeyMaterial: seed, salt: Data("app.kuroe.cofre".utf8),
                                   info: Data(use.utf8), outputByteCount: 32)
        }
        cipher = derive("cifra-v1")
        naming = derive("nomes-v1")
    }

    /// Um cofre novo.
    public static func generate() -> CofreKey {
        var random = SystemRandomNumberGenerator()
        // 32 divide 2^64: sortear o índice não favorece nenhum caractere
        let body = String((0..<randomCount).map { _ in alphabet[Int.random(in: 0..<32, using: &random)] })
        return CofreKey(code: body + check(body))!
    }

    private static func check(_ body: String) -> String {
        let digest = Array(Digest256.hash(data: Data(body.utf8)))
        let bits = Int(digest[0]) << 8 | Int(digest[1])
        return String([alphabet[bits >> 11], alphabet[(bits >> 6) & 31]])
    }

    /// Aceita minúsculas, espaços e sem hífens; O vira 0, I e L viram 1. `nil` quando algum caractere está errado.
    public static func normalize(_ text: String) -> String? {
        let clean = text.uppercased().compactMap { c -> Character? in
            if c == "-" || c.isWhitespace { return nil }
            if c == "O" { return "0" }
            return c == "I" || c == "L" ? "1" : c
        }
        guard clean.count == randomCount + 2, clean.allSatisfy(alphabet.contains) else { return nil }
        let body = String(clean.prefix(randomCount))
        return check(body) == String(clean.suffix(2)) ? String(clean) : nil
    }

    /// `XXXX-XXXX-XXXX` em duas linhas, como na tela.
    public var formatted: String {
        let groups = stride(from: 0, to: code.count, by: 4).map { i in
            String(Array(code)[i..<min(i + 4, code.count)])
        }
        return groups.prefix(3).joined(separator: "-") + "\n" + groups.dropFirst(3).joined(separator: "-")
    }

    /// Nome sem significado para um caminho (HMAC-SHA256).
    public func name(for path: String) -> String {
        HMAC<Digest256>.authenticationCode(for: Data(path.precomposedStringWithCanonicalMapping.utf8), using: naming)
            .prefix(20).map { String(format: "%02x", $0) }.joined()
    }

    /// AES-256-GCM com nonce aleatório de 12 bytes; `context` é autenticado junto.
    func seal(_ data: Data, context: String) throws -> Data {
        let box = try AES.GCM.seal(data, using: cipher, authenticating: Data(context.utf8))
        guard let combined = box.combined else { throw CocoaError(.coderInvalidValue) }
        return combined
    }

    func open(_ data: Data, context: String) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: cipher, authenticating: Data(context.utf8))
    }

    /// Um arquivo trancado: o caminho e o conteúdo, cifrados em separado.
    /// `[4 bytes: tamanho do cabeçalho][caminho, preso ao nome][conteúdo, preso ao caminho]`.
    func pack(_ content: Data, path: String) throws -> Data {
        let head = try seal(Data(path.utf8), context: name(for: path))
        var out = Data()
        withUnsafeBytes(of: UInt32(head.count).bigEndian) { out.append(contentsOf: $0) }
        out.append(head)
        out.append(try seal(content, context: path))
        return out
    }

    private func split(_ blob: Data) -> (head: Data, body: Data)? {
        let bytes = Data(blob)
        guard bytes.count > 4 else { return nil }
        let length = bytes.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        guard length > 0, length <= bytes.count - 4 else { return nil }
        return (bytes.subdata(in: 4..<(4 + length)), bytes.subdata(in: (4 + length)..<bytes.count))
    }

    /// O caminho de um arquivo trancado que está guardado com o nome `name`; trocar de lugar é detectado.
    func path(in blob: Data, named name: String) -> String? {
        guard let parts = split(blob), let data = try? open(parts.head, context: name),
              let path = String(data: data, encoding: .utf8), self.name(for: path) == name else { return nil }
        return path
    }

    func content(in blob: Data, path: String) -> Data? {
        split(blob).flatMap { try? open($0.body, context: path) }
    }
}
