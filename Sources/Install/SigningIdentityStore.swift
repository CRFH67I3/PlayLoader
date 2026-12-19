import Foundation
import Security

struct SigningIdentity: Codable {
    var teamID: String
    var certificateID: String
    var p12: Data
    var password: String

    var isUnreadable: Bool {
        var items: CFArray?
        let options = [kSecImportExportPassphrase as String: password] as CFDictionary
        return SecPKCS12Import(p12 as CFData, options, &items) == errSecAuthFailed
    }
}

enum SigningIdentityStore {
    private static let service = "com.playloader.playloader.signing"

    static func load(teamID: String) -> SigningIdentity? {
        var query = baseQuery(teamID)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? PropertyListDecoder().decode(SigningIdentity.self, from: data)
    }

    static func save(_ identity: SigningIdentity) throws {
        let data = try PropertyListEncoder().encode(identity)
        SecItemDelete(baseQuery(identity.teamID) as CFDictionary)
        var item = baseQuery(identity.teamID)
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw ProvisioningError.keychain(status) }
    }

    static func remove(teamID: String) {
        SecItemDelete(baseQuery(teamID) as CFDictionary)
    }

    private static func baseQuery(_ teamID: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: teamID]
    }
}
