import Foundation
import os
import RSDCore
import RSDServices

let installLog = Logger(subsystem: "com.playloader.playloader", category: "install")

enum SideStorePairing {
    // SideStore migrates this legacy name on launch and switches itself to RPPairing.
    static let fileName = "ALTPairingFile.mobiledevicepairing"

    /// The folder inside the app's Documents where SideStore keeps its own Documents, or nil for other apps.
    static func documentsFolder(for app: URL) -> String? {
        let fileManager = FileManager.default
        // LiveContainer runs its built-in SideStore with Documents/SideStore as its home folder.
        if fileManager.fileExists(atPath: app.appendingPathComponent("Frameworks/SideStoreApp.framework").path) {
            return "SideStore/Documents"
        }
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let identifier = plist["CFBundleIdentifier"] as? String else {
            return nil
        }
        let base = "com.SideStore.SideStore"
        return identifier == base || identifier.hasPrefix(base + ".") ? "" : nil
    }

    static func place(on device: RemoteDevice, bundleIdentifier: String, folder: String) async throws {
        let contents = try Data(contentsOf: PairingStore.pairingFileURL)
        let houseArrest = try await device.connect(to: HouseArrestService.self)
        let documents = try await houseArrest.vendDocuments(bundleIdentifier: bundleIdentifier)
        defer { documents.close() }

        var path = "/Documents"
        for component in folder.split(separator: "/") {
            path += path.isEmpty ? String(component) : "/" + component
            try? await documents.makeDirectory(at: path)
        }
        let target = path.isEmpty ? fileName : "\(path)/\(fileName)"
        let handle = try await documents.openFile(at: target, mode: .writeTruncate)
        try await handle.write(contents)
        try await handle.close()
    }
}
