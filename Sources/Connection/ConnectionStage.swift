import SwiftUI

struct ConnectionStage: View {
    @ObservedObject var connection: ConnectionController
    let next: () -> Void
    @State private var troubleshooting = false

    var body: some View {
        WizardPage("Confirm Connection", subtitle: "PlayLoader connects to your device through SideStore Wireguard and its loopback proxy.") {
            LoopDiagram(proxy: connection.proxy, tunnel: connection.tunnel, device: connection.device)
                .reveal(1)

            VStack(spacing: 0) {
                CheckRow(symbol: "arrow.triangle.2.circlepath", title: "PlayProxy", state: connection.proxy)
                Divider().padding(.leading, 56)
                CheckRow(symbol: "lock.shield", title: "WireGuard", state: connection.tunnel)
                Divider().padding(.leading, 56)
                CheckRow(symbol: "ipad.and.iphone", title: "Device loop", state: connection.device)
            }
            .padding(.vertical, 4)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .reveal(2)

            if connection.hasFailure && !connection.running {
                Text("Connection error. Is Wireguard on?")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        } buttons: {
            if connection.isReady {
                Button("Next", action: next)
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Skip for Now", action: next)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                if connection.hasFailure {
                    Button("Troubleshooting") { troubleshooting = true }
                        .buttonStyle(.bordered)
                }
                Button {
                    connection.check()
                } label: {
                    if connection.running {
                        ProgressView()
                    } else {
                        Text("Check Again")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(connection.running)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: connection.hasFailure)
        .onAppear {
            if !connection.isReady { connection.check() }
        }
        .sheet(isPresented: $troubleshooting) {
            TroubleshootingSheet(connection: connection)
        }
    }
}

private struct LoopDiagram: View {
    let proxy: ConnectionController.CheckState
    let tunnel: ConnectionController.CheckState
    let device: ConnectionController.CheckState

    var body: some View {
        HStack(spacing: 0) {
            node("arrow.triangle.2.circlepath", proxy)
            link(proxy.passed && tunnel.passed)
            node("lock.shield", tunnel)
            link(tunnel.passed && device.passed)
            node("ipad.and.iphone", device)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: [proxy, tunnel, device])
    }

    private func node(_ symbol: String, _ state: ConnectionController.CheckState) -> some View {
        let color: Color = switch state {
        case .passed: Theme.accent
        case .failed: Theme.failure
        default: Theme.field
        }
        return ZStack {
            Circle().fill(color.opacity(state == .waiting ? 1 : 0.18))
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(state == .waiting || state == .checking ? Color.secondary : color)
        }
        .frame(width: 64, height: 64)
        .scaleEffect(state == .checking ? 1.08 : 1)
    }

    private func link(_ on: Bool) -> some View {
        Capsule()
            .fill(on ? Theme.accent : Theme.field)
            .frame(height: 4)
            .frame(maxWidth: 80)
            .padding(.horizontal, 6)
    }
}

private struct CheckRow: View {
    let symbol: String
    let title: String
    let state: ConnectionController.CheckState

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 28)
            Text(title).font(.body.weight(.medium))
            Spacer()
            switch state {
            case .waiting:
                Text("Waiting").foregroundStyle(.tertiary)
            case .checking:
                ProgressView()
            case .passed(let detail):
                HStack(spacing: 6) {
                    if let detail {
                        Text(detail).font(.callout.monospaced()).foregroundStyle(.secondary)
                    }
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                }
                .transition(.scale.combined(with: .opacity))
            case .failed:
                Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.failure)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: state)
    }
}

struct TroubleshootingSheet: View {
    @ObservedObject var connection: ConnectionController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    section("PlayProxy", failed: connection.proxy == .failed, steps: [
                        "PlayLoader starts PlayProxy itself on 127.0.0.1:51820.",
                        "This port is probably in use. Close any apps using that port (like other loopback apps).  then fully close and reopen PlayLoader.",
                        "Restart the device if it still fails."
                    ])
                    section("WireGuard", failed: connection.tunnel == .failed, steps: [
                        "Install WireGuard from the App Store.",
                        "Import the SideStore config (link below) and turn the tunnel on.",
                        "The tunnel must show Active and this device should get an address starting with 10.7.0.",
                        "Turn off any other VPN or private relay profile that could be interfering"
                    ])
                    Link(destination: URL(string: "https://github.com/SideStore/SideStore/releases/download/0.1.1/SideStore.conf")!) {
                        Label("Download SideStore.conf", systemImage: "arrow.down.doc")
                    }
                    .buttonStyle(.bordered)
                    section("Device loop", failed: connection.device == .failed, steps: [
                        "This needs PlayProxy and WireGuard to pass first.",
                        "Wi-Fi must be turned on (it can be on without being connected).",
                        "Turn WireGuard off and on again, then check again.",
                        "Keep PlayLoader open while checking."
                    ])
                }
                .padding(24)
            }
            .navigationTitle("Troubleshooting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                        connection.check()
                    }
                }
            }
        }
    }

    private func section(_ title: String, failed: Bool, steps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.title3.bold())
                if failed {
                    Text("Not working")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.failure)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.failure.opacity(0.15), in: Capsule())
                }
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.accent)
                        .frame(width: 24, height: 24)
                        .background(Theme.accent.opacity(0.15), in: Circle())
                    Text(step).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
