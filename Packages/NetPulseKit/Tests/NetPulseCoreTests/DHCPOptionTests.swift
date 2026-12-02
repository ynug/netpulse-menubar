import Foundation
import Testing
@testable import NetPulseCore

@Suite("DHCP オプションの解析")
struct DHCPOptionTests {
    @Test("IPv4 アドレスの並び")
    func addresses() {
        #expect(DHCPOption.ipv4Addresses(from: Data([192, 168, 1, 1])) == ["192.168.1.1"])
        #expect(DHCPOption.ipv4Addresses(from: Data([192, 168, 1, 1, 8, 8, 8, 8])) == ["192.168.1.1", "8.8.8.8"])
    }

    @Test("空・端数は無視する")
    func edgeCases() {
        #expect(DHCPOption.ipv4Addresses(from: Data()) == [])
        #expect(DHCPOption.ipv4Addresses(from: Data([1, 2, 3])) == [])
        #expect(DHCPOption.ipv4Addresses(from: Data([10, 0, 0, 1, 99])) == ["10.0.0.1"])
    }
}
