import Foundation
import RSDCore
import RSDServices

enum SideStorePairing {
    static let fileName = "ALTPairingFile.mobiledevicepairing"

    static func documentsFolder(for app: URL) -> String? {
        let fileManager = FileManager.default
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
        Log.add("starting house arrest", .install)
        let houseArrest = try await device.connect(to: HouseArrestService.self)
        let documents = try await houseArrest.vendDocuments(bundleIdentifier: bundleIdentifier)
        Log.add("house arrest vended documents", .install)
        defer { documents.close() }

        var path = "/Documents"
        for component in folder.split(separator: "/") {
            path += path.isEmpty ? String(component) : "/" + component
            try? await documents.makeDirectory(at: path)
        }
        let target = "\(path)/\(fileName)"
        Log.add("writing \(target), \(contents.count) bytes", .install)
        let handle = try await documents.openFile(at: target, mode: .writeTruncate)
        try await handle.write(contents)
        try await handle.close()
    }
}
