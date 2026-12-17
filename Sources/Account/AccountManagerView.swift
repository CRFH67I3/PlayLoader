import SwiftUI
import StosSign

struct AccountManagerView: View {
    @ObservedObject var manager: AccountManager
    @Environment(\.dismiss) private var dismiss
    @State private var confirming: Certificate?

    var body: some View {
        NavigationStack {
            List {
                switch manager.state {
                case .idle, .loading:
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                case .failed(let message):
                    Section {
                        Text(message).foregroundStyle(Theme.failure)
                        Button("Try again") { Task { await manager.load() } }
                    }
                case .loaded:
                    appIDSection
                    certificateSection
                }
            }
            .navigationTitle("Account Management")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .refreshable { await manager.load() }
            .task { if manager.state == .idle { await manager.load() } }
            .confirmationDialog(
                "Revoke \(confirming.map(AccountManager.title) ?? "certificate")?",
                isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                titleVisibility: .visible,
                presenting: confirming
            ) { certificate in
                Button("Revoke", role: .destructive) {
                    Task { await manager.revoke(certificate) }
                }
            } message: { _ in
                Text("Your apps signed with this cert will stop launching")
            }
        }
    }

    private var appIDSection: some View {
        Section {
            if manager.isFreeTeam {
                LabeledContent("App IDs left", value: "\(manager.appIDsLeft) of \(AccountManager.appIDLimit)")
                if manager.appIDsLeft < AccountManager.appIDLimit, let date = manager.nextAppIDFreed {
                    LabeledContent("Next ID expires in", value: date.formatted(date: .abbreviated, time: .shortened))
                }
            }
            ForEach(manager.activeAppIDs, id: \.identifier) { appID in
                VStack(alignment: .leading, spacing: 2) {
                    Text(appID.name)
                    Text(appID.bundleIdentifier)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("App IDs")
        } footer: {
            if manager.isFreeTeam {
                Text("Free accounts can only have 10 app IDs. Each app ID expires 10 days from its creation")
            }
        }
    }

    private var certificateSection: some View {
        Section {
            if manager.certificates.isEmpty {
                Text("No certificates").foregroundStyle(.secondary)
            }
            ForEach(manager.certificates, id: \.serialNumber) { certificate in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AccountManager.title(certificate))
                        if let date = certificate.expirationDate {
                            Text("Expires \(date.formatted(date: .abbreviated, time: .omitted))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if manager.revoking == certificate.serialNumber {
                        ProgressView()
                    } else {
                        Button("Revoke", role: .destructive) { confirming = certificate }
                            .buttonStyle(.borderless)
                            .disabled(manager.revoking != nil)
                    }
                }
            }
            if let error = manager.revokeError {
                Text(error).foregroundStyle(Theme.failure)
            }
        } header: {
            Text("Certificates")
        } footer: {
            Text("Only do this if PlayLoader stops installation for cert limit")
        }
    }
}

struct AppIDCounter: View {
    @ObservedObject var manager: AccountManager

    var body: some View {
        HStack(spacing: 6) {
            switch manager.state {
            case .idle, .loading:
                ProgressView().controlSize(.small)
                Text("Checking App IDs")
            case .loaded where manager.isFreeTeam:
                Image(systemName: manager.appIDsLeft > 0 ? "app.badge" : "exclamationmark.triangle.fill")
                Text("\(manager.appIDsLeft) of \(AccountManager.appIDLimit) App IDs left")
            case .loaded:
                EmptyView()
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                Text("Error while checking App IDs: Couldn't check App IDs")
            }
        }
        .foregroundStyle(manager.state == .loaded && manager.appIDsLeft == 0 ? Theme.failure : .secondary)
        .task { if manager.state == .idle { await manager.load() } }
    }
}
