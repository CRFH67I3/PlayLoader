import Foundation
import Network
import PlayProxy

enum ConnectionCheck {
    static let deviceHost = "10.7.0.1"
    static let proxyAddress = "127.0.0.1:51820"
    static let lockdownPort: UInt16 = 62078

    static func startProxy() async -> Bool {
        do {
            Log.add("starting playproxy loopback", .connection)
            try await PlayProxy.shared.startLoopback()
            return true
        } catch {
            Log.add("playproxy start failed: \(Log.describe(error))", .connection)
            return false
        }
    }

    static func deviceReachable() async -> Bool {
        await probe(host: deviceHost, port: lockdownPort)
    }

    static func tunnelAddress() -> String? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return nil }
        defer { freeifaddrs(addresses) }

        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("utun") else { continue }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else {
                continue
            }
            let ip = String(cString: host)
            Log.add("interface \(name) has \(ip)", .connection)
            if ip.hasPrefix("10.7.0.") {
                return ip
            }
        }
        return nil
    }

    static func probe(host: String, port: UInt16, timeout: Duration = .seconds(3)) async -> Bool {
        guard let port = NWEndpoint.Port(rawValue: port) else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        let once = Once()
        Log.add("probing \(host):\(port)", .connection)

        return await withCheckedContinuation { continuation in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    Log.add("probe \(host):\(port) connected", .connection)
                    once.run { continuation.resume(returning: true) }
                    connection.cancel()
                case .waiting(let error):
                    Log.add("probe \(host):\(port) waiting: \(Log.describe(error))", .connection)
                case .failed(let error):
                    Log.add("probe \(host):\(port) failed: \(Log.describe(error))", .connection)
                    once.run { continuation.resume(returning: false) }
                case .cancelled:
                    once.run { continuation.resume(returning: false) }
                default:
                    break
                }
            }
            connection.start(queue: .global())
            Task {
                try? await Task.sleep(for: timeout)
                once.run {
                    Log.add("probe \(host):\(port) timed out", .connection)
                    continuation.resume(returning: false)
                }
                connection.cancel()
            }
        }
    }
}

final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func run(_ body: () -> Void) {
        let shouldRun = lock.withLock {
            defer { done = true }
            return !done
        }
        if shouldRun { body() }
    }
}
