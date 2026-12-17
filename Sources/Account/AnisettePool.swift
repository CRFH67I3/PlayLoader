import Foundation
import Security
import StosSign
import StosSign_Anisette

enum AnisettePoolError: LocalizedError {
    case allServersFailed
    case serverFailed(String)
    case timedOut

    var errorDescription: String? {
        switch self {
        case .allServersFailed:
            "None of the anisette servers answered. Check your internet connection and try again."
        case .serverFailed(let host):
            "The anisette server \(host) isn't working right now. Pick another server or use Automatic."
        case .timedOut:
            nil
        }
    }
}

actor AnisettePool {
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
    private let listSession: URLSession
    private let defaults: UserDefaults
    private let listSource: URL?
    private let timeout: TimeInterval

    init(
        servers: [String] = AnisettePool.builtIn,
        listSource: URL? = AnisettePool.listURL,
        defaults: UserDefaults = .standard,
        timeout: TimeInterval = 15
    ) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        listSession = URLSession(configuration: configuration)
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

    func fetch() async throws -> AnisetteData {
        if let selected {
            do {
                return try await fetch(from: selected)
            } catch {
                Log.add("selected anisette server failed", .account)
                throw AnisettePoolError.serverFailed(URL(string: selected)?.host ?? selected)
            }
        }

        await refreshList()
        let start = servers.firstIndex(of: current) ?? 0
        for offset in 0..<servers.count {
            let server = servers[(start + offset) % servers.count]
            guard let data = try? await fetch(from: server) else {
                Log.add("trying the next anisette server", .account)
                continue
            }
            current = server
            defaults.set(server, forKey: Self.currentKey)
            return data
        }
        Log.add("every anisette server failed", .account)
        throw AnisettePoolError.allServersFailed
    }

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
        guard let listSource, let (data, _) = try? await listSession.data(from: listSource) else {
            Log.add("anisette server list unavailable, using built-in list", .account)
            return
        }
        let listed = Self.parseList(data)
        for server in listed where !servers.contains(server) {
            servers.append(server)
        }
        Log.add("anisette server list loaded, \(listed.count) listed, \(servers.count) total", .account)
    }

    private func fetch(from server: String) async throws -> AnisetteData {
        guard let url = URL(string: server) else { throw AnisettePoolError.serverFailed(server) }
        let stored = AnisetteIdentityStore.load()
        Log.add("anisette from \(url.host ?? server), identity \(stored == nil ? "new" : "stored")", .account)
        let response: AnisetteResponse
        do {
            response = try await withTimeout(timeout) {
                try await AnisetteManager().getAnisetteData(anisetteURL: url, identifier: stored?.identifier, adiPb: stored?.adiPb)
            }
        } catch {
            Log.add("anisette from \(url.host ?? server) failed: \(Log.describe(error))", .account)
            throw error
        }
        if let identifier = response.localIdentifier, let adiPb = response.adiPb,
           stored?.identifier != identifier || stored?.adiPb != adiPb {
            AnisetteIdentityStore.save(AnisetteIdentity(identifier: identifier, adiPb: adiPb))
            Log.add("anisette identity saved", .account)
        }
        Log.add("anisette ok from \(url.host ?? server)", .account)
        return response.anisette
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

private func withTimeout<T>(_ seconds: TimeInterval, _ operation: @escaping () async throws -> T) async throws -> T {
    let gate = Gate()
    return try await withCheckedThrowingContinuation { continuation in
        Task {
            do {
                let value = try await operation()
                if gate.open() { continuation.resume(returning: value) }
            } catch {
                if gate.open() { continuation.resume(throwing: error) }
            }
        }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if gate.open() { continuation.resume(throwing: AnisettePoolError.timedOut) }
        }
    }
}

private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var opened = false

    func open() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if opened { return false }
        opened = true
        return true
    }
}

private struct AnisetteIdentity: Codable {
    var identifier: String
    var adiPb: String
}

private enum AnisetteIdentityStore {
    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "com.playloader.playloader.anisette",
        kSecAttrAccount: "identity"
    ]

    static func load() -> AnisetteIdentity? {
        var search = query
        search[kSecReturnData] = true
        search[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(AnisetteIdentity.self, from: data)
    }

    static func save(_ identity: AnisetteIdentity) {
        guard let data = try? JSONEncoder().encode(identity) else { return }
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}
