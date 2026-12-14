import Foundation

@MainActor
final class ConnectionController: ObservableObject {
    enum CheckState: Equatable {
        case waiting
        case checking
        case passed(String?)
        case failed

        var passed: Bool {
            if case .passed = self { return true }
            return false
        }
    }

    @Published private(set) var proxy: CheckState = .waiting
    @Published private(set) var tunnel: CheckState = .waiting
    @Published private(set) var device: CheckState = .waiting
    @Published private(set) var running = false

    var isReady: Bool { proxy.passed && tunnel.passed && device.passed }
    var hasFailure: Bool { [proxy, tunnel, device].contains(.failed) }

    func check() {
        guard !running else { return }
        running = true
        proxy = .checking
        tunnel = .waiting
        device = .waiting
        Task {
            let proxyOK = await ConnectionCheck.startProxy()
            try? await Task.sleep(for: .milliseconds(350))
            proxy = proxyOK ? .passed("127.0.0.1:51820") : .failed

            tunnel = .checking
            let address = await Task.detached { ConnectionCheck.tunnelAddress() }.value
            try? await Task.sleep(for: .milliseconds(350))
            tunnel = address.map { .passed($0) } ?? .failed

            device = .checking
            let reachable = proxyOK && address != nil ? await ConnectionCheck.deviceReachable() : false
            device = reachable ? .passed(ConnectionCheck.deviceHost) : .failed
            running = false
        }
    }
}
