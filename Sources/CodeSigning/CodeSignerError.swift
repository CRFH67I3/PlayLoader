import Foundation

public enum CodeSignerError: LocalizedError {
    case importFailed(String)
    case unavailable(String)
    case missingProfile(String)
    case invalidProfile
    case invalidBundle(String)
    case signingFailed(String, String)

    public var errorDescription: String? {
        switch self {
        case .importFailed(let reason):
            "Couldn't load the signing certificate: \(reason)"
        case .unavailable(let symbol):
            "Code signing isn't available on this iOS version (\(symbol) is missing)."
        case .missingProfile(let bundleID):
            "No provisioning profile for \(bundleID)."
        case .invalidProfile:
            "The provisioning profile couldn't be read."
        case .invalidBundle(let path):
            "\(path) isn't a valid app bundle."
        case .signingFailed(let path, let reason):
            "Couldn't sign \(path): \(reason)"
        }
    }
}
