import Foundation

public struct ProvisioningProfile {
    public let data: Data
    public let name: String
    public let teamIdentifier: String?
    public let entitlements: [String: Any]
    public let devices: [String]
    public let expirationDate: Date?

    public init(data: Data) throws {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else {
            throw CodeSignerError.invalidProfile
        }
        self.data = data
        self.name = plist["Name"] as? String ?? ""
        self.teamIdentifier = (plist["TeamIdentifier"] as? [String])?.first
        self.entitlements = entitlements
        self.devices = plist["ProvisionedDevices"] as? [String] ?? []
        self.expirationDate = plist["ExpirationDate"] as? Date
    }

    public var applicationIdentifier: String? {
        entitlements["application-identifier"] as? String
    }
}
