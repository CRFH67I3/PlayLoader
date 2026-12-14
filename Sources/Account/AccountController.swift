import Foundation
import YupsetteCore

@MainActor
final class AccountController: ObservableObject {
    enum Phase: Equatable {
        case signedOut
        case working
        case needsCode(AuthChallenge)
        case signedIn(appleID: String, team: String?)
    }

    @Published private(set) var phase: Phase = .signedOut
    @Published private(set) var error: String?
    @Published private(set) var anisetteServer: String
    @Published private(set) var anisetteServers: [String] = AnisettePool.builtIn
    @Published private(set) var anisetteSelection: String?
    @Published private(set) var cooldownUntil: Date?

    private let pool = AnisettePool()
    private let anisette: CachedAnisetteProvider
    private let sessionStore = KeychainAppleSessionStore()
    private var auth: FortivaAppleAuthService?
    private var restored = false

    private enum Keys {
        static let userID = "anisetteUserID"
        static let deviceID = "anisetteDeviceID"
    }

    static let cooldown: TimeInterval = 120

    init() {
        anisette = CachedAnisetteProvider(provider: pool)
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
            if let session = try? await sessionStore.load(), !session.isExpired {
                phase = .signedIn(appleID: session.appleID, team: session.teamName)
                await loadTeam()
            }
        }
    }

    func signIn(appleID: String, password: String) {
        if let cooldownUntil, cooldownUntil > .now { return }
        error = nil
        phase = .working
        Task {
            do {
                let auth = makeAuthService()
                self.auth = auth
                switch try await auth.signIn(AppleIDCredentials(appleID: appleID, password: password)) {
                case .authenticated:
                    await finishSignIn(appleID: appleID)
                case .challenge(let challenge):
                    phase = .needsCode(challenge)
                }
            } catch {
                handle(error)
                phase = .signedOut
            }
            await syncAnisette()
        }
    }

    func submit(code: String, for challenge: AuthChallenge) {
        error = nil
        phase = .working
        Task {
            do {
                guard let auth else { throw AuthCoreError.invalidToken }
                let session = try await auth.completeTwoFactor(challengeID: challenge.id, code: code)
                await finishSignIn(appleID: session.appleID)
            } catch {
                self.error = Self.describe(error)
                phase = .needsCode(challenge)
            }
        }
    }

    func sendSMS(for challenge: AuthChallenge) {
        error = nil
        Task {
            do {
                guard let auth else { return }
                phase = .needsCode(try await auth.switchTwoFactorToSMS(challengeID: challenge.id))
            } catch {
                self.error = Self.describe(error)
            }
        }
    }

    func resendCode(for challenge: AuthChallenge) {
        error = nil
        Task {
            do {
                guard let auth else { return }
                try await auth.resendTwoFactorCode(challengeID: challenge.id)
            } catch {
                self.error = Self.describe(error)
            }
        }
    }

    func signOut() {
        Task {
            try? await auth?.signOut()
            try? await sessionStore.clear()
            auth = nil
            error = nil
            phase = .signedOut
        }
    }

    /// Apple stopped accepting the saved session, so drop it and ask for a new sign-in.
    func sessionExpired() {
        Task { try? await sessionStore.clear() }
        auth = nil
        phase = .signedOut
        error = "Your sign-in expired. Sign in again."
    }

    private func finishSignIn(appleID: String) async {
        phase = .signedIn(appleID: appleID, team: nil)
        await loadTeam()
    }

    private func loadTeam() async {
        guard var session = try? await sessionStore.load() else { return }
        let client = DeveloperServicesClient(session: session, anisetteProvider: anisette)
        guard let team = try? await client.listTeams().first else { return }
        session.teamID = team.id
        session.teamName = team.name
        try? await sessionStore.save(session)
        if case .signedIn(let appleID, _) = phase {
            phase = .signedIn(appleID: appleID, team: team.name)
        }
    }

    /// A provisioner for the signed-in team, or nil when nobody is signed in.
    func provisioner() async throws -> Provisioner? {
        guard isSignedIn, var session = try await sessionStore.load(), !session.isExpired else { return nil }
        guard let device = PairingStore.deviceInfo else { throw ProvisioningError.notPaired }
        let client = DeveloperServicesClient(session: session, anisetteProvider: anisette)
        if session.teamID == nil, let team = try await client.listTeams().first {
            session.teamID = team.id
            session.teamName = team.name
            try? await sessionStore.save(session)
        }
        guard let teamID = session.teamID else { throw DeveloperCoreError.missingTeam }
        return Provisioner(developer: client, teamID: teamID, device: device)
    }

    private func handle(_ error: Error) {
        self.error = Self.describe(error)
        if case SrpAuthenticationError.serverRejected(let code, _) = error, code != -22406 {
            cooldownUntil = Date.now.addingTimeInterval(Self.cooldown)
        }
    }

    private func makeAuthService() -> FortivaAppleAuthService {
        let userID = Self.storedIdentifier(Keys.userID)
        let deviceID = Self.storedIdentifier(Keys.deviceID)
        return FortivaAppleAuthService(
            gsa: GSATransport(anisetteProvider: anisette, userID: userID, deviceID: deviceID),
            twoFactor: TwoFactorTransport(anisetteProvider: anisette),
            anisetteProvider: anisette,
            sessionStore: sessionStore,
            userID: userID,
            deviceID: deviceID
        )
    }

    nonisolated static func describe(_ error: Error) -> String {
        switch error {
        case SrpAuthenticationError.serverRejected(let code, let message):
            if code == -22406 { return "Your Apple ID or password is incorrect." }
            let text = message.flatMap { $0.isEmpty ? nil : $0 } ?? "Apple rejected the sign-in."
            return "\(text) (\(code))"
        case SrpAuthenticationError.appTokenRejected(let code):
            return "Apple didn't issue an Xcode token for this account. (\(code))"
        case let error as AnisettePoolError:
            return error.localizedDescription
        case let error as AnisetteV3Error:
            return "Anisette failed: \(error)."
        case TwoFactorTransportError.httpStatus(let status):
            return "Apple didn't send a code. (HTTP \(status))"
        case TwoFactorTransportError.noTrustedPhone:
            return "This Apple ID has no trusted phone number for text messages."
        case AuthCoreError.challengeRejected:
            return "That code didn't work. Check it and try again."
        case AuthCoreError.anisetteUnavailable:
            return AnisettePoolError.allServersFailed.localizedDescription
        case let error as URLError where error.code == .notConnectedToInternet:
            return "You're offline. Connect to the internet and try again."
        default:
            return error.localizedDescription
        }
    }

    private static func storedIdentifier(_ key: String) -> String {
        if let value = UserDefaults.standard.string(forKey: key) {
            return value
        }
        let value = UUID().uuidString.uppercased()
        UserDefaults.standard.set(value, forKey: key)
        return value
    }
}
