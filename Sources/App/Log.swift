import Foundation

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
        let entry = LogEntry(date: Date(), category: category, message: message)
        let text = line(entry)
        print(text)
        LogFile.shared.write(text)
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

    nonisolated fileprivate static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    nonisolated private static let dateFormatter = formatter("yyyy-MM-dd HH:mm:ss.SSS")

    nonisolated static func line(_ entry: LogEntry) -> String {
        "\(dateFormatter.string(from: entry.date)) [\(entry.category.rawValue)] \(entry.message)"
    }
}

private final class LogFile: @unchecked Sendable {
    static let shared = LogFile()
    private static let keptSessions = 50

    let url: URL
    private let lock = NSLock()
    private var handle: FileHandle?

    private init() {
        let manager = FileManager.default
        let folder = manager.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs", isDirectory: true)
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = Log.formatter("yyyy-MM-dd-HH-mm-ss").string(from: Date())
        url = folder.appendingPathComponent("\(name)-PlayLoader.log")
        manager.createFile(atPath: url.path, contents: nil)
        handle = try? FileHandle(forWritingTo: url)

        let sessions = ((try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasSuffix("-PlayLoader.log") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in sessions.dropFirst(Self.keptSessions) {
            try? manager.removeItem(at: old)
        }
    }

    func write(_ line: String) {
        lock.withLock {
            try? handle?.write(contentsOf: Data((line + "\n").utf8))
        }
    }

    func clear() {
        lock.withLock {
            try? handle?.truncate(atOffset: 0)
        }
    }
}
