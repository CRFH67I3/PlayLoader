import Foundation
import Network
import RSDCore

enum DeviceConnectionError: LocalizedError {
    case notPaired
    case serviceNotFound
    case portUnavailable

    var errorDescription: String? {
        switch self {
        case .notPaired:
            "Pair this device first."
        case .serviceNotFound:
            "Couldn't find this device's remote pairing service. Make sure Wi-Fi is on."
        case .portUnavailable:
            "Couldn't resolve the remote pairing port."
        }
    }
}

enum DeviceConnection {
    static let serviceType = "_remotepairing._tcp"

    static func open() async throws -> RemoteDevice {
        guard PairingStore.hasPairing else { throw DeviceConnectionError.notPaired }
        return try await open(pairingFileAt: PairingStore.pairingFileURL)
    }

    static func open(pairingFileAt url: URL) async throws -> RemoteDevice {
        let pairingFile = try RPPairingFile(at: url)
        return try await open(pairingFile: pairingFile, altIRK: PairingStore.deviceAltIRK(from: url))
    }

    static func open(pairingFile: RPPairingFile, altIRK: Data?) async throws -> RemoteDevice {
        let port = try await remotePairingPort(altIRK: altIRK)
        Log.add("connecting to \(ConnectionCheck.deviceHost):\(port)", .pairing)
        let device = try RemoteDevice(host: ConnectionCheck.deviceHost, port: port, pairingFile: pairingFile)
        do {
            try await device.connect()
        } catch {
            Log.add("device connection failed: \(Log.describe(error))", .pairing)
            throw error
        }
        Log.add("device connected over the tunnel", .pairing)
        return device
    }

    static func remotePairingPort(altIRK: Data? = PairingStore.deviceAltIRK()) async throws -> UInt16 {
        Log.add("browsing for \(serviceType), alt irk \(altIRK?.count == 16 ? "present" : "missing")", .pairing)
        let results = await browse(for: .seconds(3))
        Log.add("found \(results.count) remote pairing service\(results.count == 1 ? "" : "s")", .pairing)
        guard let result = pick(results, altIRK: altIRK) else {
            Log.add("no matching remote pairing service", .pairing)
            throw DeviceConnectionError.serviceNotFound
        }
        let port = try await resolvePort(result.endpoint)
        Log.add("remote pairing port \(port)", .pairing)
        return port
    }

    private static func pick(_ results: [NWBrowser.Result], altIRK: Data?) -> NWBrowser.Result? {
        if let altIRK, altIRK.count == 16 {
            let match = results.first { result in
                guard case let .bonjour(txt) = result.metadata,
                      let identifier = txt["identifier"],
                      let tag = txt["authTag"].flatMap({ Data(base64Encoded: $0) }) else {
                    return false
                }
                return SipHash.authTag(altIRK: altIRK, identifier: identifier) == tag
            }
            if let match {
                Log.add("matched service by auth tag", .pairing)
                return match
            }
        }
        return results.count == 1 ? results.first : nil
    }

    private static func browse(for duration: Duration) async -> [NWBrowser.Result] {
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: serviceType, domain: nil), using: .tcp)
        let latest = Latest()
        browser.browseResultsChangedHandler = { results, _ in
            latest.results = Array(results)
        }
        browser.start(queue: .global())
        try? await Task.sleep(for: duration)
        browser.cancel()
        return latest.results
    }

    private static func resolvePort(_ endpoint: NWEndpoint) async throws -> UInt16 {
        let connection = NWConnection(to: endpoint, using: .tcp)
        let once = Once()

        return try await withCheckedThrowingContinuation { continuation in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case let .hostPort(_, port) = connection.currentPath?.remoteEndpoint {
                        once.run { continuation.resume(returning: port.rawValue) }
                    } else {
                        once.run { continuation.resume(throwing: DeviceConnectionError.portUnavailable) }
                    }
                    connection.cancel()
                case .failed(let error):
                    Log.add("port resolve failed: \(Log.describe(error))", .pairing)
                    once.run { continuation.resume(throwing: error) }
                case .cancelled:
                    once.run { continuation.resume(throwing: DeviceConnectionError.portUnavailable) }
                default:
                    break
                }
            }
            connection.start(queue: .global())
            Task {
                try? await Task.sleep(for: .seconds(5))
                once.run { continuation.resume(throwing: DeviceConnectionError.portUnavailable) }
                connection.cancel()
            }
        }
    }

    private final class Latest: @unchecked Sendable {
        private let lock = NSLock()
        private var value: [NWBrowser.Result] = []

        var results: [NWBrowser.Result] {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }
}
