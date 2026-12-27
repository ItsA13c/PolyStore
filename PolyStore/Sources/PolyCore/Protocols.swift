import Foundation
import CryptoKit

// MARK: - TLV8 (RemotePairing / HomeKit framing)

public enum TLV8 {
    public struct Item: Equatable {
        public let type: UInt8
        public let value: Data
        public init(type: UInt8, value: Data) {
            self.type = type
            self.value = value
        }
    }

    public static func encode(_ items: [Item]) -> Data {
        var out = Data()
        for item in items {
            if item.value.isEmpty {
                out.append(item.type)
                out.append(0)
                continue
            }
            var offset = item.value.startIndex
            while offset < item.value.endIndex {
                let end = min(offset + 255, item.value.endIndex)
                let chunk = item.value[offset..<end]
                out.append(item.type)
                out.append(UInt8(chunk.count))
                out.append(chunk)
                offset = end
            }
        }
        return out
    }

    public static func decode(_ data: Data) -> [Item] {
        var items: [Item] = []
        var pos = data.startIndex
        while pos + 2 <= data.endIndex {
            let type = data[pos]
            let length = Int(data[pos + 1])
            pos += 2
            guard pos + length <= data.endIndex else { break }
            let slice = Data(data[pos..<(pos + length)])
            if let last = items.last, last.type == type, length > 0 {
                // Merge fragmented consecutive TLV8 items of the same type
                var merged = last.value
                merged.append(slice)
                items[items.count - 1] = Item(type: type, value: merged)
            } else {
                items.append(Item(type: type, value: slice))
            }
            pos += length
        }
        return items
    }

    public static func dictionary(_ data: Data) -> [UInt8: Data] {
        var dict: [UInt8: Data] = [:]
        for item in decode(data) {
            if var existing = dict[item.type] {
                existing.append(item.value)
                dict[item.type] = existing
            } else {
                dict[item.type] = item.value
            }
        }
        return dict
    }
}

// MARK: - SipHash-2-4 (RemotePairing DNS-SD auth tags)

public enum SipHash24 {
    public static func hash(key: Data, message: Data) -> UInt64 {
        precondition(key.count == 16, "SipHash-2-4 requires a 16-byte key")
        let k0 = loadLE64(key, offset: 0)
        let k1 = loadLE64(key, offset: 8)
        var v0 = k0 ^ 0x736f6d6570736575
        var v1 = k1 ^ 0x646f72616e646f6d
        var v2 = k0 ^ 0x6c7967656e657261
        var v3 = k1 ^ 0x7465646279746573

        @inline(__always) func rotl(_ x: UInt64, _ b: UInt64) -> UInt64 {
            (x << b) | (x >> (64 - b))
        }
        @inline(__always) func sipRound() {
            v0 = v0 &+ v1; v1 = rotl(v1, 13); v1 ^= v0; v0 = rotl(v0, 32)
            v2 = v2 &+ v3; v3 = rotl(v3, 16); v3 ^= v2
            v0 = v0 &+ v3; v3 = rotl(v3, 21); v3 ^= v0
            v2 = v2 &+ v1; v1 = rotl(v1, 17); v1 ^= v2; v2 = rotl(v2, 32)
        }

        let count = message.count
        let fullBlocks = count / 8
        for i in 0..<fullBlocks {
            let m = loadLE64(message, offset: i * 8)
            v3 ^= m
            sipRound(); sipRound()
            v0 ^= m
        }

        var tail = UInt64(count & 0xFF) << 56
        let remStart = fullBlocks * 8
        for i in 0..<(count - remStart) {
            tail |= UInt64(message[message.startIndex + remStart + i]) << UInt64(i * 8)
        }
        v3 ^= tail
        sipRound(); sipRound()
        v0 ^= tail

        v2 ^= 0xFF
        sipRound(); sipRound(); sipRound(); sipRound()
        return v0 ^ v1 ^ v2 ^ v3
    }

    private static func loadLE64(_ data: Data, offset: Int) -> UInt64 {
        var val: UInt64 = 0
        for i in 0..<8 {
            val |= UInt64(data[data.startIndex + offset + i]) << UInt64(i * 8)
        }
        return val
    }
}

// MARK: - OPACK (Compact binary serialization for RemotePairing)

public enum OPACKValue: Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case data(Data)
    case string(String)
    case array([OPACKValue])
    case dictionary([(OPACKValue, OPACKValue)])

    public static func == (lhs: OPACKValue, rhs: OPACKValue) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null): return true
        case (.bool(let a), .bool(let b)): return a == b
        case (.int(let a), .int(let b)): return a == b
        case (.data(let a), .data(let b)): return a == b
        case (.string(let a), .string(let b)): return a == b
        case (.array(let a), .array(let b)): return a == b
        case (.dictionary(let a), .dictionary(let b)):
            guard a.count == b.count else { return false }
            return zip(a, b).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        default: return false
        }
    }
}

public enum OPACK {
    public static func encode(_ value: OPACKValue) -> Data {
        var out = Data()
        encode(value, into: &out)
        return out
    }

    private static func encode(_ value: OPACKValue, into out: inout Data) {
        switch value {
        case .null:
            out.append(0x04)
        case .bool(let b):
            out.append(b ? 0x01 : 0x02)
        case .int(let n):
            if n >= 0 && n <= 0x27 {
                out.append(UInt8(0x08 + n))
            } else if n >= 0 && n <= 0xFF {
                out.append(0x30)
                out.append(UInt8(n))
            } else if n >= 0 && n <= 0xFFFF {
                out.append(0x31)
                var le = UInt16(n).littleEndian
                withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
            } else if n >= Int32.min && n <= Int32.max {
                out.append(0x32)
                var le = Int32(n).littleEndian
                withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
            } else {
                out.append(0x33)
                var le = n.littleEndian
                withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
            }
        case .string(let s):
            let utf8 = Data(s.utf8)
            encodeSized(base: 0x40, count: utf8.count, payload: utf8, into: &out)
        case .data(let d):
            encodeSized(base: 0x70, count: d.count, payload: d, into: &out)
        case .array(let items):
            if items.count < 0x0F {
                out.append(0xD0 | UInt8(items.count))
            } else {
                out.append(0xDF)
            }
            for item in items { encode(item, into: &out) }
            if items.count >= 0x0F { out.append(0x03) }
        case .dictionary(let pairs):
            if pairs.count < 0x0F {
                out.append(0xE0 | UInt8(pairs.count))
            } else {
                out.append(0xEF)
            }
            for (k, v) in pairs {
                encode(k, into: &out)
                encode(v, into: &out)
            }
            if pairs.count >= 0x0F { out.append(0x03) }
        }
    }

    private static func encodeSized(base: UInt8, count: Int, payload: Data, into out: inout Data) {
        if count <= 0x20 {
            out.append(base | UInt8(count))
        } else if count <= 0xFF {
            out.append(base + 0x21)
            out.append(UInt8(count))
        } else if count <= 0xFFFF {
            out.append(base + 0x22)
            var le = UInt16(count).littleEndian
            withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        } else {
            out.append(base + 0x23)
            var le = UInt32(count).littleEndian
            withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        }
        out.append(payload)
    }

    public static func decode(_ data: Data) -> OPACKValue? {
        var pos = data.startIndex
        return decode(data, pos: &pos)
    }

    private static func decode(_ data: Data, pos: inout Int) -> OPACKValue? {
        guard pos < data.endIndex else { return nil }
        let tag = data[pos]; pos += 1
        switch tag {
        case 0x01: return .bool(true)
        case 0x02: return .bool(false)
        case 0x04: return .null
        case 0x08...0x2F: return .int(Int64(tag - 0x08))
        case 0x30:
            guard pos + 1 <= data.endIndex else { return nil }
            let v = Int64(data[pos]); pos += 1
            return .int(v)
        case 0x31:
            guard pos + 2 <= data.endIndex else { return nil }
            let v = UInt16(data[pos]) | (UInt16(data[pos + 1]) << 8); pos += 2
            return .int(Int64(v))
        case 0x32:
            guard pos + 4 <= data.endIndex else { return nil }
            let raw = data[pos..<(pos + 4)].withUnsafeBytes { $0.loadUnaligned(as: Int32.self).littleEndian }
            pos += 4
            return .int(Int64(raw))
        case 0x33:
            guard pos + 8 <= data.endIndex else { return nil }
            let raw = data[pos..<(pos + 8)].withUnsafeBytes { $0.loadUnaligned(as: Int64.self).littleEndian }
            pos += 8
            return .int(raw)
        case 0x40...0x60:
            return readString(data, len: Int(tag - 0x40), pos: &pos)
        case 0x61:
            guard let n = readLen(data, bytes: 1, pos: &pos) else { return nil }
            return readString(data, len: n, pos: &pos)
        case 0x62:
            guard let n = readLen(data, bytes: 2, pos: &pos) else { return nil }
            return readString(data, len: n, pos: &pos)
        case 0x63:
            guard let n = readLen(data, bytes: 4, pos: &pos) else { return nil }
            return readString(data, len: n, pos: &pos)
        case 0x70...0x90:
            return readBytes(data, len: Int(tag - 0x70), pos: &pos)
        case 0x91:
            guard let n = readLen(data, bytes: 1, pos: &pos) else { return nil }
            return readBytes(data, len: n, pos: &pos)
        case 0x92:
            guard let n = readLen(data, bytes: 2, pos: &pos) else { return nil }
            return readBytes(data, len: n, pos: &pos)
        case 0x93:
            guard let n = readLen(data, bytes: 4, pos: &pos) else { return nil }
            return readBytes(data, len: n, pos: &pos)
        case 0xD0...0xDE:
            let count = Int(tag - 0xD0)
            var items: [OPACKValue] = []
            for _ in 0..<count {
                guard let v = decode(data, pos: &pos) else { return nil }
                items.append(v)
            }
            return .array(items)
        case 0xDF:
            var items: [OPACKValue] = []
            while pos < data.endIndex && data[pos] != 0x03 {
                guard let v = decode(data, pos: &pos) else { return nil }
                items.append(v)
            }
            if pos < data.endIndex { pos += 1 }
            return .array(items)
        case 0xE0...0xEE:
            let count = Int(tag - 0xE0)
            var pairs: [(OPACKValue, OPACKValue)] = []
            for _ in 0..<count {
                guard let k = decode(data, pos: &pos), let v = decode(data, pos: &pos) else { return nil }
                pairs.append((k, v))
            }
            return .dictionary(pairs)
        case 0xEF:
            var pairs: [(OPACKValue, OPACKValue)] = []
            while pos < data.endIndex && data[pos] != 0x03 {
                guard let k = decode(data, pos: &pos), let v = decode(data, pos: &pos) else { return nil }
                pairs.append((k, v))
            }
            if pos < data.endIndex { pos += 1 }
            return .dictionary(pairs)
        default:
            return nil
        }
    }

    private static func readLen(_ data: Data, bytes: Int, pos: inout Int) -> Int? {
        guard pos + bytes <= data.endIndex else { return nil }
        var n = 0
        for i in 0..<bytes { n |= Int(data[pos + i]) << (i * 8) }
        pos += bytes
        return n
    }

    private static func readString(_ data: Data, len: Int, pos: inout Int) -> OPACKValue? {
        guard pos + len <= data.endIndex else { return nil }
        let s = String(data: data[pos..<(pos + len)], encoding: .utf8) ?? ""
        pos += len
        return .string(s)
    }

    private static func readBytes(_ data: Data, len: Int, pos: inout Int) -> OPACKValue? {
        guard pos + len <= data.endIndex else { return nil }
        let d = Data(data[pos..<(pos + len)])
        pos += len
        return .data(d)
    }
}

// MARK: - HKDF / ChaCha20-Poly1305 Helpers (CryptoKit)

public enum PolyCrypto {
    public static func sha256(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    public static func hmacSHA256(key: Data, message: Data) -> Data {
        let sk = SymmetricKey(data: key)
        return Data(HMAC<SHA256>.authenticationCode(for: message, using: sk))
    }

    public static func hkdfSHA256(ikm: Data, salt: Data, info: Data, length: Int) -> Data {
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: ikm),
            salt: salt,
            info: info,
            outputByteCount: length
        )
        return key.withUnsafeBytes { Data($0) }
    }

    public static func sealChaChaPoly(key: Data, nonce: Data, plaintext: Data, aad: Data = Data()) throws -> Data {
        let sk = SymmetricKey(data: key)
        let n = try ChaChaPoly.Nonce(data: nonce)
        let box = try ChaChaPoly.seal(plaintext, using: sk, nonce: n, authenticating: aad)
        return box.ciphertext + box.tag
    }

    public static func openChaChaPoly(key: Data, nonce: Data, ciphertextAndTag: Data, aad: Data = Data()) throws -> Data {
        guard ciphertextAndTag.count >= 16 else { throw CryptoKitError.incorrectParameterSize }
        let sk = SymmetricKey(data: key)
        let n = try ChaChaPoly.Nonce(data: nonce)
        let ct = ciphertextAndTag.dropLast(16)
        let tag = ciphertextAndTag.suffix(16)
        let box = try ChaChaPoly.SealedBox(nonce: n, ciphertext: ct, tag: tag)
        return try ChaChaPoly.open(box, using: sk, authenticating: aad)
    }

    /// Standard RFC 5054 2048-bit SRP-6a safe prime modulus (hex) used by Apple GrandSlam.
    public static let srp2048PrimeHex = (
        "AC6BDB41324A9A9BF166DE5E1389582FAF72B6651987EE07FC3192943DB56050" +
        "A37329CBB4A099ED8193E0757767A13DD52312AB4B03310DCD7F48A9DA04FD50" +
        "E8083969EDB767B0CF6095179A163AB3661A05FBD5FAAAE82918A9962F0B93B8" +
        "55F97993EC975EEAA80D740ADBF4FF747359D041D5C33EA71D281E446B14773B" +
        "CA97B43A23FB801676BD207A436C6481F1D2B9078717461A5B9D32E688F87748" +
        "544523B524B0D57D5EA77A2775D2ECFA032CFBDBF52FB3786160279004E57AE6" +
        "AF874E7303CE53299CCC041C7BC308D82A5698F3A8D0C38271AE35F8E9DBFBB6" +
        "94B5C803D89F7AE435DE236D525F54759B65E372FCD68EF20FA7111F9E4AFF73"
    )
}

// MARK: - RemoteXPC Frame Header

public struct RemoteXPCFrame: Equatable {
    public static let magic: UInt32 = 0x29B00B92

    public let flags: UInt32
    public let streamID: UInt64
    public let body: Data

    public init(flags: UInt32, streamID: UInt64, body: Data) {
        self.flags = flags
        self.streamID = streamID
        self.body = body
    }

    public func encode() -> Data {
        var out = Data(capacity: 24 + body.count)
        appendLE32(Self.magic, to: &out)
        appendLE32(flags, to: &out)
        appendLE64(UInt64(body.count), to: &out)
        appendLE64(streamID, to: &out)
        out.append(body)
        return out
    }

    public static func decode(from data: Data) -> (frame: RemoteXPCFrame, consumed: Int)? {
        guard data.count >= 24 else { return nil }
        let magic = data[data.startIndex..<(data.startIndex + 4)].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }
        guard magic == Self.magic else { return nil }
        let flags = data[(data.startIndex + 4)..<(data.startIndex + 8)].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }
        let length = Int(data[(data.startIndex + 8)..<(data.startIndex + 16)].withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).littleEndian })
        let streamID = data[(data.startIndex + 16)..<(data.startIndex + 24)].withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).littleEndian }
        guard data.count >= 24 + length else { return nil }
        let body = Data(data[(data.startIndex + 24)..<(data.startIndex + 24 + length)])
        return (RemoteXPCFrame(flags: flags, streamID: streamID, body: body), 24 + length)
    }

    private func appendLE32(_ v: UInt32, to d: inout Data) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
    }

    private func appendLE64(_ v: UInt64, to d: inout Data) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
    }
}
