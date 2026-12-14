import Foundation

enum SipHash {
    static func hash(key: Data, message: Data) -> UInt64 {
        precondition(key.count == 16)
        let key = [UInt8](key)
        let message = [UInt8](message)
        let k0 = littleEndian(key, at: 0)
        let k1 = littleEndian(key, at: 8)
        var v0: UInt64 = 0x736f6d6570736575 ^ k0
        var v1: UInt64 = 0x646f72616e646f6d ^ k1
        var v2: UInt64 = 0x6c7967656e657261 ^ k0
        var v3: UInt64 = 0x7465646279746573 ^ k1

        func round() {
            v0 = v0 &+ v1; v1 = rotate(v1, 13); v1 ^= v0; v0 = rotate(v0, 32)
            v2 = v2 &+ v3; v3 = rotate(v3, 16); v3 ^= v2
            v0 = v0 &+ v3; v3 = rotate(v3, 21); v3 ^= v0
            v2 = v2 &+ v1; v1 = rotate(v1, 17); v1 ^= v2; v2 = rotate(v2, 32)
        }

        let fullBlocks = message.count / 8
        for block in 0..<fullBlocks {
            let m = littleEndian(message, at: block * 8)
            v3 ^= m
            round(); round()
            v0 ^= m
        }

        var last = UInt64(message.count & 0xff) << 56
        for (index, byte) in message[(fullBlocks * 8)...].enumerated() {
            last |= UInt64(byte) << (8 * UInt64(index))
        }
        v3 ^= last
        round(); round()
        v0 ^= last

        v2 ^= 0xff
        round(); round(); round(); round()
        return v0 ^ v1 ^ v2 ^ v3
    }

    static func authTag(altIRK: Data, identifier: String) -> Data {
        let output = hash(key: altIRK, message: Data(identifier.utf8))
        let bytes = (0..<8).map { UInt8(truncatingIfNeeded: output >> (8 * UInt64($0))) }
        return Data((0..<6).map { bytes[5 - $0] })
    }

    private static func rotate(_ value: UInt64, _ amount: UInt64) -> UInt64 {
        value << amount | value >> (64 - amount)
    }

    private static func littleEndian(_ bytes: [UInt8], at offset: Int) -> UInt64 {
        (0..<8).reduce(0) { $0 | UInt64(bytes[offset + $1]) << (8 * UInt64($1)) }
    }
}
