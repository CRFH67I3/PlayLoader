import Foundation
import YupsetteCore

enum AnisettePoolError: LocalizedError {
    case allServersFailed
    case serverFailed(String)

    var errorDescription: String? {
        switch self {
        case .allServersFailed:
            "None of the anisette servers answered. Check your internet connection and try again."
        case .serverFailed(let host):
            "The anisette server \(host) isn't working right now. Pick another server or use Automatic."
        }
    }
}

/// Anisette v3 from SideStore's servers. One provisioned identity is shared by
/// every server, so switching servers doesn't change how Apple sees this device.
actor AnisettePool: AnisetteProvider {
    static let builtIn = [
        "https://ani.sidestore.io",
        "https://ani.sidestore.app",
        "https://ani.sidestore.zip",
        "https://ani.846969.xyz",
        "https://new.ani.sidestore.io",
        "https://mac-ani.jkcoxson.com",
        "https://ani.jkcoxson.com",
        "https://ani.npeg.us",
        "https://ani.xu30.top",
        "https://ani.sjwon0368.dpdns.org",
        "https://omni.ethxn.xyz",
        "https://ani.jaydenha.uk",
        "https://ani.uwucloud.fun",
        "https://anisette.crystall1ne.dev",
        "https://ani3server.fly.dev",
        "https://anisette.wedotstud.io",
        "https://anisette.lillq.me",
        "https://ani.idevicehacked.com"
    ]
    static let listURL = URL(string: "https://servers.sidestore.io/servers.json")!
    private static let currentKey = "anisetteServer"
    private static let selectedKey = "anisetteServerSelected"

    private(set) var servers: [String]
    private(set) var selected: String?
    private(set) var current: String
    private var refreshedList = false
    private var providers: [String: RemoteAnisetteV3Provider] = [:]
    private let stateStore: any AnisetteV3StateStore
    private let networking: URLSessionAnisetteV3Networking
    private let listSession: URLSession
    private let defaults: UserDefaults
    private let listSource: URL?
    private let timeout: TimeInterval

    init(
        servers: [String] = AnisettePool.builtIn,
        stateStore: any AnisetteV3StateStore = KeychainAnisetteV3StateStore(),
        listSource: URL? = AnisettePool.listURL,
        defaults: UserDefaults = .standard,
        timeout: TimeInterval = 15
    ) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        listSession = URLSession(configuration: configuration)
        networking = URLSessionAnisetteV3Networking(session: URLSession(configuration: configuration))
        self.stateStore = stateStore
        self.listSource = listSource
        self.defaults = defaults
        self.timeout = timeout
        let selected = defaults.string(forKey: Self.selectedKey)
        var all = servers
        if let selected, !all.contains(selected) { all.append(selected) }
        self.servers = all
        self.selected = selected
        current = selected ?? defaults.string(forKey: Self.currentKey).flatMap { all.contains($0) ? $0 : nil } ?? all[0]
    }

    func fetch(forceRefresh: Bool) async throws -> AnisetteHeaders {
        if let selected {
            do {
                return try await provider(for: selected).fetch(forceRefresh: forceRefresh)
            } catch {
                throw AnisettePoolError.serverFailed(URL(string: selected)?.host ?? selected)
            }
        }

        await refreshList()
        let start = servers.firstIndex(of: current) ?? 0
        for offset in 0..<servers.count {
            let server = servers[(start + offset) % servers.count]
            guard let headers = try? await provider(for: server).fetch(forceRefresh: forceRefresh) else { continue }
            current = server
            defaults.set(server, forKey: Self.currentKey)
            return headers
        }
        throw AnisettePoolError.allServersFailed
    }

    /// Pass nil for automatic, which moves to the next server when one fails.
    func select(_ server: String?) {
        selected = server
        defaults.set(server, forKey: Self.selectedKey)
        if let server {
            current = server
            defaults.set(server, forKey: Self.currentKey)
        }
    }

    func refreshList() async {
        guard !refreshedList else { return }
        refreshedList = true
        guard let listSource, let (data, _) = try? await listSession.data(from: listSource) else { return }
        for server in Self.parseList(data) where !servers.contains(server) {
            servers.append(server)
        }
    }

    private func provider(for server: String) throws -> RemoteAnisetteV3Provider {
        if let provider = providers[server] { return provider }
        guard let url = URL(string: server) else { throw AnisettePoolError.serverFailed(server) }
        let provider = try RemoteAnisetteV3Provider(server: url, stateStore: stateStore, networking: networking, timeout: timeout)
        providers[server] = provider
        return provider
    }

    static func parseList(_ data: Data) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["servers"] as? [[String: Any]] else {
            return []
        }
        return entries.compactMap { entry in
            guard let address = entry["address"] as? String,
                  let url = URL(string: address), url.scheme == "https", url.host != nil else {
                return nil
            }
            return address.hasSuffix("/") ? String(address.dropLast()) : address
        }
    }
}
