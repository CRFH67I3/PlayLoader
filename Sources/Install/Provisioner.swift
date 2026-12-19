import Foundation
import Security
import StosSign
import StosSign_CodeSign

enum ProvisioningError: LocalizedError {
    case keychain(OSStatus)
    case certificateUnavailable
    case certificateLimit([String])
    case notPaired

    var errorDescription: String? {
        switch self {
        case .keychain(let status):
            "Couldn't save the signing certificate (\(status))"
        case .certificateUnavailable:
            "No certificate was issued"
        case .certificateLimit(let owners):
            owners.isEmpty
                ? "You have reached the maximum number of development certificates for your account"
                : "You have reached the maximum number of development certificates for your account (from \(owners.joined(separator: ", ")))."
        case .notPaired:
            "Pair the device first."
        }
    }
}

struct Provisioner {
    typealias Status = @Sendable (Double, String) async -> Void

    let team: Team
    let session: AppleAPISession
    let device: PairedDeviceInfo
    let anisette: AnisettePool

    static let machineName = "PlayLoader"
    private static let appGroupsFeature = "APG3427HIY"

    private var api: AppleAPI { .shared }
    private var deviceType: DeviceType { device.model.hasPrefix("iPad") ? .iPad : .iPhone }

    private struct Plan {
        let url: URL
        let identifier: String
        let name: String
        let groups: [String]
        let extensions: [URL]
    }

    func sign(app: URL, status: Status) async throws {
        await status(0.05, "Registering device")
        try await registerDevice()

        await status(0.15, "Getting certificate")
        let identity = try await signingIdentity()

        await status(0.3, "Creating App IDs")
        let plan = try prepareBundles(in: app)
        let profile = try await provision(plan, status: status)

        await status(0.85, "Signing")
        try codesign(plan, profile: profile, identity: identity)
        await status(1, "Signed")
    }

    private func refreshAnisette() async throws {
        session.anisetteData = try await anisette.fetch()
    }

    private func log(_ message: String) {
        Log.add(message, .install)
    }

    private func registerDevice() async throws {
        try await refreshAnisette()
        let list = try await request("ios/listDevices.action")
        guard let devices = list["devices"] as? [[String: Any]] else { throw Self.failure(list) }
        let udids = devices.compactMap { $0["deviceNumber"] as? String }
        log("team has \(devices.count) registered device\(devices.count == 1 ? "" : "s")")
        guard !udids.contains(where: { $0.caseInsensitiveCompare(device.udid) == .orderedSame }) else {
            log("device is already registered")
            return
        }
        log("registering device as \(deviceType == .iPad ? "ipad" : "iphone")")

        var parameters = ["deviceNumber": device.udid, "name": device.name]
        if deviceType == .iPad {
            parameters["DTDK_Platform"] = "ios"
        }
        let added = try await request("ios/addDevice.action", parameters)
        guard added["device"] == nil, Self.resultCode(added) != 35 else {
            log("device registered")
            return
        }
        throw Self.failure(added)
    }

    private func appGroups() async throws -> [AppGroup] {
        let response = try await request("ios/listApplicationGroups.action")
        guard let list = response["applicationGroupList"] as? [[String: Any]] else { throw Self.failure(response) }
        return list.compactMap(Self.appGroup)
    }

    private func addAppGroup(name: String, identifier: String) async throws -> AppGroup {
        let response = try await request("ios/addApplicationGroup.action", ["identifier": identifier, "name": name])
        guard let dictionary = response["applicationGroup"] as? [String: Any],
              let group = Self.appGroup(dictionary) else { throw Self.failure(response) }
        return group
    }

    private func request(_ path: String, _ parameters: [String: String]? = nil) async throws -> [String: Any] {
        log("request \(path)")
        do {
            let response = try await api.sendRequestWithURL(requestURL: api.qhURL.appendingPathComponent(path), additionalParameters: parameters, session: session, team: team)
            log("response \(path), result code \(Self.resultCode(response))")
            return response
        } catch {
            log("request \(path) failed: \(Log.describe(error))")
            throw error
        }
    }

    private static func appGroup(_ dictionary: [String: Any]) -> AppGroup? {
        guard let id = dictionary["applicationGroup"] as? String,
              let identifier = dictionary["identifier"] as? String else { return nil }
        return AppGroup(name: dictionary["name"] as? String ?? identifier, identifier: id, groupIdentifier: identifier)
    }

    private static func resultCode(_ response: [String: Any]) -> Int {
        (response["resultCode"] as? NSNumber)?.intValue ?? 0
    }

    private static func failure(_ response: [String: Any]) -> Error {
        let code = resultCode(response)
        let text = response["userString"] as? String ?? response["resultString"] as? String ?? ""
        Log.add("apple error \(code): \(text), keys \(response.keys.sorted())", .install)
        guard code != 0 else { return AppleAPIError.badServerResponse }
        return AppleAPIError.customError(code: code, message: "\(text) (\(code))")
    }

    private func signingIdentity() async throws -> SigningIdentity {
        try await refreshAnisette()
        log("fetching certificates")
        let certificates = try await api.fetchCertificatesForTeam(team: team, session: session)
        log("team has \(certificates.count) certificate\(certificates.count == 1 ? "" : "s"): \(certificates.map { $0.machineName ?? "unnamed" }.joined(separator: ", "))")
        let stored = SigningIdentityStore.load(teamID: team.identifier)
        log(stored == nil ? "no saved signing certificate" : "saved signing certificate found")
        if let stored, stored.isUnreadable {
            log("saved signing certificate can't be read, replacing it")
        } else if let stored, certificates.contains(where: { $0.identifier == stored.certificateID }) {
            log("reusing saved signing certificate")
            return stored
        }

        SigningIdentityStore.remove(teamID: team.identifier)
        for certificate in certificates where certificate.machineName == Self.machineName {
            log("revoking old \(Self.machineName) certificate")
            _ = try await api.revokeCertificate(certificate: certificate, team: team, session: session)
        }

        let request: Certificate
        do {
            log("requesting a new certificate")
            request = try await api.addCertificateWithMachineName(machineName: Self.machineName, team: team, session: session)
        } catch AppleAPIError.customError(let code, let message) where code == 7460 || message.localizedCaseInsensitiveContains("current") {
            log("certificate limit reached (\(code))")
            let owners = certificates
                .filter { $0.machineName != Self.machineName }
                .map { $0.machineName ?? $0.name }
            throw ProvisioningError.certificateLimit(owners)
        }
        guard let privateKey = request.privateKey else {
            log("new certificate has no private key")
            throw ProvisioningError.certificateUnavailable
        }
        log("certificate requested, private key \(privateKey.count) bytes")

        for attempt in 0..<5 {
            if attempt > 0 { try await Task.sleep(for: .seconds(2)) }
            log("waiting for the issued certificate, attempt \(attempt + 1) of 5")
            try await refreshAnisette()
            guard let issued = try? await api.fetchCertificatesForTeam(team: team, session: session)
                    .first(where: { Self.same($0, request) }),
                  let identifier = issued.identifier,
                  let der = issued.data else { continue }
            log("certificate issued, \(der.count) bytes")
            let password = UUID().uuidString
            let p12 = try PKCS12Writer.create(certificate: der, privateKey: privateKey, password: password)
            log("p12 created, \(p12.count) bytes")
            let identity = SigningIdentity(teamID: team.identifier, certificateID: identifier, p12: p12, password: password)
            try SigningIdentityStore.save(identity)
            log("signing certificate saved")
            return identity
        }
        log("certificate never showed up")
        throw ProvisioningError.certificateUnavailable
    }

    private static func same(_ lhs: Certificate, _ rhs: Certificate) -> Bool {
        if let left = lhs.identifier, left == rhs.identifier { return true }
        func serial(_ value: String) -> String { String(value.uppercased().drop { $0 == "0" }) }
        return !lhs.serialNumber.isEmpty && serial(lhs.serialNumber) == serial(rhs.serialNumber)
    }

    private func prepareBundles(in app: URL) throws -> Plan {
        let root = app.standardizedFileURL
        let extensions = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension.lowercased() == "appex" }
            .map(\.standardizedFileURL)

        var rootInfo = try InfoPlist(bundle: root)
        guard let rootOriginal = rootInfo.identifier else { throw SigningError.invalidApp }
        let rootIdentifier = teamScoped(rootOriginal)
        var groups: [String] = []

        for url in extensions + [root] {
            let entitlements = Application(fileURL: url)?.entitlements ?? [:]
            for group in (entitlements["com.apple.security.application-groups"] as? [String] ?? []).map(teamScoped) where !groups.contains(group) {
                groups.append(group)
            }
        }

        for url in extensions {
            var info = try InfoPlist(bundle: url)
            guard let original = info.identifier else { throw SigningError.invalidApp }
            let identifier: String
            if original.hasPrefix("\(rootOriginal).") {
                identifier = "\(rootIdentifier)\(original.dropFirst(rootOriginal.count))"
            } else {
                let last = original.split(separator: ".").last.map(String.init)
                identifier = "\(rootIdentifier).\(last ?? url.deletingPathExtension().lastPathComponent)"
            }
            info.values["CFBundleIdentifier"] = identifier
            if !groups.isEmpty {
                info.values["ALTAppGroups"] = groups
            }
            try info.save()
        }

        rootInfo.values["CFBundleIdentifier"] = rootIdentifier
        rootInfo.values["ALTDeviceID"] = device.udid
        if !groups.isEmpty {
            rootInfo.values["ALTAppGroups"] = groups
        }
        try rootInfo.save()

        let name = rootInfo.values["CFBundleDisplayName"] as? String ?? rootInfo.values["CFBundleName"] as? String ?? root.deletingPathExtension().lastPathComponent
        log("prepared \(rootOriginal): \(extensions.count) extension\(extensions.count == 1 ? "" : "s"), \(groups.count) app group\(groups.count == 1 ? "" : "s")")
        return Plan(url: root, identifier: rootIdentifier, name: name, groups: groups, extensions: extensions)
    }

    private func teamScoped(_ identifier: String) -> String {
        identifier.hasSuffix("." + team.identifier) ? identifier : identifier + "." + team.identifier
    }

    private func provision(_ plan: Plan, status: Status) async throws -> Data {
        try await refreshAnisette()
        let appID: AppID
        log("fetching app ids")
        let appIDs = try await api.fetchAppIDsForTeam(team: team, session: session)
        log("team has \(appIDs.count) app id\(appIDs.count == 1 ? "" : "s")")
        if let existing = appIDs.first(where: { $0.bundleIdentifier == plan.identifier }) {
            log("reusing app id for \(plan.name)")
            appID = existing
        } else {
            log("creating app id for \(plan.name)")
            appID = try await api.addAppID(name: plan.name, bundleIdentifier: plan.identifier, team: team, session: session)
        }

        if !plan.groups.isEmpty {
            if appID.features[Self.appGroupsFeature] == nil {
                log("turning on app groups")
                try await api.updateAppID(appID, capabilities: ["APP_GROUPS"], team: team, session: session)
            }
            var known = try await appGroups()
            log("team has \(known.count) app group\(known.count == 1 ? "" : "s")")
            var assigned: [AppGroup] = []
            for identifier in plan.groups {
                if let group = known.first(where: { $0.groupIdentifier == identifier }) {
                    assigned.append(group)
                } else {
                    let group = try await addAppGroup(name: identifier.replacingOccurrences(of: ".", with: " "), identifier: identifier)
                    known.append(group)
                    assigned.append(group)
                }
            }
            log("assigning \(assigned.count) app group\(assigned.count == 1 ? "" : "s")")
            _ = try await api.assignAppID(appID, toGroups: assigned, team: team, session: session)
        }

        await status(0.6, "Downloading profiles")
        let profile = try await api.fetchProvisioningProfileForAppID(appID: appID, deviceType: deviceType, team: team, session: session).data
        log("profile downloaded, \(profile.count) bytes")
        return profile
    }

    private func codesign(_ plan: Plan, profile data: Data, identity: SigningIdentity) throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let p12 = work.appendingPathComponent("identity.p12")
        try identity.p12.write(to: p12)
        let profile = work.appendingPathComponent("embedded.mobileprovision")
        try data.write(to: profile)
        for url in plan.extensions {
            log("copying profile into \(url.lastPathComponent)")
            try data.write(to: url.appendingPathComponent("embedded.mobileprovision"), options: .atomic)
        }
        log("code signing \(plan.url.lastPathComponent)")
        do {
            try NativeCodeSigner.sign(bundle: plan.url, p12: p12, password: identity.password, profile: profile)
        } catch {
            log("code signing failed: \(Log.describe(error))")
            throw error
        }
        log("code signing finished")
    }
}

private struct InfoPlist {
    let url: URL
    var values: [String: Any]
    private let format: PropertyListSerialization.PropertyListFormat

    init(bundle: URL) throws {
        url = bundle.appendingPathComponent("Info.plist")
        var format = PropertyListSerialization.PropertyListFormat.binary
        let data = try Data(contentsOf: url)
        guard let values = try PropertyListSerialization.propertyList(from: data, format: &format) as? [String: Any] else {
            throw SigningError.invalidApp
        }
        self.values = values
        self.format = format
    }

    var identifier: String? { values["CFBundleIdentifier"] as? String }

    func save() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: format, options: 0)
        try data.write(to: url, options: .atomic)
    }
}
