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
        Keychain.load(service, teamID).flatMap { try? PropertyListDecoder().decode(SigningIdentity.self, from: $0) }
    }

    static func save(_ identity: SigningIdentity) throws {
        let status = Keychain.save(try PropertyListEncoder().encode(identity), service, identity.teamID)
        guard status == errSecSuccess else { throw ProvisioningError.keychain(status) }
    }

    static func remove(teamID: String) {
        Keychain.remove(service, teamID)
    }
}
