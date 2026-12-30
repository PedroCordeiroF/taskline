import Foundation
#if canImport(Security)
import Security
#endif

/// O token só é gravado quando a pessoa pede, e só no Chaveiro. Nunca em arquivo nem em preferências.
public enum TokenStore {
    #if canImport(Security)
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "app.taskline.github",
                                               kSecAttrAccount as String: "token"]

    /// Token e código do sistema. Quem chama mostra o código quando falha: nunca em silêncio.
    public static func load() -> (token: String?, status: Int32) {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return (nil, status) }
        return (String(data: data, encoding: .utf8), status)
    }

    /// Grava e lê de volta. Devolve 0 quando deu certo.
    public static func save(_ token: String) -> Int32 {
        clear()
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        #if os(iOS)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #endif
        var status = SecItemAdd(item as CFDictionary, nil)
        // item de uma versão anterior que o sistema não deixou apagar: tenta atualizar
        if status == errSecDuplicateItem {
            status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: Data(token.utf8)] as CFDictionary)
        }
        guard status == errSecSuccess else { return status }
        let saved = load()
        return saved.token == token ? errSecSuccess : (saved.status == errSecSuccess ? errSecDecode : saved.status)
    }

    public static func clear() { SecItemDelete(query as CFDictionary) }

    public static func describe(_ status: Int32) -> String {
        let text = SecCopyErrorMessageString(status, nil) as String? ?? "erro do sistema"
        return "\(text) (código \(status))"
    }
    #else
    public static func load() -> (token: String?, status: Int32) { (nil, -4) }
    public static func save(_ token: String) -> Int32 { -4 }
    public static func clear() {}
    public static func describe(_ status: Int32) -> String { "sem Chaveiro neste sistema (código \(status))" }
    #endif
}
