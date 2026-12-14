import Foundation
import Security
import YupsetteCore

enum ProvisioningError: LocalizedError {
    case badPrivateKey
    case keychain(OSStatus)
    case certificateUnavailable
    case certificateLimit([String])
    case notPaired

    var errorDescription: String? {
        switch self {
        case .badPrivateKey:
            "The saved signing key couldn't be read."
        case .keychain(let status):
            "Couldn't save the signing certificate (\(status))."
        case .certificateUnavailable:
            "Apple didn't issue the development certificate. Try again in a minute."
        case .certificateLimit(let owners):
            owners.isEmpty
                ? "Your Apple ID already has as many development certificates as it can. Revoke one, for example in SideStore or Xcode, then try again."
                : "Your Apple ID already has as many development certificates as it can (from \(owners.joined(separator: ", "))). Revoke one, for example in SideStore or Xcode, then try again."
        case .notPaired:
            "Pair this device first."
        }
    }
}

/// Registers the device, prepares App IDs, app groups and profiles, then signs the app for this device.
struct Provisioner: Sendable {
    typealias Status = @Sendable (Double, String) async -> Void

    let developer: DeveloperServicesClient
    let teamID: String
    let device: PairedDeviceInfo
    var identity: SigningIdentity?

    private struct Plan {
        let url: URL
        let identifier: String
        let name: String
        let groups: [String]
    }

    func sign(app: URL, status: Status) async throws {
        await status(0.05, "Registering device")
        _ = try await developer.ensureDevice(name: device.name, udid: device.udid, teamID: teamID)

        await status(0.15, "Getting certificate")
        let identity = try await signingIdentity()

        await status(0.3, "Creating App IDs")
        let plans = try prepareBundles(in: app)
        let profiles = try await provision(plans, status: status)

        await status(0.85, "Signing")
        let signer = try CodeSigner(certificate: identity.certificateDER, privateKey: identity.privateKey())
        try await signer.signAppBundle(at: app, profiles: profiles)
        await status(1, "Signed")
    }

    // MARK: Certificate

    static let machineName = "PlayLoader"

    private func signingIdentity() async throws -> SigningIdentity {
        if let identity { return identity }
        let certificates = try await developer.listDevelopmentCertificates(teamID: teamID)
        if let stored = SigningIdentityStore.load(teamID: teamID),
           certificates.contains(where: { $0.id == stored.certificateID }) {
            return stored
        }

        // A PlayLoader certificate whose key isn't on this device can't sign anything; free its slot.
        SigningIdentityStore.remove(teamID: teamID)
        for certificate in certificates where certificate.machineName == Self.machineName {
            try await developer.revokeDevelopmentCertificate(certificate, teamID: teamID)
        }

        let request: DevelopmentCertificateRequest
        do {
            request = try await developer.submitDevelopmentCertificateRequest(teamID: teamID, machineName: Self.machineName)
        } catch DeveloperCoreError.requestFailed(_, let message) where message.localizedCaseInsensitiveContains("current") {
            let owners = certificates
                .filter { $0.machineName != Self.machineName }
                .map { $0.machineName ?? $0.name ?? $0.id }
            throw ProvisioningError.certificateLimit(owners)
        }
        for attempt in 0..<5 {
            if attempt > 0 { try await Task.sleep(for: .seconds(2)) }
            guard let issued = try? await developer.fetchDevelopmentCertificate(for: request),
                  let der = issued.certificate.certificateDER else { continue }
            let identity = SigningIdentity(
                teamID: teamID,
                certificateID: issued.certificate.id,
                certificateDER: der,
                privateKeyDER: issued.privateKeyDER
            )
            try SigningIdentityStore.save(identity)
            return identity
        }
        throw ProvisioningError.certificateUnavailable
    }

    // MARK: Bundles

    private func prepareBundles(in app: URL) throws -> [Plan] {
        let bundles = try CodeScanner.items(in: app).compactMap { item -> URL? in
            guard case .bundle(let url, let kind) = item, kind.needsProfile else { return nil }
            return url
        }
        let root = app.standardizedFileURL
        let rootInfo = try InfoPlist(bundle: root)
        guard let rootOriginal = rootInfo.identifier else { throw CodeSignerError.invalidBundle(root.lastPathComponent) }
        let rootIdentifier = teamScoped(rootOriginal)

        return try bundles.map { url in
            var info = try InfoPlist(bundle: url)
            guard let original = info.identifier else { throw CodeSignerError.invalidBundle(url.lastPathComponent) }
            let identifier: String
            if url == root {
                identifier = rootIdentifier
            } else if original.hasPrefix(rootOriginal + ".") {
                identifier = rootIdentifier + original.dropFirst(rootOriginal.count)
            } else {
                identifier = teamScoped(original)
            }

            let originalGroups = (try CodeSigner.entitlements(of: url)?["com.apple.security.application-groups"] as? [String]) ?? []
            let groups = originalGroups.map(teamScoped)

            info.values["CFBundleIdentifier"] = identifier
            if url == root {
                info.values["ALTDeviceID"] = device.udid
            }
            if !groups.isEmpty {
                info.values["ALTAppGroups"] = groups
            }
            try info.save()

            let name = info.values["CFBundleDisplayName"] as? String ?? info.values["CFBundleName"] as? String ?? url.deletingPathExtension().lastPathComponent
            return Plan(url: url, identifier: identifier, name: name, groups: groups)
        }
    }

    private func teamScoped(_ identifier: String) -> String {
        identifier.hasSuffix("." + teamID) ? identifier : identifier + "." + teamID
    }

    // MARK: Developer portal

    private func provision(_ plans: [Plan], status: Status) async throws -> [String: Data] {
        var appIDs = try await developer.listAppIDs(teamID: teamID)
        var groups: [DeveloperAppGroup]?
        var profiles: [String: Data] = [:]

        for (index, plan) in plans.enumerated() {
            var appID: DeveloperAppID
            if let existing = appIDs.first(where: { $0.bundleIdentifier == plan.identifier }) {
                appID = existing
            } else {
                appID = try await developer.addAppID(bundleIdentifier: plan.identifier, name: plan.name, teamID: teamID)
                appIDs.append(appID)
            }

            if !plan.groups.isEmpty {
                if !appID.appGroupsEnabled {
                    appID = try await developer.updateAppID(
                        appID,
                        features: [DeveloperFeature.appGroups: .boolean(true)],
                        teamID: teamID
                    )
                }
                var known: [DeveloperAppGroup]
                if let groups {
                    known = groups
                } else {
                    known = try await developer.listAppGroups(teamID: teamID)
                }
                var assigned: [DeveloperAppGroup] = []
                for identifier in plan.groups {
                    if let group = known.first(where: { $0.identifier == identifier }) {
                        assigned.append(group)
                    } else {
                        let name = identifier.replacingOccurrences(of: ".", with: " ")
                        let group = try await developer.addAppGroup(identifier: identifier, name: name, teamID: teamID)
                        known.append(group)
                        assigned.append(group)
                    }
                }
                groups = known
                try await developer.assignAppGroups(assigned, to: appID, teamID: teamID)
            }

            await status(0.4 + 0.4 * Double(index + 1) / Double(plans.count), "Downloading profiles")
            let profile = try await developer.downloadProvisioningProfile(appID: appID, teamID: teamID)
            profiles[plan.identifier] = profile.encodedProfile
        }
        return profiles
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
            throw CodeSignerError.invalidBundle(bundle.lastPathComponent)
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
