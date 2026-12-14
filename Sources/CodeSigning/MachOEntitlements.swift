import Foundation

/// Reads the entitlements blob from a Mach-O's embedded signature without validating the signature.
/// Unsigned nightly builds carry entitlements that Security.framework refuses to read.
enum MachOEntitlements {
    static func read(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 32 else { return nil }
        guard let slice = arm64Slice(in: data) else { return nil }
        return entitlements(in: data, sliceOffset: slice)
    }

    private static func arm64Slice(in data: Data) -> Int? {
        let magic = data.uint32(at: 0, bigEndian: false)
        if magic == 0xFEEDFACF { return 0 }
        guard data.uint32(at: 0, bigEndian: true) == 0xCAFEBABE else { return nil }
        let count = Int(data.uint32(at: 4, bigEndian: true))
        for index in 0..<count {
            let entry = 8 + index * 20
            guard entry + 20 <= data.count else { return nil }
            if data.uint32(at: entry, bigEndian: true) == 0x0100000C {
                return Int(data.uint32(at: entry + 8, bigEndian: true))
            }
        }
        return nil
    }

    private static func entitlements(in data: Data, sliceOffset base: Int) -> [String: Any]? {
        guard data.uint32(at: base, bigEndian: false) == 0xFEEDFACF else { return nil }
        let commandCount = Int(data.uint32(at: base + 16, bigEndian: false))
        var offset = base + 32
        var signature: (offset: Int, size: Int)?
        for _ in 0..<commandCount {
            guard offset + 8 <= data.count else { return nil }
            let command = data.uint32(at: offset, bigEndian: false)
            let size = Int(data.uint32(at: offset + 4, bigEndian: false))
            if command == 0x1D {
                signature = (base + Int(data.uint32(at: offset + 8, bigEndian: false)),
                             Int(data.uint32(at: offset + 12, bigEndian: false)))
            }
            guard size > 0 else { return nil }
            offset += size
        }
        guard let signature, signature.offset + 12 <= data.count,
              data.uint32(at: signature.offset, bigEndian: true) == 0xFADE0CC0 else { return nil }
        let count = Int(data.uint32(at: signature.offset + 8, bigEndian: true))
        for index in 0..<count {
            let entry = signature.offset + 12 + index * 8
            guard entry + 8 <= data.count, data.uint32(at: entry, bigEndian: true) == 5 else { continue }
            let blob = signature.offset + Int(data.uint32(at: entry + 4, bigEndian: true))
            guard blob + 8 <= data.count, data.uint32(at: blob, bigEndian: true) == 0xFADE7171 else { return nil }
            let length = Int(data.uint32(at: blob + 4, bigEndian: true))
            guard length > 8, blob + length <= data.count else { return nil }
            let xml = data.subdata(in: (blob + 8)..<(blob + length))
            return (try? PropertyListSerialization.propertyList(from: xml, format: nil)) as? [String: Any]
        }
        return nil
    }
}

private extension Data {
    func uint32(at offset: Int, bigEndian: Bool) -> UInt32 {
        guard offset >= 0, offset + 4 <= count else { return 0 }
        let value = self[(startIndex + offset)..<(startIndex + offset + 4)].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        return bigEndian ? UInt32(bigEndian: value) : UInt32(littleEndian: value)
    }
}
