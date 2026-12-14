import Foundation
import Security

public final class CodeSigner: @unchecked Sendable {
    private let identity: SecIdentity
    private let spi: SecuritySPI

    public init(identity: SecIdentity) throws {
        self.identity = identity
        self.spi = try SecuritySPI.load()
        #if os(iOS)
        AppleCertificates.installIntermediate()
        #endif
    }

    public convenience init(p12URL: URL, password: String) throws {
        let data = try Data(contentsOf: p12URL)
        try self.init(identity: PKCS12.extractIdentity(fromP12Bytes: data, password: password))
    }

    public convenience init(p12Data: Data, password: String) throws {
        try self.init(identity: PKCS12.extractIdentity(fromP12Bytes: p12Data, password: password))
    }

    public convenience init(certificate: Data, privateKey: SecKey) throws {
        let spi = try SecuritySPI.load()
        guard let cert = SecCertificateCreateWithData(nil, certificate as CFData) else {
            throw CodeSignerError.importFailed("The certificate isn't valid DER data")
        }
        guard let identity = spi.identityCreate(nil, cert, privateKey)?.takeRetainedValue() else {
            throw CodeSignerError.importFailed("The private key doesn't match the certificate")
        }
        try self.init(identity: identity)
    }

    /// Signs every nested bundle and Mach-O file, then the app itself.
    /// `profiles` maps bundle identifiers to provisioning profile data; every app and app extension needs one.
    public func signAppBundle(at appURL: URL, profiles: [String: Data], progress: (@Sendable (Int, Int) -> Void)? = nil) async throws {
        let profiles = try profiles.mapValues(ProvisioningProfile.init(data:))
        let items = try CodeScanner.items(in: appURL)
        for (index, item) in items.enumerated() {
            progress?(index, items.count)
            switch item {
            case .bundle(let url, let kind):
                try signBundle(url, kind: kind, profiles: profiles)
            case .binary(let url):
                try sign(url, identifier: nil, entitlements: nil)
            }
        }
        progress?(items.count, items.count)
    }

    public func signBinary(at url: URL, identifier: String? = nil, entitlements: [String: Any]? = nil) async throws {
        try sign(url, identifier: identifier, entitlements: entitlements)
    }

    private func signBundle(_ url: URL, kind: CodeScanner.BundleKind, profiles: [String: ProvisioningProfile]) throws {
        guard kind.needsProfile else {
            try sign(url, identifier: nil, entitlements: nil)
            return
        }
        guard let info = NSDictionary(contentsOf: url.appendingPathComponent("Info.plist")),
              let bundleID = info["CFBundleIdentifier"] as? String else {
            throw CodeSignerError.invalidBundle(url.lastPathComponent)
        }
        guard let profile = profiles[bundleID] else {
            throw CodeSignerError.missingProfile(bundleID)
        }
        try profile.data.write(to: url.appendingPathComponent("embedded.mobileprovision"), options: .atomic)
        try sign(url, identifier: nil, entitlements: profile.entitlements)
    }

    private func sign(_ url: URL, identifier: String?, entitlements: [String: Any]?) throws {
        var parameters: [CFString: Any] = [spi.identityKey: identity]
        if let identifier {
            parameters[spi.identifierKey] = identifier
        }
        if let entitlements {
            parameters[spi.entitlementsKey] = try Self.entitlementsBlob(entitlements)
        }

        var signerRef: Unmanaged<CFTypeRef>?
        var status = spi.signerCreate(parameters as CFDictionary, SecuritySPI.generateEntitlementDER, &signerRef)
        guard status == errSecSuccess, let signer = signerRef?.takeRetainedValue() else {
            throw CodeSignerError.signingFailed(url.lastPathComponent, status.toString())
        }

        var codeRef: Unmanaged<CFTypeRef>?
        status = spi.staticCodeCreate(url as CFURL, 0, &codeRef)
        guard status == errSecSuccess, let code = codeRef?.takeRetainedValue() else {
            throw CodeSignerError.signingFailed(url.lastPathComponent, status.toString())
        }

        var errorRef: Unmanaged<CFError>?
        status = spi.addSignature(signer, code, 0, &errorRef)
        guard status == errSecSuccess else {
            let reason = errorRef.map { ($0.takeRetainedValue() as Error).localizedDescription } ?? status.toString()
            throw CodeSignerError.signingFailed(url.lastPathComponent, reason)
        }
    }

    /// Entitlements in the current signature of a bundle or binary, if it has any.
    public static func entitlements(of url: URL) throws -> [String: Any]? {
        if let entitlements = try signedEntitlements(of: url) {
            return entitlements
        }
        let binary = CodeScanner.executable(of: url) ?? url
        return MachOEntitlements.read(binary)
    }

    private static func signedEntitlements(of url: URL) throws -> [String: Any]? {
        let spi = try SecuritySPI.load()
        var codeRef: Unmanaged<CFTypeRef>?
        guard spi.staticCodeCreate(url as CFURL, 0, &codeRef) == errSecSuccess,
              let code = codeRef?.takeRetainedValue() else {
            return nil
        }
        var infoRef: Unmanaged<CFDictionary>?
        guard spi.copySigningInformation(code, SecuritySPI.requirementInformation, &infoRef) == errSecSuccess,
              let info = infoRef?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        return info[spi.entitlementsDictKey as String] as? [String: Any]
    }

    static func entitlementsBlob(_ entitlements: [String: Any]) throws -> Data {
        let xml = try PropertyListSerialization.data(fromPropertyList: entitlements, format: .xml, options: 0)
        var blob = Data()
        blob.append(contentsOf: withUnsafeBytes(of: UInt32(0xFADE7171).bigEndian, Array.init))
        blob.append(contentsOf: withUnsafeBytes(of: UInt32(xml.count + 8).bigEndian, Array.init))
        blob.append(xml)
        return blob
    }
}

enum CodeScanner {
    enum BundleKind {
        case app, appExtension, framework, other

        init(_ url: URL) {
            switch url.pathExtension.lowercased() {
            case "app": self = .app
            case "appex": self = .appExtension
            case "framework": self = .framework
            default: self = .other
            }
        }

        var needsProfile: Bool { self == .app || self == .appExtension }
    }

    enum Item {
        case bundle(URL, BundleKind)
        case binary(URL)

        var url: URL {
            switch self {
            case .bundle(let url, _), .binary(let url): url
            }
        }
    }

    /// Code inside `appURL`, deepest first, with the app itself last.
    static func items(in appURL: URL) throws -> [Item] {
        let root = appURL.standardizedFileURL
        guard executable(of: root) != nil else {
            throw CodeSignerError.invalidBundle(root.lastPathComponent)
        }

        var bundles: [URL] = []
        var files: [URL] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else {
            return [.bundle(root, .app)]
        }
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: Set(keys))
            if values.isSymbolicLink == true { continue }
            if values.isDirectory == true {
                if url.lastPathComponent == "_CodeSignature" {
                    enumerator.skipDescendants()
                } else if executable(of: url) != nil, BundleKind(url) != .other || url.pathExtension == "bundle" || url.pathExtension == "xctest" {
                    bundles.append(url.standardizedFileURL)
                }
            } else {
                files.append(url.standardizedFileURL)
            }
        }

        let mainExecutables = Set(([root] + bundles).compactMap(executable(of:)).map(\.path))
        let binaries = files.filter { !mainExecutables.contains($0.path) && isMachO($0) }

        var items = bundles.map { Item.bundle($0, BundleKind($0)) } + binaries.map(Item.binary)
        items.sort { lhs, rhs in
            let left = lhs.url.pathComponents.count, right = rhs.url.pathComponents.count
            return left != right ? left > right : lhs.url.path < rhs.url.path
        }
        items.append(.bundle(root, .app))
        return items
    }

    static func executable(of bundle: URL) -> URL? {
        let plist = bundle.appendingPathComponent("Info.plist")
        guard let info = NSDictionary(contentsOf: plist),
              let name = info["CFBundleExecutable"] as? String else {
            return nil
        }
        let url = bundle.appendingPathComponent(name).standardizedFileURL
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func isMachO(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 4), header.count == 4 else { return false }
        let magic = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        return [0xFEEDFACE, 0xCEFAEDFE, 0xFEEDFACF, 0xCFFAEDFE, 0xCAFEBABE, 0xBEBAFECA].contains(magic)
    }
}
