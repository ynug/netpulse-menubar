import Testing
@testable import NetPulseCore

@Suite("ローカルIPの選択")
struct LocalIPSelectorTests {
    private func address(_ name: String, _ address: String, family: InterfaceAddress.Family = .ipv4, up: Bool = true, loopback: Bool = false) -> InterfaceAddress {
        InterfaceAddress(interfaceName: name, family: family, address: address, isUp: up, isLoopback: loopback)
    }

    @Test("優先インターフェースのIPv4を選ぶ")
    func preferred() {
        let addresses = [
            address("lo0", "127.0.0.1", loopback: true),
            address("en0", "fe80::1", family: .ipv6),
            address("en0", "192.168.1.23"),
            address("en7", "10.0.0.5"),
            address("utun3", "100.64.0.2"),
        ]
        #expect(LocalIPSelector.primaryIPv4(from: addresses, preferredInterface: "en7") == "10.0.0.5")
        #expect(LocalIPSelector.primaryIPv4(from: addresses, preferredInterface: "en0") == "192.168.1.23")
    }

    @Test("優先インターフェースにIPv4が無ければ nil（IPv6のみの環境）")
    func preferredWithoutIPv4() {
        let addresses = [address("en0", "2001:db8::1", family: .ipv6), address("en7", "10.0.0.5")]
        #expect(LocalIPSelector.primaryIPv4(from: addresses, preferredInterface: "en0") == nil)
    }

    @Test("優先インターフェースが無ければ最初の en* を選ぶ（VPNやループバックは除く）")
    func fallback() {
        let addresses = [
            address("lo0", "127.0.0.1", loopback: true),
            address("utun3", "100.64.0.2"),
            address("en1", "192.168.1.50"),
        ]
        #expect(LocalIPSelector.primaryIPv4(from: addresses, preferredInterface: nil) == "192.168.1.50")
    }

    @Test("無効なインターフェースは選ばない")
    func skipDown() {
        let addresses = [address("en0", "192.168.1.23", up: false)]
        #expect(LocalIPSelector.primaryIPv4(from: addresses, preferredInterface: "en0") == nil)
        #expect(LocalIPSelector.primaryIPv4(from: [], preferredInterface: nil) == nil)
    }

    @Test("169.254.x.x はリンクローカル", arguments: [
        ("169.254.10.20", true),
        ("192.168.1.23", false),
        ("169.25.1.1", false),
    ])
    func linkLocal(address: String, expected: Bool) {
        #expect(LocalIPSelector.isLinkLocalIPv4(address) == expected)
    }
}
