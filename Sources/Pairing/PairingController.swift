import Foundation
import RSD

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

    private var destination: InstallationDestination
    private var server: PairingServer?

    init(destination: InstallationDestination = .suggested) {
        self.destination = destination
        phase = Self.saved(for: destination)
    }

    private static func saved(for destination: InstallationDestination) -> Phase {
        PairingStore.pairedDevice(for: destination).map(Phase.paired) ?? .idle
    }

    var isPaired: Bool {
        if case .paired = phase { return true }
        return false
    }

    func select(_ destination: InstallationDestination) {
        guard destination != self.destination else { return }
        if phase == .waiting { cancel() }
        self.destination = destination
        justPaired = false
        phase = Self.saved(for: destination)
    }

    func start() {
        let previous = server
        let destination = destination
        Log.add("starting pairing server", .pairing)
        phase = .waiting
        justPaired = false
        KeepAlive.shared.start()

        let server = PairingServer(
            hostInfo: HostInfo(name: "PlayLoader"),
            pinCallback: { _ in },
            pairingCallback: { [weak self] device in
                await self?.finish(device, for: destination)
            }
        )
        self.server = server

        Task {
            await previous?.stop()
            do {
                try await server.start()
                Log.add("pairing server running, waiting for the device", .pairing)
            } catch {
                fail(error, for: destination)
            }
        }
    }

    func cancel() {
        Log.add("pairing cancelled", .pairing)
        Task { await stopServer() }
        KeepAlive.shared.stop()
        phase = Self.saved(for: destination)
    }

    func importPairingFile(from result: Result<URL, Error>) {
        let destination = destination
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
                    let device = try await DeviceConnection.open(destination, pairingFile: pairingFile)

                    let udid = try await device.getUDID()
                    Log.add("device answered with its udid", .pairing)
                    let lockdown = try await device.connect(to: LockdownClient.self)
                    defer { lockdown.close() }

                    let info = PairedDeviceInfo(
                        name: try await lockdown.getValue(key: "DeviceName"),
                        model: try await lockdown.getValue(key: "ProductType"),
                        udid: udid
                    )
                    try PairingStore.save(pairingFile: pairingFile, info: info, for: destination)
                    Log.add("pairing file imported for \(info.model)", .pairing)
                    show(info, for: destination)
                } catch {
                    fail(error, for: destination)
                }
            }
        case .failure(let error):
            if let error = error as? CocoaError, error.code == .userCancelled {
                Log.add("pairing file import cancelled", .pairing)
                return
            }
            fail(error, for: destination)
        }
    }

    private func finish(_ device: PairedDevice, for destination: InstallationDestination) async {
        Log.add("device paired: \(device.model)", .pairing)
        do {
            let info = PairedDeviceInfo(name: device.name, model: device.model, udid: device.udid)
            try PairingStore.save(pairingFile: device.pairingFile, info: info, for: destination)
            Log.add("pairing file saved", .pairing)
            justPaired = destination == self.destination
            show(info, for: destination)
        } catch {
            await stopServer()
            fail(error, for: destination)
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

    private func show(_ info: PairedDeviceInfo, for destination: InstallationDestination) {
        guard destination == self.destination else { return }
        phase = .paired(info)
    }

    private func fail(_ error: Error, for destination: InstallationDestination) {
        Log.add("pairing failed: \(Log.describe(error))", .pairing)
        KeepAlive.shared.stop()
        guard destination == self.destination else { return }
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
