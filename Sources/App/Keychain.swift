import Foundation
import Security

enum Keychain {
    static func load(_ service: String, _ account: String) -> Data? {
        var search = query(service, account)
        search[kSecReturnData] = true
        search[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    @discardableResult
    static func save(_ data: Data, _ service: String, _ account: String) -> OSStatus {
        remove(service, account)
        var item = query(service, account)
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil)
    }

    static func remove(_ service: String, _ account: String) {
        SecItemDelete(query(service, account) as CFDictionary)
    }

    private static func query(_ service: String, _ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }
}
