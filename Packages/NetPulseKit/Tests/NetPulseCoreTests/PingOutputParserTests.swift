import Testing
@testable import NetPulseCore

@Suite("ping の出力の解析")
struct PingOutputParserTests {
    @Test("すべて応答あり")
    func allReplies() throws {
        let output = """
        PING 1.1.1.1 (1.1.1.1): 56 data bytes
        64 bytes from 1.1.1.1: icmp_seq=0 ttl=59 time=3.120 ms
        64 bytes from 1.1.1.1: icmp_seq=1 ttl=59 time=2.956 ms
        64 bytes from 1.1.1.1: icmp_seq=2 ttl=59 time=2.885 ms

        --- 1.1.1.1 ping statistics ---
        3 packets transmitted, 3 packets received, 0.0% packet loss
        round-trip min/avg/max/stddev = 2.885/2.987/3.120/0.098 ms
        """
        let stats = try #require(PingOutputParser.parse(output))
        #expect(stats.transmitted == 3)
        #expect(stats.received == 3)
        #expect(stats.roundTripTimes == [3.120, 2.956, 2.885])
        #expect(stats.lossRate == 0)
        #expect(abs(try #require(stats.averageMs) - 2.987) < 0.001)
        // ジッター = (|2.956-3.120| + |2.885-2.956|) / 2 = 0.1175
        #expect(abs(try #require(stats.jitterMs) - 0.1175) < 0.0001)
    }

    @Test("応答なし")
    func noReply() throws {
        let output = """
        PING 192.0.2.1 (192.0.2.1): 56 data bytes
        Request timeout for icmp_seq 0

        --- 192.0.2.1 ping statistics ---
        2 packets transmitted, 0 packets received, 100.0% packet loss
        """
        let stats = try #require(PingOutputParser.parse(output))
        #expect(stats.transmitted == 2)
        #expect(stats.received == 0)
        #expect(stats.lossRate == 1)
        #expect(stats.averageMs == nil)
        #expect(stats.jitterMs == nil)
    }

    @Test("一部ロス・重複応答は数えない")
    func partialLossAndDuplicate() throws {
        let output = """
        PING 8.8.8.8 (8.8.8.8): 56 data bytes
        64 bytes from 8.8.8.8: icmp_seq=0 ttl=117 time=10.000 ms
        64 bytes from 8.8.8.8: icmp_seq=0 ttl=117 time=11.000 ms (DUP!)
        Request timeout for icmp_seq 1
        64 bytes from 8.8.8.8: icmp_seq=2 ttl=117 time=14.000 ms
        64 bytes from 8.8.8.8: icmp_seq=3 ttl=117 time=12.000 ms

        --- 8.8.8.8 ping statistics ---
        4 packets transmitted, 3 packets received, +1 duplicates, 25.0% packet loss
        round-trip min/avg/max/stddev = 10.000/12.000/14.000/1.633 ms
        """
        let stats = try #require(PingOutputParser.parse(output))
        #expect(stats.transmitted == 4)
        #expect(stats.received == 3)
        #expect(stats.roundTripTimes == [10, 14, 12])
        #expect(stats.lossRate == 0.25)
        #expect(stats.jitterMs == 3) // (4 + 2) / 2
    }

    @Test("統計行が無ければ nil")
    func garbage() {
        #expect(PingOutputParser.parse("") == nil)
        #expect(PingOutputParser.parse("ping: cannot resolve example.invalid: Unknown host") == nil)
    }
}
