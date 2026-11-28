import Foundation
import Security

/// Keeps the DeepL API key in the login Keychain.
enum KeychainStore {
    private static let service = "com.cctranslate.app"
    private static let account = "deepl-api-key"

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func readDeepLKey() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func saveDeepLKey(_ key: String) -> Bool {
        deleteDeepLKey()
        var query = baseQuery
        query[kSecValueData as String] = Data(key.utf8)
        query[kSecAttrLabel as String] = "CCTranslate DeepL API key"
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func deleteDeepLKey() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}
