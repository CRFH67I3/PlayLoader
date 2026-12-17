import Foundation
import os

struct LogEntry: Identifiable {
    let id = UUID()
    let date: Date
    let category: Log.Category
    let message: String
}

@MainActor
final class Log: ObservableObject {
    enum Category: String {
        case app, update, connection, pairing, account, install
    }

    static let shared = Log()
    private static let limit = 5000

    @Published private(set) var entries: [LogEntry] = []

    nonisolated static func add(_ message: String, _ category: Category) {
        Logger(subsystem: "com.playloader.playloader", category: category.rawValue).notice("\(message, privacy: .public)")
        let date = Date()
        Task { @MainActor in shared.append(LogEntry(date: date, category: category, message: message)) }
    }

    private func append(_ entry: LogEntry) {
        entries.append(entry)
        if entries.count > Self.limit {
            entries.removeFirst(entries.count - Self.limit)
        }
    }

    func clear() {
        entries.removeAll()
    }

    var text: String {
        entries.map(Self.line).joined(separator: "\n")
    }

    nonisolated static func describe(_ error: Error) -> String {
        let ns = error as NSError
        return "\(error) | \(error.localizedDescription) | \(ns.domain) \(ns.code)"
    }

    nonisolated static var deviceModel: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    static func line(_ entry: LogEntry) -> String {
        "\(timeFormatter.string(from: entry.date)) [\(entry.category.rawValue)] \(entry.message)"
    }
}
