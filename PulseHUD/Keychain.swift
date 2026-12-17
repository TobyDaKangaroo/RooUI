#if os(macOS)
import Foundation
import Security

/// One secret kept in the macOS Keychain.
nonisolated struct KeychainSecret: Sendable {
    var service: String
    var account: String

    static let canvasToken = KeychainSecret(service: (Bundle.main.bundleIdentifier ?? "PulseHUD") + ".canvas", account: "access-token")

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    func read() -> String? {
        var request = query
        request[kSecReturnData] = true
        request[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// When the secret was last written.
    func savedDate() -> Date? {
        var request = query
        request[kSecReturnAttributes] = true
        request[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let attributes = result as? [CFString: Any] else { return nil }
        return attributes[kSecAttrModificationDate] as? Date
    }

    @discardableResult
    func save(_ secret: String) -> Bool {
        let value: [CFString: Any] = [kSecValueData: Data(secret.utf8)]
        var status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(value) { _, new in new } as CFDictionary, nil)
        }
        return status == errSecSuccess
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
#endif
