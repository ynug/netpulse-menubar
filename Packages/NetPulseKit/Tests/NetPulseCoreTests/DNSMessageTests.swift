import Foundation
import Testing
@testable import NetPulseCore

@Suite("DNSメッセージの作成と解析")
struct DNSMessageTests {
    @Test("問い合わせパケットの作成")
    func makeQuery() throws {
        let data = try #require(DNSMessage.makeQuery(id: 0x1234, name: "google.com"))
        let expected: [UInt8] = [
            0x12, 0x34, // ID
            0x01, 0x00, // RD
            0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, // QD=1, AN=0, NS=0, AR=0
            6, 0x67, 0x6F, 0x6F, 0x67, 0x6C, 0x65, // google
            3, 0x63, 0x6F, 0x6D, // com
            0, // 名前の終わり
            0x00, 0x01, // A
            0x00, 0x01, // IN
        ]
        #expect([UInt8](data) == expected)
    }

    @Test("不正な名前は作らない", arguments: ["", ".", "a..b", String(repeating: "a", count: 64) + ".com"])
    func invalidName(name: String) {
        #expect(DNSMessage.makeQuery(id: 1, name: name) == nil)
    }

    @Test("末尾のドットは無視する")
    func trailingDot() {
        #expect(DNSMessage.makeQuery(id: 1, name: "apple.com.") == DNSMessage.makeQuery(id: 1, name: "apple.com"))
    }

    @Test("圧縮ポインタを含む応答から A レコードを取り出す")
    func parseCompressedAnswers() throws {
        var bytes = header(id: 0x1234, flags: 0x8180, questions: 1, answers: 3)
        bytes += question("example.com")
        // CNAME（読み飛ばす）
        bytes += [0xC0, 0x0C, 0x00, 0x05, 0x00, 0x01, 0, 0, 0x0E, 0x10, 0x00, 0x02, 0xC0, 0x0C]
        // A 93.184.216.34
        bytes += [0xC0, 0x0C, 0x00, 0x01, 0x00, 0x01, 0, 0, 0x0E, 0x10, 0x00, 0x04, 93, 184, 216, 34]
        // A 192.0.2.1
        bytes += [0xC0, 0x0C, 0x00, 0x01, 0x00, 0x01, 0, 0, 0x0E, 0x10, 0x00, 0x04, 192, 0, 2, 1]

        let response = try DNSMessage.parseResponse(Data(bytes), expectedID: 0x1234)
        #expect(response.responseCode == .noError)
        #expect(response.isTruncated == false)
        #expect(response.ipv4Addresses == ["93.184.216.34", "192.0.2.1"])
    }

    @Test("NXDOMAIN")
    func nameError() throws {
        var bytes = header(id: 7, flags: 0x8183, questions: 1, answers: 0)
        bytes += question("nonexistent.invalid")
        let response = try DNSMessage.parseResponse(Data(bytes), expectedID: 7)
        #expect(response.responseCode == .nameError)
        #expect(response.ipv4Addresses.isEmpty)
    }

    @Test("ID が違う応答は受け付けない")
    func idMismatch() {
        let bytes = header(id: 1, flags: 0x8180, questions: 0, answers: 0)
        #expect(throws: DNSMessage.ParseError.idMismatch) {
            try DNSMessage.parseResponse(Data(bytes), expectedID: 2)
        }
    }

    @Test("問い合わせ（QR=0）は応答として受け付けない")
    func notAResponse() {
        let bytes = header(id: 1, flags: 0x0100, questions: 0, answers: 0)
        #expect(throws: DNSMessage.ParseError.notAResponse) {
            try DNSMessage.parseResponse(Data(bytes), expectedID: 1)
        }
    }

    @Test("短すぎる・壊れた応答")
    func malformed() {
        #expect(throws: DNSMessage.ParseError.tooShort) {
            try DNSMessage.parseResponse(Data([0x00, 0x01]), expectedID: 1)
        }
        // 回答が1件あるはずなのにデータが途中で終わる
        var bytes = header(id: 1, flags: 0x8180, questions: 1, answers: 1)
        bytes += question("a.com")
        bytes += [0xC0, 0x0C, 0x00, 0x01]
        #expect(throws: DNSMessage.ParseError.malformed) {
            try DNSMessage.parseResponse(Data(bytes), expectedID: 1)
        }
    }

    @Test("作成した問い合わせと同じ ID の応答を解析できる（往復）")
    func roundTrip() throws {
        let query = try #require(DNSMessage.makeQuery(id: 0xBEEF, name: "apple.com"))
        var bytes = [UInt8](query)
        bytes[2] = 0x81 // QR=1, RD=1
        bytes[3] = 0x80 // RA=1
        bytes[7] = 1 // ANCOUNT=1
        bytes += [0xC0, 0x0C, 0x00, 0x01, 0x00, 0x01, 0, 0, 0, 60, 0x00, 0x04, 17, 253, 144, 10]
        let response = try DNSMessage.parseResponse(Data(bytes), expectedID: 0xBEEF)
        #expect(response.ipv4Addresses == ["17.253.144.10"])
    }

    // MARK: - テスト用のパケット部品

    private func header(id: UInt16, flags: UInt16, questions: UInt16, answers: UInt16) -> [UInt8] {
        [UInt8(id >> 8), UInt8(id & 0xFF), UInt8(flags >> 8), UInt8(flags & 0xFF),
         0, UInt8(questions), 0, UInt8(answers), 0, 0, 0, 0]
    }

    private func question(_ name: String) -> [UInt8] {
        var bytes: [UInt8] = []
        for label in name.split(separator: ".") {
            bytes.append(UInt8(label.utf8.count))
            bytes += Array(label.utf8)
        }
        return bytes + [0, 0x00, 0x01, 0x00, 0x01]
    }
}
