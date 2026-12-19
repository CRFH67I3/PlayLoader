import Foundation

enum InstallSource: Equatable {
    case nightly(NightlySource)
    case url(URL)
    case file(URL)

    var title: String {
        switch self {
        case .nightly(let source): source.title
        case .url(let url): url.deletingPathExtension().lastPathComponent
        case .file(let url): url.deletingPathExtension().lastPathComponent
        }
    }
}

struct InstalledApp: Equatable {
    let name: String
    let destination: InstallationDestination
    let isSideStore: Bool
}

@MainActor
final class InstallController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case running(InstallSource, InstallProgress)
        case done(InstalledApp)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var certificateLimit = false
    @Published private(set) var builds: [NightlySource: NightlyBuild] = [:]

    private var task: Task<Void, Never>?

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    func loadBuilds() {
        guard builds.isEmpty else { return }
        for source in NightlySource.allCases {
            Task { builds[source] = await source.latest() }
        }
    }

    func install(_ source: InstallSource, to destination: InstallationDestination, account: AccountController) {
        guard !isRunning else { return }
        Log.add("install started: \(Self.describe(source)), target \(destination)", .install)
        certificateLimit = false
        phase = .running(source, InstallProgress(step: .download, fraction: 0))
        KeepAlive.shared.start()
        task = Task {
            defer { KeepAlive.shared.stop() }
            var downloaded: URL?
            defer { if let downloaded { try? FileManager.default.removeItem(at: downloaded) } }
            do {
                let ipa: URL
                switch source {
                case .nightly(let nightly):
                    let cached = builds[nightly]
                    let build = if let cached { cached } else { await nightly.latest() }
                    Log.add("nightly \(nightly.title) at \(build.url.absoluteString), size \(build.size.map(String.init) ?? "unknown"), updated \(build.updated.map { "\($0)" } ?? "unknown")", .install)
                    ipa = try await download(build.url, for: source)
                    downloaded = ipa
                case .url(let url):
                    ipa = try await download(url, for: source)
                    downloaded = ipa
                case .file(let url):
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ipa")
                    try FileManager.default.copyItem(at: url, to: copy)
                    Log.add("copied \(url.lastPathComponent), accessing \(accessing)", .install)
                    ipa = copy
                    downloaded = copy
                }
                try Task.checkCancellation()
                let provisioner = try await account.provisioner(for: destination)
                Log.add(provisioner == nil ? "no signing account, app must already be signed" : "signing account ready", .install)
                var lastStep: InstallStep?
                var lastDetail: String?
                let isSideStore = try await AppInstaller.install(ipa: ipa, to: destination, provisioner: provisioner) { progress in
                    if progress.step != lastStep || (progress.detail != nil && progress.detail != lastDetail) {
                        Log.add("step \(progress.step)\(progress.detail.map { ": \($0)" } ?? "")", .install)
                        lastStep = progress.step
                        lastDetail = progress.detail
                    }
                    guard case .running(let current, _) = self.phase else { return }
                    self.phase = .running(current, progress)
                }
                Log.add("install finished: \(source.title)", .install)
                if provisioner != nil { account.manager.reset() }
                phase = .done(InstalledApp(name: source.title, destination: destination, isSideStore: isSideStore))
            } catch is CancellationError {
                Log.add("install cancelled", .install)
                phase = .idle
            } catch let error as URLError where error.code == .cancelled {
                Log.add("install cancelled", .install)
                phase = .idle
            } catch AccountError.sessionExpired {
                Log.add("install stopped, sign-in expired", .install)
                account.sessionExpired()
                phase = .failed("Your Apple ID sign-in has expired. Go back and sign in again.")
            } catch {
                Log.add("install failed: \(Log.describe(error))", .install)
                if case ProvisioningError.certificateLimit = error { certificateLimit = true }
                account.manager.reset()
                phase = .failed(Self.describe(error))
            }
        }
    }

    func cancel() {
        Log.add("cancel requested", .install)
        task?.cancel()
    }

    func reset() {
        certificateLimit = false
        phase = .idle
    }

    private nonisolated static func describe(_ source: InstallSource) -> String {
        switch source {
        case .nightly(let nightly): "nightly \(nightly.title)"
        case .url(let url): "link \(url.absoluteString)"
        case .file(let url): "file \(url.lastPathComponent)"
        }
    }

    private func download(_ url: URL, for source: InstallSource) async throws -> URL {
        Log.add("downloading \(url.absoluteString)", .install)
        return try await Downloader.download(url) { received, total in
            let fraction = total > 0 ? Double(received) / Double(total) : 0
            let detail = total > 0
                ? "\(Self.megabytes(received)) of \(Self.megabytes(total))"
                : Self.megabytes(received)
            Task { @MainActor in
                guard case .running(let current, let progress) = self.phase, progress.step == .download else { return }
                self.phase = .running(current, InstallProgress(step: .download, fraction: fraction, detail: detail))
            }
        }
    }

    nonisolated static func describe(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else { return error.localizedDescription }
        switch decoding {
        case .keyNotFound(let key, let context):
            return "The device sent a reply without \"\(path(context.codingPath + [key]))\"."
        case .valueNotFound(_, let context), .typeMismatch(_, let context), .dataCorrupted(let context):
            return "The device sent a reply PlayLoader couldn't read (\(path(context.codingPath)))."
        @unknown default:
            return error.localizedDescription
        }
    }

    nonisolated private static func path(_ keys: [CodingKey]) -> String {
        keys.map(\.stringValue).joined(separator: ".")
    }

    nonisolated static func megabytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
