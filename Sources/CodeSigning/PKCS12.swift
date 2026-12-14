import Security
import Foundation

extension OSStatus {
    func toString() -> String {
        let raw = SecCopyErrorMessageString(self, nil)
        guard let raw else { return "An unknown error occured (\(self))"}
        return raw as String
    }
}

struct PKCS12 {
    private init() {}

    static func extractIdentity(fromP12Bytes p12Bytes: Data, password: String) throws -> SecIdentity {
        let options = [
            kSecImportExportPassphrase as String: password
        ]

        var rawItems: CFArray?
        let status = SecPKCS12Import(
            p12Bytes as CFData,
            options as CFDictionary,
            &rawItems
        )

        guard status == errSecSuccess else { throw CodeSignerError.importFailed(status.toString()) }

        guard let items = rawItems as? [[String: Any]],
              let first = items.first,
              let value = first[kSecImportItemIdentity as String] else {
            throw CodeSignerError.importFailed("Identity was nil")
        }
        return value as! SecIdentity
    }
}
