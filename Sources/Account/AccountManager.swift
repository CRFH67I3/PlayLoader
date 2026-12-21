import Foundation
import StosSign

@MainActor
final class AccountManager: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    static let appIDLimit = 10

    @Published private(set) var state: State = .idle
    @Published private(set) var certificates: [Certificate] = []
    @Published private(set) var appIDs: [AppID] = []
    @Published private(set) var isFreeTeam = true
    @Published private(set) var revoking: String?
    @Published private(set) var revokeError: String?

    private unowned let account: AccountController
    private var team: Team?
    private var session: AppleAPISession?
    private var loading: Task<Void, Never>?

    init(account: AccountController) {
        self.account = account
    }

    var activeAppIDs: [AppID] {
        appIDs.filter { ($0.expirationDate ?? .distantFuture) > .now }
    }

    var appIDsLeft: Int {
        max(0, Self.appIDLimit - activeAppIDs.count)
    }

    var nextAppIDFreed: Date? {
        activeAppIDs.compactMap(\.expirationDate).min()
    }

    func reset() {
        state = .idle
        certificates = []
        appIDs = []
        team = nil
        session = nil
        revokeError = nil
    }

    func load() async {
        if loading == nil {
            loading = Task {
                await fetch()
                loading = nil
            }
        }
        await loading?.value
    }

    private func fetch() async {
        state = .loading
        Log.add("loading certificates and app ids", .account)
        do {
            let (team, session) = try await account.signingTeam()
            self.team = team
            self.session = session
            isFreeTeam = team.type == .free
            certificates = try await AppleAPI.shared.fetchCertificatesForTeam(team: team, session: session)
                .sorted { ($0.expirationDate ?? .distantPast) > ($1.expirationDate ?? .distantPast) }
            Log.add("\(certificates.count) certificate\(certificates.count == 1 ? "" : "s"): \(certificates.map(Self.title).joined(separator: ", "))", .account)
            try await account.refreshAnisette(session)
            appIDs = try await AppleAPI.shared.fetchAppIDsForTeam(team: team, session: session)
            Log.add("\(appIDs.count) app id\(appIDs.count == 1 ? "" : "s"), \(activeAppIDs.count) active, free team \(isFreeTeam)", .account)
            state = .loaded
        } catch AccountError.sessionExpired {
            Log.add("session expired while loading certificates", .account)
            account.sessionExpired()
            state = .failed("Your Apple ID login expired")
        } catch {
            Log.add("loading certificates failed: \(Log.describe(error))", .account)
            state = .failed(AccountController.describe(error))
        }
    }

    func revoke(_ certificate: Certificate) async {
        guard let team, let session, revoking == nil else { return }
        revoking = certificate.serialNumber
        revokeError = nil
        Log.add("revoking certificate \(Self.title(certificate))", .account)
        do {
            try await account.refreshAnisette(session)
            _ = try await AppleAPI.shared.revokeCertificate(certificate: certificate, team: team, session: session)
            if let stored = SigningIdentityStore.load(teamID: team.identifier), stored.certificateID == certificate.identifier {
                SigningIdentityStore.remove(teamID: team.identifier)
                Log.add("revoked the saved signing certificate", .account)
            }
            certificates.removeAll { $0.serialNumber == certificate.serialNumber }
            Log.add("certificate revoked", .account)
        } catch {
            Log.add("revoke failed: \(Log.describe(error))", .account)
            revokeError = AccountController.describe(error)
        }
        revoking = nil
    }

    static func title(_ certificate: Certificate) -> String {
        certificate.machineName ?? certificate.name
    }
}
