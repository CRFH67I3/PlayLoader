import SwiftUI

enum SetupStage: CaseIterable {
    case destination
    case connection
    case pairing
    case account
    case install
}

struct RootView: View {
    @State private var stage: SetupStage?
    @State private var destination = InstallationDestination.suggested
    @State private var forward = true
    @StateObject private var connection = ConnectionController()
    @StateObject private var pairing = PairingController()
    @StateObject private var account = AccountController()
    @StateObject private var installer = InstallController()
    @StateObject private var updates = UpdateChecker()
    @State private var showingAdvanced = false
    @Environment(\.scenePhase) private var scenePhase

    private var stages: [SetupStage] {
        SetupStage.allCases.filter { $0 != .connection || destination == .thisDevice }
    }

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            Group {
                switch stage {
                case nil:
                    WelcomePage(stepCount: stages.count + 1, start: next)
                case .destination:
                    DestinationStage(destination: $destination, next: next)
                case .connection:
                    ConnectionStage(connection: connection, next: next)
                case .pairing:
                    PairingStage(pairing: pairing, destination: destination, next: next)
                case .account:
                    AccountStage(account: account, next: next)
                case .install:
                    InstallStage(destination: destination, installer: installer, connection: connection, pairing: pairing, account: account)
                }
            }
            .id(stage)
            .transition(.asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading),
                removal: .move(edge: forward ? .leading : .trailing)
            ))
            .environment(\.wizardStep, stage.flatMap(stages.firstIndex).map { WizardStep(number: $0 + 2, count: stages.count + 1) })
            .environment(\.wizardBack, stage == nil ? nil : back)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 10) {
                Spacer()
                if updates.updateAvailable {
                    Button("Update Available") { showingAdvanced = true }
                        .buttonStyle(.borderedProminent)
                }
                Button {
                    showingAdvanced = true
                } label: {
                    Label("Advanced", systemImage: "gearshape")
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.small)
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .sheet(isPresented: $showingAdvanced) {
            AdvancedView(updates: updates)
        }
        .task { await updates.check() }
        .onChange(of: destination) { _, destination in
            Log.add("destination \(destination)", .app)
            pairing.select(destination)
            if !installer.isRunning { installer.reset() }
        }
        .onAppear { Log.add("root view appeared", .app) }
        .onChange(of: scenePhase) { _, phase in
            Log.add("scene phase \(String(describing: phase))", .app)
        }
    }

    private func next() {
        let index = stage.flatMap(stages.firstIndex).map { $0 + 1 } ?? 0
        guard index < stages.count else { return }
        move(to: stages[index], forward: true)
    }

    private func back() {
        guard let index = stage.flatMap(stages.firstIndex) else { return }
        move(to: index > 0 ? stages[index - 1] : nil, forward: false)
    }

    private func move(to target: SetupStage?, forward: Bool) {
        self.forward = forward
        Log.add("stage \(target.map { String(describing: $0) } ?? "welcome")", .app)
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.3)) { stage = target }
        }
    }
}

private struct WelcomePage: View {
    let stepCount: Int
    let start: () -> Void
    private let welcomeSteps = [
        ("ipad.and.iphone", "Choose where to install"),
        ("network", "Check that WireGuard and PlayProxy are working"),
        ("doc.badge.gearshape", "Create a pairing file"),
        ("person.crop.circle", "Sign in with your Apple ID"),
        ("arrow.down.app", "Install your app")
    ]

    var body: some View {
        WizardPage("Welcome to PlayLoader", subtitle: "This will install your chosen app on your chosen device") {
            Text("This will:")
                .font(.headline)
                .reveal(1)
            Panel {
                ForEach(Array(welcomeSteps.enumerated()), id: \.offset) { index, step in
                    HStack(spacing: 14) {
                        Image(systemName: step.0)
                            .foregroundStyle(Theme.accent)
                            .frame(width: 28)
                        Text(step.1)
                        Spacer()
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 16)
                    if index < welcomeSteps.count - 1 { Divider().padding(.leading, 58) }
                }
            }
            .reveal(2)
            Text("Keep PlayLoader open until setup is finished.")
                .foregroundStyle(.secondary)
                .reveal(3)
        } buttons: {
            Button("Set Up", action: start)
                .buttonStyle(.borderedProminent)
        }
        .environment(\.wizardStep, WizardStep(number: 1, count: stepCount))
    }
}
