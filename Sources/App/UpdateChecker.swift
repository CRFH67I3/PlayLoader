import Foundation

@MainActor
final class UpdateChecker: ObservableObject {
    enum State: Equatable {
        case checking
        case upToDate
        case available(version: String, url: URL)
        case failed
    }

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    private static let latestRelease = URL(string: "https://api.github.com/repos/PlayLoader/PlayLoader/releases/latest")!

    @Published private(set) var state: State = .checking

    var updateAvailable: Bool {
        if case .available = state { return true }
        return false
    }

    func check() async {
        state = .checking
        Log.add("checking for updates, current version \(Self.version)\(Self.isNightly(Self.version) ? " (nightly)" : "")", .update)
        var request = URLRequest(url: Self.latestRelease, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200,
                  let release = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = release["tag_name"] as? String else {
                throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "GitHub returned \(status)"])
            }
            let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let assets = release["assets"] as? [[String: Any]] ?? []
            let zip = assets.first { ($0["name"] as? String)?.hasSuffix(".zip") == true }?["browser_download_url"] as? String
            guard Self.isNewer(latest, than: Self.version),
                  let link = zip ?? release["html_url"] as? String,
                  let url = URL(string: link) else {
                state = .upToDate
                Log.add("up to date, latest release is \(latest)", .update)
                return
            }
            state = .available(version: latest, url: url)
            Log.add("update available: \(latest)", .update)
        } catch {
            state = .failed
            Log.add("update check failed: \(error.localizedDescription)", .update)
        }
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let lhs = numbers(candidate)
        let rhs = numbers(current)
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return isNightly(current) && !isNightly(candidate)
    }

    static func isNightly(_ version: String) -> Bool {
        version.range(of: #"n\d{8}$"#, options: .regularExpression) != nil
    }

    private static func numbers(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }
}
