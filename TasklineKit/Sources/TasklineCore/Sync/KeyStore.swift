import Foundation
#if canImport(Security)
import Security
#endif
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif

/// O código de recuperação no Chaveiro (é dele que sai a chave). Vai pelo Chaveiro do iCloud quando o
/// sistema deixa; com assinatura local (ad-hoc) ele recusa, e aí a chave fica só neste aparelho.
public enum KeyStore {
    public enum Saved: Equatable, Sendable {
        case synced
        case thisDevice
        case failed(Int32)
    }

    #if canImport(Security)
    private static func query(synced: Bool) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "app.kuroe.cofre",
                                    kSecAttrAccount as String: synced ? "codigo-icloud" : "codigo"]
        if synced { query[kSecAttrSynchronizable as String] = true }
        return query
    }

    private static func read(synced: Bool) -> String? {
        var request = query(synced: synced)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// O código guardado e se ele vai para os outros aparelhos.
    public static func load() -> (code: String?, synced: Bool) {
        if let code = read(synced: true) { return (code, true) }
        return (read(synced: false), false)
    }

    private static func add(_ code: String, synced: Bool) -> OSStatus {
        SecItemDelete(query(synced: synced) as CFDictionary)
        var item = query(synced: synced)
        item[kSecValueData as String] = Data(code.utf8)
        #if os(iOS)
        // depois do primeiro desbloqueio: um Atalho consegue gravar com a tela apagada
        item[kSecAttrAccessible as String] = synced
            ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #endif
        return SecItemAdd(item as CFDictionary, nil)
    }

    /// Grava e lê de volta.
    public static func save(_ code: String) -> Saved {
        if add(code, synced: true) == errSecSuccess, read(synced: true) == code { return .synced }
        let status = add(code, synced: false)
        if status == errSecSuccess, read(synced: false) == code { return .thisDevice }
        return .failed(status)
    }

    /// Só a cópia deste aparelho: apagar a do iCloud tiraria a chave dos outros.
    public static func clear() { SecItemDelete(query(synced: false) as CFDictionary) }
    #else
    public static func load() -> (code: String?, synced: Bool) { (nil, false) }
    public static func save(_ code: String) -> Saved { .failed(-4) }
    public static func clear() {}
    #endif

    public enum Auth: Equatable, Sendable {
        case ok, cancelled
        /// O aparelho não tem senha nem biometria.
        case unavailable
    }

    /// Touch ID, Face ID ou a senha do aparelho, antes de mostrar o código.
    public static func authenticate(_ reason: String) async -> Auth {
        #if canImport(LocalAuthentication)
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return .unavailable }
        let ok = (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
        return ok ? .ok : .cancelled
        #else
        return .unavailable
        #endif
    }
}
