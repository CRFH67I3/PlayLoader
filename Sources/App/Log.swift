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

    nonisolated static var fileURL: URL { LogFile.shared.url }

    nonisolated static func add(_ message: String, _ category: Category) {
        Logger(subsystem: "com.playloader.playloader", category: category.rawValue).notice("\(message, privacy: .public)")
        let entry = LogEntry(date: Date(), category: category, message: message)
        LogFile.shared.write(line(entry))
        Task { @MainActor in shared.append(entry) }
    }

    private func append(_ entry: LogEntry) {
        entries.append(entry)
        if entries.count > Self.limit {
            entries.removeFirst(entries.count - Self.limit)
        }
    }

    func clear() {
        entries.removeAll()
        LogFile.shared.clear()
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

    nonisolated private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    nonisolated static func line(_ entry: LogEntry) -> String {
        "\(timeFormatter.string(from: entry.date)) [\(entry.category.rawValue)] \(entry.message)"
    }
}

private final class LogFile: @unchecked Sendable {
    static let shared = LogFile()
    private static let maxSize = 5_000_000

    let url: URL
    private let lock = NSLock()
    private var handle: FileHandle?

    private init() {
        let manager = FileManager.default
        let folder = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        url = folder.appendingPathComponent("PlayLoader.log")
        if let size = try? manager.attributesOfItem(atPath: url.path)[.size] as? Int, size > Self.maxSize {
            let previous = folder.appendingPathComponent("PlayLoader.previous.log")
            try? manager.removeItem(at: previous)
            try? manager.moveItem(at: url, to: previous)
        }
        if !manager.fileExists(atPath: url.path) {
            manager.createFile(atPath: url.path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
        append("--- \(Date().formatted(.iso8601)) ---")
    }

    func write(_ line: String) {
        lock.withLock { append(line) }
    }

    func clear() {
        lock.withLock {
            try? handle?.truncate(atOffset: 0)
        }
    }

    private func append(_ line: String) {
        try? handle?.write(contentsOf: Data((line + "\n").utf8))
    }
}
