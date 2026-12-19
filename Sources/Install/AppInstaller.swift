import Foundation
import RSD
import ZIPFoundation

enum AppInstallerError: LocalizedError {
    case noApp
    case notSigned
    case uploadStalled(String, InstallationDestination)

    var errorDescription: String? {
        switch self {
        case .noApp:
            "This is not an .ipa file"
        case .notSigned:
            "You need to sign in to install this app"
        case .uploadStalled(let file, .thisDevice):
            "The upload stopped responding at \(file). Turn the VPN off and on, then try again."
        case .uploadStalled(let file, .otherDevice):
            "The upload stopped responding at \(file). Keep both devices unlocked and on the same Wi-Fi, then try again."
        }
    }
}

enum InstallStep: Int, CaseIterable {
    case download
    case unpack
    case sign
    case upload
    case install

    var title: String {
        switch self {
        case .download: "Download"
        case .unpack: "Unpack"
        case .sign: "Sign"
        case .upload: "Upload"
        case .install: "Install"
        }
    }
}

struct InstallProgress: Equatable {
    var step: InstallStep
    var fraction: Double
    var detail: String?
}

enum AppInstaller {
    static func install(
        ipa: URL,
        to destination: InstallationDestination,
        provisioner: Provisioner?,
        progress: @escaping @MainActor (InstallProgress) -> Void
    ) async throws -> Bool {
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: workspace) }

        await progress(InstallProgress(step: .unpack, fraction: 0))
        let ipaSize = (try? FileManager.default.attributesOfItem(atPath: ipa.path)[.size] as? Int) ?? 0
        Log.add("unzipping ipa, \(ipaSize) bytes", .install)
        try FileManager.default.unzipItem(at: ipa, to: workspace)
        let app = try findApp(in: workspace)
        Log.add("found \(app.lastPathComponent), bundle id \(bundleIdentifier(of: app) ?? "missing")", .install)
        let signed = isSigned(app, for: PairingStore.pairedDevice(for: destination)?.udid)
        Log.add(signed ? "app is already signed for the device" : "app needs signing", .install)
        if !signed {
            guard let provisioner else {
                Log.add("app needs signing but nobody is signed in", .install)
                throw AppInstallerError.notSigned
            }
            await progress(InstallProgress(step: .sign, fraction: 0))
            try await provisioner.sign(app: app) { fraction, detail in
                await progress(InstallProgress(step: .sign, fraction: fraction, detail: detail))
            }
        }

        await progress(InstallProgress(step: .upload, fraction: 0, detail: "Connecting"))
        let device = try await DeviceConnection.open(destination)

        let files = try files(in: app)
        let total = max(1, files.reduce(0) { $0 + $1.size })
        let stagingPath = "PublicStaging/\(app.lastPathComponent)"
        Log.add("uploading \(files.filter { !$0.isDirectory }.count) files, \(files.filter(\.isDirectory).count) folders, \(total) bytes", .install)

        Log.add("starting afc", .install)
        let afc = try await device.connect(to: AFCService.self)
        defer { afc.close() }
        Log.add("afc connected, preparing \(stagingPath)", .install)
        do {
            try await afc.removeItem(at: stagingPath, recursively: true)
            Log.add("removed old staging folder", .install)
        } catch {
            Log.add("no old staging folder: \(Log.describe(error))", .install)
        }
        do {
            try await afc.makeDirectory(at: "PublicStaging")
        } catch {
            Log.add("PublicStaging: \(Log.describe(error))", .install)
        }
        try await afc.makeDirectory(at: stagingPath)

        var uploaded = 0
        for file in files {
            let path = "\(stagingPath)/\(file.relativePath)"
            if file.isDirectory {
                Log.add("mkdir \(file.relativePath)", .install)
                try await afc.makeDirectory(at: path)
                continue
            }
            do {
                let contents = try Data(contentsOf: file.url, options: .mappedIfSafe)
                let handle = try await afc.openFile(at: path, mode: .writeOnly)
                for start in stride(from: contents.startIndex, to: contents.endIndex, by: writeChunk) {
                    let piece = contents.subdata(in: start..<min(start + writeChunk, contents.endIndex))
                    try await withTimeout(file.relativePath, destination) { try await handle.write(piece) }
                }
                try await withTimeout(file.relativePath, destination) { try await handle.close() }
            } catch {
                Log.add("upload failed at \(file.relativePath): \(Log.describe(error))", .install)
                throw error
            }
            uploaded += file.size
            Log.add("uploaded \(file.relativePath) (\(file.size) bytes, \(uploaded)/\(total))", .install)
            let fraction = Double(uploaded) / Double(total)
            Task { await progress(InstallProgress(step: .upload, fraction: fraction)) }
        }

        Log.add("upload finished, starting installation proxy", .install)
        let installer = try await device.connect(to: InstallationProxyService.self)
        defer { installer.close() }
        do {
            try await installer.install(packagePath: stagingPath, options: ["PackageType": "Developer"]) { percent in
                Log.add("installation proxy \(percent)%", .install)
                await progress(InstallProgress(step: .install, fraction: Double(percent) / 100))
            }
        } catch {
            Log.add("installation proxy failed: \(Log.describe(error))", .install)
            throw error
        }
        Log.add("installation proxy finished", .install)

        let sideStoreFolder = SideStorePairing.documentsFolder(for: app)
        if let folder = sideStoreFolder, let identifier = bundleIdentifier(of: app) {
            Log.add("placing pairing file for SideStore in Documents/\(folder)", .install)
            do {
                try await SideStorePairing.place(PairingStore.pairingFileURL(for: destination), on: device, bundleIdentifier: identifier, folder: folder)
                Log.add("pairing file placed", .install)
            } catch {
                Log.add("pairing file not placed: \(Log.describe(error))", .install)
            }
        } else {
            Log.add("not SideStore, skipping pairing file", .install)
        }
        await progress(InstallProgress(step: .install, fraction: 1))
        return sideStoreFolder != nil
    }

    private static func bundleIdentifier(of app: URL) -> String? {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return plist["CFBundleIdentifier"] as? String
    }

    private static func isSigned(_ app: URL, for udid: String?) -> Bool {
        guard let udid,
              FileManager.default.fileExists(atPath: app.appendingPathComponent("_CodeSignature").path),
              let data = try? Data(contentsOf: app.appendingPathComponent("embedded.mobileprovision")),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let devices = plist["ProvisionedDevices"] as? [String] else {
            return false
        }
        return devices.contains { $0.caseInsensitiveCompare(udid) == .orderedSame }
    }

    private static func findApp(in workspace: URL) throws -> URL {
        let payload = workspace.appendingPathComponent("Payload")
        let apps = (try? FileManager.default.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "app" } ?? []
        guard apps.count == 1 else {
            Log.add("Payload has \(apps.count) apps", .install)
            throw AppInstallerError.noApp
        }
        return apps[0]
    }

    private struct BundleFile {
        var url: URL
        var relativePath: String
        var isDirectory: Bool
        var size: Int
    }

    private static func files(in app: URL) throws -> [BundleFile] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: app, includingPropertiesForKeys: keys) else {
            return []
        }
        let base = app.standardizedFileURL.path + "/"
        var result: [BundleFile] = []
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: Set(keys))
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(base) else { continue }
            result.append(BundleFile(
                url: url,
                relativePath: String(path.dropFirst(base.count)),
                isDirectory: values.isDirectory ?? false,
                size: values.fileSize ?? 0
            ))
        }
        return result
    }
}

private let writeChunk = 1024 * 1024
private let writeTimeout: Duration = .seconds(30)

private func withTimeout(_ file: String, _ destination: InstallationDestination, _ operation: @escaping @Sendable () async throws -> Void) async throws {
    let gate = TimeoutGate()
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        gate.continuation = continuation
        let work = Task {
            do {
                try await operation()
                gate.finish(.success(()))
            } catch {
                gate.finish(.failure(error))
            }
        }
        Task {
            try? await Task.sleep(for: writeTimeout)
            if gate.finish(.failure(AppInstallerError.uploadStalled(file, destination))) {
                Log.add("write timed out after \(writeTimeout) at \(file)", .install)
                work.cancel()
            }
        }
    }
}

private final class TimeoutGate: @unchecked Sendable {
    private let lock = NSLock()
    var continuation: CheckedContinuation<Void, Error>?

    @discardableResult
    func finish(_ result: Result<Void, Error>) -> Bool {
        lock.withLock {
            guard let continuation else { return false }
            self.continuation = nil
            continuation.resume(with: result)
            return true
        }
    }
}
