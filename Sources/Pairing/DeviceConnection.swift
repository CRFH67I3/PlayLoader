import Foundation
import RSD

enum DeviceConnectionError: LocalizedError {
    case notPaired
    case notFound(InstallationDestination)

    var errorDescription: String? {
        switch self {
        case .notPaired:
            "Pair the device first."
        case .notFound(.thisDevice):
            "Couldn't connect to this device. Make sure Wi-Fi and WireGuard are on."
        case .notFound(.otherDevice):
            "Couldn't connect to the other device. Make sure it's unlocked and both devices are on the same Wi-Fi."
        }
    }
}

enum DeviceConnection {
    private static let timeout: Duration = .seconds(20)

    static func open(_ destination: InstallationDestination) async throws -> RemoteDevice {
        guard PairingStore.hasPairing(for: destination) else { throw DeviceConnectionError.notPaired }
        return try await open(destination, pairingFile: RPPairingFile(at: PairingStore.pairingFileURL(for: destination)))
    }

    static func open(_ destination: InstallationDestination, pairingFile: RPPairingFile) async throws -> RemoteDevice {
        let host: String? = destination == .thisDevice ? ConnectionCheck.deviceHost : nil
        Log.add("looking for \(destination) at \(host ?? "any address")", .pairing)

        let (results, continuation) = AsyncThrowingStream.makeStream(of: RemoteDevice.self)
        let search = Task {
            do {
                let device = try await RemoteDevice(host: host, port: nil, pairingFile: pairingFile)
                try Task.checkCancellation()
                Log.add("remote pairing service found, connecting", .pairing)
                try await device.connect()
                continuation.yield(device)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        let timer = Task {
            try await Task.sleep(for: timeout)
            continuation.finish()
        }
        defer {
            search.cancel()
            timer.cancel()
        }

        do {
            for try await device in results {
                Log.add("device connected over the tunnel", .pairing)
                return device
            }
        } catch {
            Log.add("device connection failed: \(Log.describe(error))", .pairing)
            throw error
        }
        try Task.checkCancellation()
        Log.add("device not found after \(timeout)", .pairing)
        throw DeviceConnectionError.notFound(destination)
    }
}
