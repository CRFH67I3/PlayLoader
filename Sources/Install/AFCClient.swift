// based on the afc client in https://github.com/jkcoxson/idevice
import Foundation
import RSDCore
import RSDShared

enum AFCError: LocalizedError {
    case status(UInt64)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .status(let code):
            "AFC returned error \(code)."
        case .invalidResponse:
            "AFC sent an unexpected response."
        }
    }
}

actor AFCClient: RemoteService {
    static let serviceName = "com.apple.afc.shim.remote"

    private static let magic: UInt64 = 0x4141504c36414643
    private static let headerLength: UInt64 = 40
    private static let chunkSize = 1 << 20

    private enum Opcode: UInt64 {
        case status = 0x01
        case makeDirectory = 0x09
        case fileOpen = 0x0d
        case fileOpenResult = 0x0e
        case write = 0x10
        case fileClose = 0x14
        case removePathAndContents = 0x22
    }

    private struct Packet {
        var opcode: UInt64
        var headerPayload: Data
        var payload: Data
    }

    private let stream: any ByteStream
    private var packetNumber: UInt64 = 0

    init(stream: any ByteStream) async throws {
        self.stream = stream
        try await PlistChannel(stream: stream).checkIn()
    }

    nonisolated func close() {
        stream.close()
    }

    func makeDirectory(_ path: String) async throws {
        _ = try await request(.makeDirectory, headerPayload: Data(path.utf8))
    }

    func removeAll(_ path: String) async throws {
        _ = try await request(.removePathAndContents, headerPayload: Data(path.utf8))
    }

    func writeFile(_ path: String, contents: Data, progress: (Int) -> Void) async throws {
        var openPayload = Self.littleEndian(3)
        openPayload.append(Data(path.utf8))
        let opened = try await request(.fileOpen, headerPayload: openPayload)
        guard opened.headerPayload.count >= 8 else { throw AFCError.invalidResponse }
        let descriptor = Self.littleEndian(opened.headerPayload.prefix(8).enumerated().reduce(UInt64(0)) {
            $0 | UInt64($1.element) << (8 * UInt64($1.offset))
        })

        var offset = contents.startIndex
        while offset < contents.endIndex {
            let end = contents.index(offset, offsetBy: Self.chunkSize, limitedBy: contents.endIndex) ?? contents.endIndex
            _ = try await request(.write, headerPayload: descriptor, payload: contents[offset..<end])
            progress(end - offset)
            offset = end
        }

        _ = try await request(.fileClose, headerPayload: descriptor)
    }

    private func request(_ opcode: Opcode, headerPayload: Data, payload: Data = Data()) async throws -> Packet {
        let headerTotal = Self.headerLength + UInt64(headerPayload.count)
        var packet = Self.littleEndian(Self.magic)
        packet.append(Self.littleEndian(headerTotal + UInt64(payload.count)))
        packet.append(Self.littleEndian(headerTotal))
        packet.append(Self.littleEndian(packetNumber))
        packet.append(Self.littleEndian(opcode.rawValue))
        packet.append(headerPayload)
        packet.append(payload)
        packetNumber += 1

        try await stream.write(packet)
        return try await receive()
    }

    private func receive() async throws -> Packet {
        let header = try await stream.readExactly(exactLength: Int(Self.headerLength))
        let fields = (0..<5).map { index in
            header[header.startIndex + index * 8..<header.startIndex + index * 8 + 8].enumerated().reduce(UInt64(0)) {
                $0 | UInt64($1.element) << (8 * UInt64($1.offset))
            }
        }
        guard fields[0] == Self.magic, fields[2] >= Self.headerLength, fields[1] >= fields[2] else {
            throw AFCError.invalidResponse
        }

        let headerPayloadLength = Int(fields[2] - Self.headerLength)
        let payloadLength = Int(fields[1] - fields[2])
        let headerPayload = headerPayloadLength > 0 ? try await stream.readExactly(exactLength: headerPayloadLength) : Data()
        let payload = payloadLength > 0 ? try await stream.readExactly(exactLength: payloadLength) : Data()

        if fields[4] == Opcode.status.rawValue {
            guard headerPayload.count >= 8 else { throw AFCError.invalidResponse }
            let code = headerPayload.prefix(8).enumerated().reduce(UInt64(0)) {
                $0 | UInt64($1.element) << (8 * UInt64($1.offset))
            }
            if code != 0 { throw AFCError.status(code) }
        }
        return Packet(opcode: fields[4], headerPayload: headerPayload, payload: payload)
    }

    private static func littleEndian(_ value: UInt64) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }
}
