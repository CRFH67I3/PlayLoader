import SwiftUI
import UIKit

struct AdvancedView: View {
    @ObservedObject var updates: UpdateChecker
    @ObservedObject private var log = Log.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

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
                    Button("Report a Bug") {
                        Log.add("opening bug report", .app)
                        openURL(BugReport.url(logs: log.entries))
                    }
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

@MainActor
enum BugReport {
    private static let logBudget = 5000

    static func url(logs: [LogEntry]) -> URL {
        var lines: [String] = []
        var size = 0
        for entry in logs.reversed() {
            let line = Log.line(entry)
            let cost = (line.addingPercentEncoding(withAllowedCharacters: .alphanumerics)?.count ?? line.count) + 3
            if size + cost > logBudget { break }
            size += cost
            lines.insert(line, at: 0)
        }
        var components = URLComponents(string: "https://github.com/PlayLoader/PlayLoader/issues/new")!
        components.queryItems = [
            URLQueryItem(name: "template", value: "bug_report.yml"),
            URLQueryItem(name: "device", value: Log.deviceModel),
            URLQueryItem(name: "ipados-version", value: UIDevice.current.systemVersion),
            URLQueryItem(name: "playloader-version", value: "\(UpdateChecker.version) (\(UpdateChecker.build))"),
            URLQueryItem(name: "logs", value: lines.isEmpty ? "" : "```\n\(lines.joined(separator: "\n"))\n```")
        ]
        return components.url!
    }
}
