import Testing
@testable import NetPulseCore

@Suite("Cloudflare trace の解析")
struct CloudflareTraceParserTests {
    @Test("ip の行を取り出す")
    func ipv4() {
        let body = """
        fl=123abc
        h=1.1.1.1
        ip=203.0.113.45
        ts=1700000000.000
        visit_scheme=https
        loc=JP
        """
        #expect(CloudflareTraceParser.ipAddress(from: body) == "203.0.113.45")
    }

    @Test("IPv6・改行コード CRLF")
    func ipv6() {
        #expect(CloudflareTraceParser.ipAddress(from: "h=x\r\nip=2001:db8::1\r\nloc=JP\r\n") == "2001:db8::1")
    }

    @Test("ip が無い・空なら nil")
    func missing() {
        #expect(CloudflareTraceParser.ipAddress(from: "") == nil)
        #expect(CloudflareTraceParser.ipAddress(from: "ip=\nloc=JP") == nil)
        #expect(CloudflareTraceParser.ipAddress(from: "<html>error</html>") == nil)
    }
}
