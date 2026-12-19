import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let mobileDevicePairing = UTType(filenameExtension: "mobiledevicepairing")!
}

struct PairingStage: View {
    @ObservedObject var pairing: PairingController
    let destination: InstallationDestination
    let next: () -> Void
    @Environment(\.openURL) private var openURL

    @State private var showPairingImporter = false

    private var isPairingSupported: Bool {
        if #available(iOS 27.0, *) {
            true
        } else {
            false
        }
    }

    private var pageMessage: String {
        if destination == .otherDevice {
            "Connect both devices to the same Wi-Fi. The other device must be running iOS 27 or later."
        } else if isPairingSupported {
            "PlayLoader will now fake a computer for pairing. Follow the instructions"
        } else {
            "On-device pairing is not supported on your version! Import a pairing file instead."
        }
    }

    var body: some View {
        switch pairing.phase {
        case .idle, .failed:
            WizardPage("Pairing File", subtitle: "PlayLoader needs a pairing file to enable Developer mode and install apps. Your pairing file contains sensitive information which is not sent to us and you should not be sending") {
                PairingFileHero(paired: false)
                    .reveal(1)
                Text(pageMessage)
                    .fixedSize(horizontal: false, vertical: true)
                    .reveal(2)
                if case .failed(let message) = pairing.phase {
                    ErrorText(text: message)
                }
            } buttons: {
                Button("Import") { showPairingImporter = true }
                    .fileImporter(isPresented: $showPairingImporter,
                                  allowedContentTypes: [.mobileDevicePairing, .propertyList]) { result in
                        pairing.importPairingFile(from: result)
                    }
                    .buttonStyle(.bordered)
                Button("Create") { pairing.start() }
                    .buttonStyle(.borderedProminent)
                    .disabled(destination == .thisDevice && !isPairingSupported)

            }

        case .waiting:
            WizardPage("Pairing File", subtitle: destination == .thisDevice ? "Finish pairing in Settings." : "Finish pairing in Settings on the other device.") {
                WaitingForSettings(destination: destination)
            } buttons: {
                Button("Cancel") { pairing.cancel() }
                    .buttonStyle(.bordered)
                if destination == .thisDevice {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

        case .importing:
            WizardPage("Pairing File", subtitle: "Connecting to the device to read its details.") {
                ProgressView("Importing pairing file…")
                    .frame(maxWidth: .infinity)
                    .padding(24)
            } buttons: {
                EmptyView()
            }

        case .paired(let device):
            WizardPage("Pairing File", subtitle: "\(destination == .thisDevice ? "This" : "The other") device is paired with PlayLoader.") {
                PairingFileHero(paired: true)
                    .reveal(1)
                DeviceCard(device: device)
                    .reveal(2)
                if pairing.justPaired {
                    Text("Done")
                        .fixedSize(horizontal: false, vertical: true)
                        .reveal(3)
                }
                Text(destination == .thisDevice ? "If Developer Mode asks you to restart, restart now." : "If Developer Mode asks the other device to restart, restart it now.")
                    .foregroundStyle(.secondary)
                    .reveal(4)
                HStack(spacing: 12) {
                    ShareLink("Export", item: PairingStore.pairingFileURL(for: destination))
                    Button("Create New") { pairing.start() }
                }
                .buttonStyle(.bordered)
                .reveal(5)
            } buttons: {
                Button("Next", action: next)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct PairingFileHero: View {
    let paired: Bool

    var body: some View {
        HStack(spacing: 18) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "doc.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(Theme.accent.opacity(paired ? 1 : 0.35))
                Image(systemName: paired ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(paired ? Theme.success : Theme.accent)
                    .background(Circle().fill(Color(uiColor: .systemBackground)))
                    .offset(x: 6, y: 4)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("rppairing.plist").font(.headline.monospaced())
                Text(paired ? "Saved in PlayLoader" : "Not created yet")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct WaitingForSettings: View {
    let destination: InstallationDestination
    @State private var pulse = false
    private var steps: [(String, String)] {[
        ("gear", destination == .thisDevice ? "Open Settings › Privacy & Security" : "On the other device, open Settings › Privacy & Security"),
        ("hammer", "Tap Developer Mode"),
        ("link", "Tap Pair with PlayLoader"),
        ("lock", "Enter your passcode"),
        ("arrow.uturn.left", "Come back here")
    ]}

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(Theme.accent.opacity(0.25), lineWidth: 3)
                    .scaleEffect(pulse ? 1.35 : 0.9)
                    .opacity(pulse ? 0 : 1)
                Circle().fill(Theme.accent).frame(width: 14, height: 14)
            }
            .frame(width: 40, height: 40)
            .onAppear {
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Waiting for response").font(.headline)
                Text(destination == .thisDevice ? "This will not work on iOS 26 or lower" : "The other device must be running iOS 27 or later")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .reveal(1)

        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(spacing: 14) {
                    Image(systemName: step.0)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 28)
                    Text(step.1)
                    Spacer()
                }
                .frame(minHeight: 48)
                .padding(.horizontal, 16)
                if index < steps.count - 1 { Divider().padding(.leading, 58) }
            }
        }
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .reveal(2)

        Text("Do not leave PlayLoader running in the background for long or iOS will close it")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .reveal(3)
        if destination == .thisDevice {
            Text("You can use windowed multitasking mode to keep PlayLoader running if you'd like")
                .foregroundStyle(.secondary)
                .reveal(4)
        }
    }
}

struct DeviceCard: View {
    let device: PairedDeviceInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: device.model.hasPrefix("iPad") ? "ipad" : "iphone")
                    .font(.title)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name).font(.headline)
                    Text(device.model).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Text(device.udid)
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
