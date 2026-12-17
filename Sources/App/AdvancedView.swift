import SwiftUI
import UIKit

struct AdvancedView: View {
    @ObservedObject var updates: UpdateChecker
    @ObservedObject private var log = Log.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("PlayLoader") {
                    LabeledContent("Version", value: "\(UpdateChecker.version) (\(UpdateChecker.build))")
                    LabeledContent("Latest Version") {
                        switch updates.state {
                        case .checking: ProgressView()
                        case .upToDate: Text("Up to date")
                        case .available(let version, _): Text(version)
                        case .failed: Text("Couldn't check")
                        }
                    }
                    LabeledContent(UIDevice.current.systemName, value: UIDevice.current.systemVersion)
                    if case .available(_, let url) = updates.state {
                        Link("Download Update", destination: url)
                    }
                    Button("Check for Updates") {
                        Task { await updates.check() }
                    }
                    .disabled(updates.state == .checking)
                }

                Section {
                    if log.entries.isEmpty {
                        Text("No logs yet")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(log.entries) { entry in
                            Text(Log.line(entry))
                                .font(.footnote.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                } header: {
                    HStack {
                        Text("Logs")
                        Spacer()
                        ShareLink("Share", item: Log.fileURL)
                        Button("Copy") { UIPasteboard.general.string = log.text }
                            .disabled(log.entries.isEmpty)
                        Button("Clear") { log.clear() }
                            .disabled(log.entries.isEmpty)
                    }
                    .textCase(nil)
                }
            }
            .navigationTitle("Advanced")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
