import Foundation

/// DNSメッセージ（Aレコードの問い合わせ）の作成と解析。RFC 1035
public enum DNSMessage {
    public enum ResponseCode: Equatable, Sendable {
        case noError
        case formatError
        case serverFailure
        case nameError
        case notImplemented
        case refused
        case other(UInt8)

        init(rawValue: UInt8) {
            switch rawValue {
            case 0: self = .noError
            case 1: self = .formatError
            case 2: self = .serverFailure
            case 3: self = .nameError
            case 4: self = .notImplemented
            case 5: self = .refused
            default: self = .other(rawValue)
            }
        }
    }

    public struct Response: Equatable, Sendable {
        public let id: UInt16
        public let responseCode: ResponseCode
        public let isTruncated: Bool
        /// 回答に含まれる IPv4 アドレス
        public let ipv4Addresses: [String]
    }

    public enum ParseError: Error, Equatable, Sendable {
        case tooShort
        case idMismatch
        case notAResponse
        case malformed
    }

    private static let typeA: UInt16 = 1
    private static let classIN: UInt16 = 1

    /// Aレコードの問い合わせパケットを作る（再帰問い合わせを要求する）
    /// - Returns: 名前が不正（ラベルが空・63バイト超など）なら nil
    public static func makeQuery(id: UInt16, name: String) -> Data? {
        var data = Data()
        data.append(uint16: id)
        data.append(uint16: 0x0100) // RD（再帰要求）
        data.append(uint16: 1) // QDCOUNT
        data.append(uint16: 0) // ANCOUNT
        data.append(uint16: 0) // NSCOUNT
        data.append(uint16: 0) // ARCOUNT

        let trimmed = name.hasSuffix(".") ? String(name.dropLast()) : name
        guard !trimmed.isEmpty else { return nil }
        for label in trimmed.split(separator: ".", omittingEmptySubsequences: false) {
            let bytes = Array(label.utf8)
            guard !bytes.isEmpty, bytes.count <= 63 else { return nil }
            data.append(UInt8(bytes.count))
            data.append(contentsOf: bytes)
        }
        data.append(0)
        data.append(uint16: typeA)
        data.append(uint16: classIN)
        return data
    }

    /// 応答パケットを解析する
    public static func parseResponse(_ data: Data, expectedID: UInt16) throws(ParseError) -> Response {
        let bytes = [UInt8](data)
        guard bytes.count >= 12 else { throw .tooShort }

        let id = readUInt16(bytes, 0)
        guard id == expectedID else { throw .idMismatch }
        let flags = readUInt16(bytes, 2)
        guard flags & 0x8000 != 0 else { throw .notAResponse }
        let isTruncated = flags & 0x0200 != 0
        let code = ResponseCode(rawValue: UInt8(flags & 0x000F))
        let questionCount = Int(readUInt16(bytes, 4))
        let answerCount = Int(readUInt16(bytes, 6))

        var offset = 12
        for _ in 0..<questionCount {
            offset = try skipName(bytes, from: offset)
            offset += 4 // QTYPE + QCLASS
            guard offset <= bytes.count else { throw .malformed }
        }

        var addresses: [String] = []
        for _ in 0..<answerCount {
            offset = try skipName(bytes, from: offset)
            guard offset + 10 <= bytes.count else {
                // 切り詰められた応答では、読めたところまでを使う
                if isTruncated { break }
                throw .malformed
            }
            let type = readUInt16(bytes, offset)
            let klass = readUInt16(bytes, offset + 2)
            let length = Int(readUInt16(bytes, offset + 8))
            offset += 10
            guard offset + length <= bytes.count else {
                if isTruncated { break }
                throw .malformed
            }
            if type == typeA, klass == classIN, length == 4 {
                addresses.append(bytes[offset..<offset + 4].map(String.init).joined(separator: "."))
            }
            offset += length
        }

        return Response(id: id, responseCode: code, isTruncated: isTruncated, ipv4Addresses: addresses)
    }

    /// 名前（圧縮ポインタを含む）を読み飛ばし、次の位置を返す
    private static func skipName(_ bytes: [UInt8], from start: Int) throws(ParseError) -> Int {
        var offset = start
        while true {
            guard offset < bytes.count else { throw .malformed }
            let length = bytes[offset]
            switch length & 0xC0 {
            case 0x00:
                if length == 0 { return offset + 1 }
                offset += 1 + Int(length)
            case 0xC0:
                // 圧縮ポインタ（2バイト）で名前は終わる
                guard offset + 1 < bytes.count else { throw .malformed }
                return offset + 2
            default:
                throw .malformed
            }
        }
    }

    private static func readUInt16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
    }
}

extension Data {
    mutating func append(uint16 value: UInt16) {
        append(UInt8(value >> 8))
        append(UInt8(value & 0xFF))
    }
}
