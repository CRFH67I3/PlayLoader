import Foundation
import RSDShared

enum PlistChannelError: LocalizedError {
    case invalidResponse
    case device(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "The device sent an unexpected response."
        case .device(let message):
            message
        }
    }
}

struct PlistChannel: Sendable {
    let stream: any ByteStream

    func checkIn() async throws {
        try await send(["Label": "PlayLoader", "ProtocolVersion": "2", "Request": "RSDCheckin"])
        guard try await receive()["Request"] as? String == "RSDCheckin" else {
            throw PlistChannelError.invalidResponse
        }
        guard try await receive()["Request"] as? String == "StartService" else {
            throw PlistChannelError.invalidResponse
        }
    }

    func send(_ message: [String: Any]) async throws {
        let body = try PropertyListSerialization.data(fromPropertyList: message, format: .xml, options: 0)
        var packet = withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) }
        packet.append(body)
        try await stream.write(packet)
    }

    func receive() async throws -> [String: Any] {
        let header = try await stream.readExactly(exactLength: 4)
        let length = header.reduce(0) { $0 << 8 | Int($1) }
        guard length > 0, length <= 16 << 20 else {
            throw PlistChannelError.invalidResponse
        }
        let body = try await stream.readExactly(exactLength: length)
        guard let plist = try PropertyListSerialization.propertyList(from: body, format: nil) as? [String: Any] else {
            throw PlistChannelError.invalidResponse
        }
        if let error = plist["Error"] {
            let description = plist["ErrorDescription"] as? String ?? plist["ErrorString"] as? String
            throw PlistChannelError.device([String(describing: error), description].compactMap { $0 }.joined(separator: ": "))
        }
        return plist
    }
}
