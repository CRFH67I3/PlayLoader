import Foundation

struct NightlyBuild: Equatable {
    var url: URL
    var size: Int?
    var updated: Date?
}

enum NightlySource: String, CaseIterable {
    case sideStore
    case liveContainer

    var title: String {
        switch self {
        case .sideStore: "SideStore"
        case .liveContainer: "SideStore + LiveContainer"
        }
    }

    var repository: String {
        switch self {
        case .sideStore: "SideStore/SideStore"
        case .liveContainer: "LiveContainer/LiveContainer"
        }
    }

    var assetName: String {
        switch self {
        case .sideStore: "SideStore.ipa"
        case .liveContainer: "LiveContainer+SideStore.ipa"
        }
    }

    var directURL: URL {
        URL(string: "https://github.com/\(repository)/releases/download/nightly/\(assetName)")!
    }

    var releaseAPI: URL {
        URL(string: "https://api.github.com/repos/\(repository)/releases/tags/nightly")!
    }

    func latest(session: URLSession = .shared) async -> NightlyBuild {
        var request = URLRequest(url: releaseAPI, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let build = parse(data) else {
            return NightlyBuild(url: directURL)
        }
        return build
    }

    func parse(_ data: Data) -> NightlyBuild? {
        guard let release = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = release["assets"] as? [[String: Any]],
              let asset = assets.first(where: { $0["name"] as? String == assetName }),
              let link = asset["browser_download_url"] as? String,
              let url = URL(string: link), url.scheme == "https" else {
            return nil
        }
        let updated = (asset["updated_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        return NightlyBuild(url: url, size: asset["size"] as? Int, updated: updated)
    }
}

enum CustomIPA {
    static func url(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }
}
