import Foundation
import Security
import StosSign

enum AccountError: Error {
    case sessionExpired
}

@MainActor
final class AccountController: ObservableObject {
    enum Phase: Equatable {
        case signedOut
        case working
        case needsCode
        case signedIn(appleID: String, team: String?)
    }

    @Published private(set) var phase: Phase = .signedOut
    @Published private(set) var error: String?
    @Published private(set) var anisetteServer: String
    @Published private(set) var anisetteServers: [String] = AnisettePool.builtIn
    @Published private(set) var anisetteSelection: String?
    @Published private(set) var cooldownUntil: Date?

    private let pool = AnisettePool()
    private(set) lazy var manager = AccountManager(account: self)
    private var codeReply: ((String?) -> Void)?
    private var restored = false

    static let cooldown: TimeInterval = 120

    init() {
        anisetteServer = AnisettePool.builtIn[0]
    }

    func loadAnisetteServers() {
        Task {
            await pool.refreshList()
            await syncAnisette()
        }
    }

    func selectAnisette(_ server: String?) {
        Task {
            await pool.select(server)
            await syncAnisette()
        }
    }

    private func syncAnisette() async {
        anisetteServers = await pool.servers
        anisetteSelection = await pool.selected
        anisetteServer = await pool.current
    }

    var isSignedIn: Bool {
        if case .signedIn = phase { return true }
        return false
    }

    func restore() {
        guard !restored else { return }
        restored = true
        Task {
            await syncAnisette()
            if let saved = SessionStore.load() {
                Log.add("restored saved sign-in", .account)
                phase = .signedIn(appleID: saved.appleID, team: saved.teamName)
            }
        }
    }

    func signIn(appleID: String, password: String) {
        if let cooldownUntil, cooldownUntil > .now { return }
        error = nil
        phase = .working
        Log.add("sign in started", .account)
        Task {
            do {
                let anisette = try await pool.fetch()
                Log.add("authenticating with apple", .account)
                let (account, session) = try await Authentication.authenticate(
                    appleID: appleID,
                    password: password,
                    anisetteData: anisette,
                    verificationHandler: { [weak self] reply in
                        await self?.askForCode(reply)
                    }
                )
                var saved = SavedSession(appleID: appleID, dsid: session.dsid, authToken: session.authToken, account: account)
                SessionStore.save(saved)
                Log.add("signed in, session saved", .account)
                phase = .signedIn(appleID: appleID, team: nil)
                Log.add("fetching teams", .account)
                if let team = try? await AppleAPI.shared.fetchTeamsForAccount(account: account, session: session).first {
                    Log.add("team found, type \(team.type)", .account)
                    saved.teamID = team.identifier
                    saved.teamName = team.name
                    SessionStore.save(saved)
                    phase = .signedIn(appleID: appleID, team: team.name)
                }
            } catch {
                Log.add("sign in failed: \(Log.describe(error))", .account)
                codeReply = nil
                handle(error)
                phase = .signedOut
            }
            await syncAnisette()
        }
    }

    private func askForCode(_ reply: @escaping (String?) -> Void) {
        Log.add("apple asked for a verification code", .account)
        codeReply = reply
        phase = .needsCode
    }

    func submit(code: String) {
        guard let reply = codeReply else { return }
        Log.add("verification code submitted", .account)
        codeReply = nil
        error = nil
        phase = .working
        reply(code)
    }

    func signOut() {
        Log.add("signed out", .account)
        codeReply?(nil)
        codeReply = nil
        SessionStore.clear()
        manager.reset()
        error = nil
        phase = .signedOut
    }

    func sessionExpired() {
        Log.add("session expired, cleared saved sign-in", .account)
        SessionStore.clear()
        manager.reset()
        phase = .signedOut
        error = "Your sign-in expired. Sign in again."
    }

    func provisioner(for destination: InstallationDestination) async throws -> Provisioner? {
        guard isSignedIn, SessionStore.load() != nil else {
            Log.add("not signed in, skipping signing", .account)
            return nil
        }
        guard let device = PairingStore.pairedDevice(for: destination) else {
            Log.add("no paired device info", .account)
            throw ProvisioningError.notPaired
        }
        let (team, session) = try await signingTeam()
        return Provisioner(team: team, session: session, device: device, anisette: pool)
    }

    func refreshAnisette(_ session: AppleAPISession) async throws {
        session.anisetteData = try await pool.fetch()
    }

    func signingTeam() async throws -> (Team, AppleAPISession) {
        guard isSignedIn, var saved = SessionStore.load() else { throw AccountError.sessionExpired }
        let session = AppleAPISession(dsid: saved.dsid, authToken: saved.authToken, anisetteData: try await pool.fetch())
        let teams: [Team]
        do {
            Log.add("fetching teams for signing", .account)
            teams = try await AppleAPI.shared.fetchTeamsForAccount(account: saved.account, session: session)
        } catch AppleAPIError.customError(let code, _) where Self.expiredCodes.contains(code) {
            Log.add("session expired (\(code))", .account)
            throw AccountError.sessionExpired
        } catch {
            Log.add("team fetch failed: \(Log.describe(error))", .account)
            throw error
        }
        Log.add("\(teams.count) team\(teams.count == 1 ? "" : "s") found", .account)
        guard let team = teams.first(where: { $0.identifier == saved.teamID }) ?? teams.first else { throw AppleAPIError.noTeams }
        if saved.teamID != team.identifier {
            saved.teamID = team.identifier
            saved.teamName = team.name
            SessionStore.save(saved)
        }
        return (team, session)
    }

    private static let expiredCodes: Set<Int> = [-20101, -22406, -22407, 1100]

    private func handle(_ error: Error) {
        self.error = Self.describe(error)
        switch error {
        case AppleAPIError.accountLocked:
            cooldownUntil = Date.now.addingTimeInterval(Self.cooldown)
        case AppleAPIError.customError(let code, _) where code != 0:
            cooldownUntil = Date.now.addingTimeInterval(Self.cooldown)
        default:
            break
        }
    }

    nonisolated static func describe(_ error: Error) -> String {
        switch error {
        case AppleAPIError.incorrectCredentials:
            return "Your Apple ID or password is incorrect."
        case AppleAPIError.customError(let code, let message):
            let text = message.isEmpty ? "Apple rejected the sign-in." : message
            return "\(text) (\(code))"
        case AppleAPIError.incorrectVerificationCode:
            return "That code didn't work. Check it and try again."
        case let error as AnisettePoolError:
            return error.localizedDescription
        case let error as URLError where error.code == .notConnectedToInternet:
            return "You're offline. Connect to the internet and try again."
        default:
            return error.localizedDescription
        }
    }
}

struct SavedSession: Codable {
    var appleID: String
    var dsid: String
    var authToken: String
    var account: Account
    var teamID: String?
    var teamName: String?
}

enum SessionStore {
    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "com.playloader.playloader.session",
        kSecAttrAccount: "apple"
    ]

    static func load() -> SavedSession? {
        var search = query
        search[kSecReturnData] = true
        search[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(SavedSession.self, from: data)
    }

    static func save(_ session: SavedSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func clear() {
        SecItemDelete(query as CFDictionary)
    }
}
