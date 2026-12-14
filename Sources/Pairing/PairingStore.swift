import Foundation
import RSDCore

struct PairedDeviceInfo: Codable, Equatable {
    var name: String
    var model: String
    var udid: String
}

enum PairingStore {
    static var directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    static var pairingFileURL: URL { directory.appendingPathComponent("rppairing.plist") }
    static var deviceInfoURL: URL { directory.appendingPathComponent("device.plist") }

    static var hasPairing: Bool {
        FileManager.default.fileExists(atPath: pairingFileURL.path) && deviceInfo != nil
    }

    static var deviceInfo: PairedDeviceInfo? {
        guard let data = try? Data(contentsOf: deviceInfoURL) else { return nil }
        return try? PropertyListDecoder().decode(PairedDeviceInfo.self, from: data)
    }

    static func save(_ device: PairedDevice) throws {
        let info = PairedDeviceInfo(name: device.name, model: device.model, udid: device.udid)
        try save(pairingFile: device.pairingFile, info: info)
    }

    static func save(pairingFile: RPPairingFile, info: PairedDeviceInfo) throws {
        try pairingFile.write(to: pairingFileURL)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        try encoder.encode(info).write(to: deviceInfoURL, options: .atomic)
    }

    static func loadPairingFile() throws -> RPPairingFile {
        try RPPairingFile(at: pairingFileURL)
    }

    static func deviceAltIRK() -> Data? {
        deviceAltIRK(from: pairingFileURL)
    }

    static func deviceAltIRK(from url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return plist["alt_irk"] as? Data
    }

    static func remove() {
        try? FileManager.default.removeItem(at: pairingFileURL)
        try? FileManager.default.removeItem(at: deviceInfoURL)
    }
}
