import Foundation
import RSD

struct PairedDeviceInfo: Codable, Equatable {
    var name: String
    var model: String
    var udid: String
}

enum PairingStore {
    private static func directory(for destination: InstallationDestination) -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return destination == .thisDevice ? documents : documents.appendingPathComponent("Other Device")
    }

    static func pairingFileURL(for destination: InstallationDestination) -> URL {
        directory(for: destination).appendingPathComponent("rppairing.plist")
    }

    private static func deviceInfoURL(for destination: InstallationDestination) -> URL {
        directory(for: destination).appendingPathComponent("device.plist")
    }

    static func hasPairing(for destination: InstallationDestination) -> Bool {
        pairedDevice(for: destination) != nil
    }

    static func pairedDevice(for destination: InstallationDestination) -> PairedDeviceInfo? {
        guard FileManager.default.fileExists(atPath: pairingFileURL(for: destination).path),
              let data = try? Data(contentsOf: deviceInfoURL(for: destination)) else { return nil }
        return try? PropertyListDecoder().decode(PairedDeviceInfo.self, from: data)
    }

    static func save(pairingFile: RPPairingFile, info: PairedDeviceInfo, for destination: InstallationDestination) throws {
        try FileManager.default.createDirectory(at: directory(for: destination), withIntermediateDirectories: true)
        try pairingFile.write(to: pairingFileURL(for: destination))
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        try encoder.encode(info).write(to: deviceInfoURL(for: destination), options: .atomic)
    }
}
