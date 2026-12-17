import Foundation
import RSDCore

@MainActor
final class PairingController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case waiting
        case importing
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
        Log.add("starting pairing server", .pairing)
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
                Log.add("pairing server running, waiting for the device", .pairing)
            } catch {
                fail(error)
            }
        }
    }

    func cancel() {
        Log.add("pairing cancelled", .pairing)
        Task { await stopServer() }
        KeepAlive.shared.stop()
        phase = PairingStore.deviceInfo.map(Phase.paired) ?? .idle
    }

    func forget() {
        Log.add("pairing file removed", .pairing)
        PairingStore.remove()
        phase = .idle
    }

    func importPairingFile(from result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            Log.add("importing pairing file \(url.lastPathComponent)", .pairing)
            phase = .importing
            justPaired = false
            Task {
                do {
                    guard url.startAccessingSecurityScopedResource() else {
                        throw PairingImportError.accessDenied
                    }
                    defer { url.stopAccessingSecurityScopedResource() }

                    let pairingFile = try RPPairingFile(at: url)
                    Log.add("pairing file parsed", .pairing)
                    let device = try await DeviceConnection.open(
                        pairingFile: pairingFile,
                        altIRK: PairingStore.deviceAltIRK(from: url)
                    )

                    let udid = try await device.getUDID()
                    Log.add("device answered with its udid", .pairing)
                    let lockdown = try await device.connect(to: LockdownClient.self)
                    defer { lockdown.close() }

                    let info = PairedDeviceInfo(
                        name: try await lockdown.getValue(key: "DeviceName"),
                        model: try await lockdown.getValue(key: "ProductType"),
                        udid: udid
                    )
                    try PairingStore.save(pairingFile: pairingFile, info: info)
                    Log.add("pairing file imported for \(info.model)", .pairing)
                    phase = .paired(info)
                } catch {
                    fail(error)
                }
            }
        case .failure(let error):
            if let error = error as? CocoaError, error.code == .userCancelled {
                Log.add("pairing file import cancelled", .pairing)
                return
            }
            fail(error)
        }
    }

    private func finish(_ device: PairedDevice) async {
        Log.add("device paired: \(device.model)", .pairing)
        do {
            try PairingStore.save(device)
            Log.add("pairing file saved", .pairing)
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
            Log.add("stopping pairing server", .pairing)
            await stopServer()
            KeepAlive.shared.stop()
        }
    }

    private func fail(_ error: Error) {
        Log.add("pairing failed: \(Log.describe(error))", .pairing)
        KeepAlive.shared.stop()
        phase = .failed(error.localizedDescription)
    }

    private func stopServer() async {
        let server = self.server
        self.server = nil
        await server?.stop()
    }
}

private enum PairingImportError: LocalizedError {
    case accessDenied

    var errorDescription: String? {
        "PlayLoader couldn't access the selected pairing file."
    }
}
