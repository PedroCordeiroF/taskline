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

    public static func load() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public static func save(_ token: String) -> Bool {
        clear()
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    public static func clear() { SecItemDelete(query as CFDictionary) }
    #else
    public static func load() -> String? { nil }
    @discardableResult public static func save(_ token: String) -> Bool { false }
    public static func clear() {}
    #endif
}
