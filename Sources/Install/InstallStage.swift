import SwiftUI
import UniformTypeIdentifiers

struct InstallStage: View {
    let destination: InstallationDestination
    @ObservedObject var installer: InstallController
    @ObservedObject var connection: ConnectionController
    @ObservedObject var pairing: PairingController
    @ObservedObject var account: AccountController
    @State private var managing = false

    var body: some View {
        content
            .sheet(isPresented: $managing) {
                AccountManagerView(manager: account.manager)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch installer.phase {
        case .idle:
            InstallChooser(destination: destination, installer: installer, connection: connection, pairing: pairing, account: account)
        case .running(let source, let progress):
            InstallProgressPage(source: source, progress: progress, cancel: installer.cancel)
        case .done(let app):
            ResultPage(success: true, title: "Completing Installation", message: message(for: app), action: installer.reset)
        case .failed(let message):
            ResultPage(success: false, title: "Install Failed", message: message, action: installer.reset, manage: installer.certificateLimit ? { managing = true } : nil)
        }
    }
}

private func message(for app: InstalledApp) -> String {
    let screen = app.destination == .thisDevice ? "your" : "the other device's"
    let installed = "\(app.name) was installed. Find it on \(screen) Home Screen and make sure Developer Mode is on for it to open."
    return installed + " " + (app.isSideStore
        ? "Make sure you enable EMProxy in SideStore Settings"
        : "If you used a free Apple ID, it stops opening after 7 days. Install it again to keep using it")
}

private enum Choice: Hashable {
    case nightly(NightlySource)
    case custom
}

private struct InstallChooser: View {
    let destination: InstallationDestination
    @ObservedObject var installer: InstallController
    @ObservedObject var connection: ConnectionController
    @ObservedObject var pairing: PairingController
    @ObservedObject var account: AccountController
    @State private var choice: Choice = .nightly(.sideStore)
    @State private var link = ""
    @State private var file: URL?
    @State private var importing = false
    @FocusState private var focus: Int?

    private var needsTunnel: Bool { destination == .thisDevice }
    private var ready: Bool { pairing.isPaired && (connection.isReady || !needsTunnel) }

    private var source: InstallSource? {
        switch choice {
        case .nightly(let nightly): .nightly(nightly)
        case .custom: file.map(InstallSource.file) ?? CustomIPA.url(from: link).map(InstallSource.url)
        }
    }

    var body: some View {
        WizardPage("Install", subtitle: "What do you want to install") {
            if !ready {
                Label(readiness, systemImage: pairing.isPaired ? "network.slash" : "doc.badge.gearshape")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .reveal(0)
            }

            if account.isSignedIn {
                AppIDCounter(manager: account.manager)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .reveal(0)
            }

            OptionTile(symbol: "doc.badge.plus", title: "IPA File", detail: "From the Files app or a link", selected: choice == .custom) {
                choice = .custom
            }
            .reveal(1)

            if choice == .custom {
                HStack(spacing: 12) {
                    Button("Choose File…") { importing = true }
                        .buttonStyle(.bordered)
                    if let file {
                        Text(file.lastPathComponent)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                CapsuleField(placeholder: "https://example.com/App.ipa", text: $link, field: 0, focus: $focus, pasteable: true)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: link) { _, link in
                        if !link.isEmpty { file = nil }
                    }
                if !link.isEmpty && file == nil && CustomIPA.url(from: link) == nil {
                    ErrorText(text: "Enter a full http or https link")
                }
                Text("Unsigned IPAs are signed with your Apple ID")
                    .foregroundStyle(.secondary)
            }

            Text("Or install one of these")
                .font(.headline)
                .reveal(2)

            VStack(spacing: 12) {
                ForEach(Array(NightlySource.allCases.enumerated()), id: \.element) { index, nightly in
                    OptionTile(
                        symbol: nightly == .sideStore ? "shippingbox.fill" : "square.stack.3d.up.fill",
                        title: nightly.title,
                        detail: detail(for: nightly),
                        selected: choice == .nightly(nightly)
                    ) {
                        choice = .nightly(nightly)
                    }
                    .reveal(index + 3)
                }
            }
        } buttons: {
            Button("Install") {
                if let source { installer.install(source, to: destination, account: account) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!ready || source == nil)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: choice)
        .onAppear {
            installer.loadBuilds()
            if needsTunnel && !connection.isReady && !connection.running { connection.check() }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "ipa") ?? .zip, .zip]) { result in
            if case .success(let url) = result {
                file = url
                link = ""
            }
        }
    }

    private var readiness: String {
        if !pairing.isPaired { return "Create a pairing file first" }
        if connection.running { return "Checking the connection…" }
        return "Connection error"
    }

    private func detail(for source: NightlySource) -> String {
        guard let build = installer.builds[source] else { return "Latest nightly" }
        var parts = ["Latest nightly"]
        if let updated = build.updated {
            parts.append(updated.formatted(date: .abbreviated, time: .omitted))
        }
        if let size = build.size {
            parts.append(InstallController.megabytes(Int64(size)))
        }
        return parts.joined(separator: " · ")
    }
}

private struct OptionTile: View {
    let symbol: String
    let title: String
    let detail: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Color.secondary.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(16)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(selected ? Theme.accent : .clear, lineWidth: 2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct InstallProgressPage: View {
    let source: InstallSource
    let progress: InstallProgress
    let cancel: () -> Void

    private var overall: Double {
        (Double(progress.step.rawValue) + min(max(progress.fraction, 0), 1)) / Double(InstallStep.allCases.count)
    }

    var body: some View {
        WizardPage("Installing", subtitle: "Installing \(source.title). Don't close PlayLoader") {
            HStack {
                Spacer()
                ZStack {
                    Circle().stroke(Theme.field, lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: overall)
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.3), value: overall)
                    VStack(spacing: 2) {
                        Text("\(Int(overall * 100))%")
                            .font(.system(size: 40, weight: .bold).monospacedDigit())
                            .contentTransition(.numericText())
                            .animation(.easeInOut(duration: 0.3), value: Int(overall * 100))
                        Text(source.title)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(24)
                }
                .frame(width: 200, height: 200)
                Spacer()
            }
            .reveal(1)

            VStack(spacing: 0) {
                ForEach(InstallStep.allCases, id: \.self) { step in
                    HStack(spacing: 14) {
                        Group {
                            if step.rawValue < progress.step.rawValue {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                                    .transition(.scale.combined(with: .opacity))
                            } else if step == progress.step {
                                ProgressView()
                            } else {
                                Image(systemName: "circle").foregroundStyle(.tertiary)
                            }
                        }
                        .frame(width: 24)
                        Text(step.title)
                            .foregroundStyle(step.rawValue > progress.step.rawValue ? .secondary : .primary)
                        Spacer()
                        if step == progress.step, let detail = progress.detail {
                            Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 16)
                }
            }
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: progress.step)
            .reveal(2)
        } buttons: {
            Button("Cancel", action: cancel)
                .buttonStyle(.bordered)
                .disabled(progress.step == .install)
        }
    }
}

private struct ResultPage: View {
    let success: Bool
    let title: String
    let message: String
    let action: () -> Void
    var manage: (() -> Void)? = nil
    @State private var shown = false

    var body: some View {
        WizardPage(title, subtitle: success ? "Setup is complete." : "It did not install") {
            Image(systemName: success ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 72))
                .foregroundStyle(success ? Theme.success : Theme.failure)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .scaleEffect(shown ? 1 : 0.4)
                .opacity(shown ? 1 : 0)
                .onAppear {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { shown = true }
                }
            Text(message)
                .font(.title3)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .reveal(2)
        } buttons: {
            if let manage {
                Button("Manage Certificates", action: manage)
                    .buttonStyle(.bordered)
            }
            Button(success ? "Install Something Else" : "Try Again", action: action)
                .buttonStyle(.borderedProminent)
        }
    }
}
