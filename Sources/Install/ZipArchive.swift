import Compression
import Foundation

enum ZipError: LocalizedError {
    case notAZip
    case unsupported(String)
    case corrupt(String)

    var errorDescription: String? {
        switch self {
        case .notAZip:
            "The file isn't a valid IPA."
        case .unsupported(let reason):
            "The IPA uses something PlayLoader can't unpack yet: \(reason)."
        case .corrupt(let name):
            "The IPA is damaged (\(name))."
        }
    }
}

enum ZipArchive {
    private struct Entry {
        var name: String
        var method: UInt16
        var compressedSize: Int
        var size: Int
        var localHeaderOffset: Int
        var mode: UInt32
    }

    static func extract(_ archiveURL: URL, to destination: URL) throws {
        let data = try Data(contentsOf: archiveURL, options: .mappedIfSafe)
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        for entry in try entries(in: data) {
            let components = entry.name.split(separator: "/", omittingEmptySubsequences: true)
            guard !entry.name.hasPrefix("/"), !entry.name.contains("\\"), !components.isEmpty,
                  !components.contains(where: { $0 == ".." || $0 == "." }) else {
                throw ZipError.corrupt(entry.name)
            }
            let target = destination.appendingPathComponent(components.joined(separator: "/"))

            if entry.name.hasSuffix("/") {
                try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

            let contents = try read(entry, from: data)
            if entry.mode & 0o170000 == 0o120000 {
                guard let link = String(data: contents, encoding: .utf8) else { throw ZipError.corrupt(entry.name) }
                try fileManager.createSymbolicLink(atPath: target.path, withDestinationPath: link)
            } else {
                try contents.write(to: target)
                if entry.mode & 0o777 != 0 {
                    try fileManager.setAttributes([.posixPermissions: Int(entry.mode & 0o777)], ofItemAtPath: target.path)
                }
            }
        }
    }

    private static func entries(in data: Data) throws -> [Entry] {
        guard data.count >= 22 else { throw ZipError.notAZip }
        let searchStart = max(0, data.count - 65_557)
        guard let end = stride(from: data.count - 22, through: searchStart, by: -1).first(where: { u32(data, $0) == 0x06054b50 }) else {
            throw ZipError.notAZip
        }

        let count = Int(u16(data, end + 10))
        let directorySize = Int(u32(data, end + 12))
        var offset = Int(u32(data, end + 16))
        guard count != 0xFFFF, offset != 0xFFFF_FFFF, offset + directorySize <= data.count else {
            throw ZipError.unsupported("ZIP64")
        }

        var result: [Entry] = []
        for _ in 0..<count {
            guard offset + 46 <= data.count, u32(data, offset) == 0x02014b50 else { throw ZipError.notAZip }
            let flags = u16(data, offset + 8)
            let method = u16(data, offset + 10)
            let compressedSize = Int(u32(data, offset + 20))
            let size = Int(u32(data, offset + 24))
            let nameLength = Int(u16(data, offset + 28))
            let extraLength = Int(u16(data, offset + 30))
            let commentLength = Int(u16(data, offset + 32))
            let externalAttributes = u32(data, offset + 38)
            let localHeaderOffset = Int(u32(data, offset + 42))
            guard offset + 46 + nameLength <= data.count else { throw ZipError.notAZip }

            let nameData = data[data.startIndex + offset + 46..<data.startIndex + offset + 46 + nameLength]
            guard let name = String(data: nameData, encoding: .utf8) else { throw ZipError.notAZip }
            guard flags & 1 == 0 else { throw ZipError.unsupported("encryption") }
            guard compressedSize != 0xFFFF_FFFF, size != 0xFFFF_FFFF else { throw ZipError.unsupported("ZIP64") }

            result.append(Entry(
                name: name,
                method: method,
                compressedSize: compressedSize,
                size: size,
                localHeaderOffset: localHeaderOffset,
                mode: externalAttributes >> 16
            ))
            offset += 46 + nameLength + extraLength + commentLength
        }
        return result
    }

    private static func read(_ entry: Entry, from data: Data) throws -> Data {
        let header = entry.localHeaderOffset
        guard header + 30 <= data.count, u32(data, header) == 0x04034b50 else { throw ZipError.corrupt(entry.name) }
        let start = header + 30 + Int(u16(data, header + 26)) + Int(u16(data, header + 28))
        guard start + entry.compressedSize <= data.count else { throw ZipError.corrupt(entry.name) }
        let compressed = data[data.startIndex + start..<data.startIndex + start + entry.compressedSize]

        switch entry.method {
        case 0:
            return Data(compressed)
        case 8:
            guard entry.size > 0 else { return Data() }
            var output = Data(count: entry.size)
            let written = output.withUnsafeMutableBytes { destination in
                compressed.withUnsafeBytes { source in
                    compression_decode_buffer(
                        destination.bindMemory(to: UInt8.self).baseAddress!, entry.size,
                        source.bindMemory(to: UInt8.self).baseAddress!, entry.compressedSize,
                        nil, COMPRESSION_ZLIB
                    )
                }
            }
            guard written == entry.size else { throw ZipError.corrupt(entry.name) }
            return output
        default:
            throw ZipError.unsupported("compression method \(entry.method)")
        }
    }

    private static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[data.startIndex + offset]) | UInt16(data[data.startIndex + offset + 1]) << 8
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(data[data.startIndex + offset + $1]) << (8 * UInt32($1)) }
    }
}
