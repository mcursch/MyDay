import Foundation
import Security

/// The dashboard's write token stays in the iOS Keychain, not UserDefaults or source control.
enum TokenVault {
    private static let service = "com.mcursch.myday.mobile"
    private static let account = "write-token"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read() -> String? {
        var attributes = query
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(attributes as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String) throws {
        guard let data = token.data(using: .utf8) else { throw VaultError.couldNotSave }
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemDelete(query as CFDictionary)
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else { throw VaultError.couldNotSave }
    }

    static func clear() {
        SecItemDelete(query as CFDictionary)
    }

    enum VaultError: LocalizedError {
        case couldNotSave
        var errorDescription: String? { "Could not store the token securely on this device." }
    }
}
