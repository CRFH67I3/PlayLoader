import Foundation

enum DownloadError: LocalizedError {
    case httpStatus(Int)
    case empty

    var errorDescription: String? {
        switch self {
        case .httpStatus(let code): "The download failed (HTTP \(code))."
        case .empty: "The download was empty."
        }
    }
}

final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var result: Result<URL, Error>?
    private let progress: @Sendable (Int64, Int64) -> Void
    private let destination: URL

    private init(destination: URL, progress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.destination = destination
        self.progress = progress
    }

    static func download(_ url: URL, progress: @escaping @Sendable (_ received: Int64, _ total: Int64) -> Void) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("ipa")

        let delegate = Downloader(destination: destination, progress: progress)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: url)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.lock.withLock { delegate.continuation = continuation }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let outcome: Result<URL, Error>
        let http = downloadTask.response as? HTTPURLResponse
        Log.add("download response \(http?.statusCode ?? 0) from \(http?.url?.host ?? "unknown"), \(http?.mimeType ?? "no type")", .install)
        if let status = http?.statusCode, status != 200 {
            outcome = .failure(DownloadError.httpStatus(status))
        } else {
            do {
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: location, to: destination)
                let size = (try FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? Int) ?? 0
                Log.add("downloaded \(size) bytes", .install)
                outcome = size > 0 ? .success(destination) : .failure(DownloadError.empty)
            } catch {
                outcome = .failure(error)
            }
        }
        lock.withLock { result = outcome }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (continuation, outcome): (CheckedContinuation<URL, Error>?, Result<URL, Error>) = lock.withLock {
            defer { self.continuation = nil }
            if let error {
                Log.add("download failed: \(Log.describe(error))", .install)
                return (self.continuation, .failure(error))
            }
            return (self.continuation, result ?? .failure(DownloadError.empty))
        }
        continuation?.resume(with: outcome)
    }
}
