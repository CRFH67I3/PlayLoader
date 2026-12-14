import Foundation
import Security

struct SecuritySPI {
    typealias SignerCreate = @convention(c) (CFDictionary, UInt32, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>) -> OSStatus
    typealias AddSignature = @convention(c) (CFTypeRef, CFTypeRef, UInt32, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> OSStatus
    typealias StaticCodeCreate = @convention(c) (CFURL, UInt32, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>) -> OSStatus
    typealias IdentityCreate = @convention(c) (CFAllocator?, SecCertificate, SecKey) -> Unmanaged<SecIdentity>?
    typealias CopySigningInformation = @convention(c) (CFTypeRef, UInt32, UnsafeMutablePointer<Unmanaged<CFDictionary>?>) -> OSStatus

    static let generateEntitlementDER: UInt32 = 1 << 9
    static let requirementInformation: UInt32 = 1 << 2

    let signerCreate: SignerCreate
    let addSignature: AddSignature
    let staticCodeCreate: StaticCodeCreate
    let identityCreate: IdentityCreate
    let copySigningInformation: CopySigningInformation
    let identityKey: CFString
    let identifierKey: CFString
    let entitlementsKey: CFString
    let entitlementsDictKey: CFString

    static func load() throws -> SecuritySPI {
        try SecuritySPI(
            signerCreate: function("SecCodeSignerCreate"),
            addSignature: function("SecCodeSignerAddSignatureWithErrors"),
            staticCodeCreate: function("SecStaticCodeCreateWithPath"),
            identityCreate: function("SecIdentityCreate"),
            copySigningInformation: function("SecCodeCopySigningInformation"),
            identityKey: constant("kSecCodeSignerIdentity"),
            identifierKey: constant("kSecCodeSignerIdentifier"),
            entitlementsKey: constant("kSecCodeSignerEntitlements"),
            entitlementsDictKey: constant("kSecCodeInfoEntitlementsDict")
        )
    }

    private static let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW)

    private static func symbol(_ name: String) throws -> UnsafeMutableRawPointer {
        guard let handle, let pointer = dlsym(handle, name) else {
            throw CodeSignerError.unavailable(name)
        }
        return pointer
    }

    private static func function<T>(_ name: String) throws -> T {
        unsafeBitCast(try symbol(name), to: T.self)
    }

    private static func constant(_ name: String) throws -> CFString {
        try symbol(name).assumingMemoryBound(to: CFString.self).pointee
    }
}
