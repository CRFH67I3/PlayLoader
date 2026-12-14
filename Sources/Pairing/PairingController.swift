import Foundation
import RSDCore

@MainActor
final class PairingController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case waiting
        case paired(PairedDeviceInfo)
        case failed(String)
    }

    @Published private(set) var phase: Phase
    @Published private(set) var justPaired = false

    private var server: PairingServer?

    init() {
        if PairingStore.hasPairing, let info = PairingStore.deviceInfo {
            phase = .paired(info)
        } else {
            phase = .idle
        }
    }

    var isPaired: Bool {
        if case .paired = phase { return true }
        return false
    }

    var pairedDevice: PairedDeviceInfo? {
        if case .paired(let device) = phase { return device }
        return nil
    }

    func start() {
        let previous = server
        phase = .waiting
        justPaired = false
        KeepAlive.shared.start()

        let server = PairingServer(
            hostInfo: HostInfo(name: "PlayLoader"),
            pinCallback: { _ in },
            pairingCallback: { [weak self] device in
                await self?.finish(device)
            }
        )
        self.server = server

        Task {
            await previous?.stop()
            do {
                try await server.start()
            } catch {
                fail(error)
            }
        }
    }

    func cancel() {
        Task { await stopServer() }
        KeepAlive.shared.stop()
        phase = PairingStore.deviceInfo.map(Phase.paired) ?? .idle
    }

    func forget() {
        PairingStore.remove()
        phase = .idle
    }

    private func finish(_ device: PairedDevice) async {
        do {
            try PairingStore.save(device)
            justPaired = true
            phase = .paired(PairedDeviceInfo(name: device.name, model: device.model, udid: device.udid))
        } catch {
            await stopServer()
            fail(error)
            return
        }
        let finished = server
        Task {
            try? await Task.sleep(for: .seconds(10))
            guard let finished, finished === self.server else { return }
            await stopServer()
            KeepAlive.shared.stop()
        }
    }

    private func fail(_ error: Error) {
        KeepAlive.shared.stop()
        phase = .failed(error.localizedDescription)
    }

    private func stopServer() async {
        let server = self.server
        self.server = nil
        await server?.stop()
    }
}
