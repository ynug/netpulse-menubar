#if DEBUG
import Foundation
import NetPulseCore

/// デモモードで表示するダミーの値（Debug ビルドのみ）
/// IP アドレスはドキュメント用に予約されたもの（RFC 5737 / RFC 3849）とプライベートアドレスだけを使う
enum DemoData {
    static let localIPv4 = "192.168.1.23"
    static let gateway = "192.168.1.1"
    static let globalIPv4 = "203.0.113.45"
    static let globalIPv6 = "2001:db8:85a3::8a2e:370:7334"
    /// 最終チェック時刻（毎回同じ画像になるよう固定）
    static let checkedAt: Date = {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = .current
        components.year = 2026
        components.month = 12
        components.day = 1
        components.hour = 10
        components.minute = 30
        components.second = 0
        return components.date ?? Date(timeIntervalSince1970: 0)
    }()

    static let wifi = WiFiDetails(
        rssi: -52, noise: -92, channel: 36, band: .ghz5, channelWidthMHz: 80, transmitRateMbps: 1201,
        security: .wpa3Personal, phyMode: .ax, isPrivateAddress: true)
    static let connection = ConnectionDetails(vpnActive: false, proxies: [], mtu: 1500)
    static let traceroute = TracerouteResult(target: CheckTargets.tracerouteTarget, hops: [
        TracerouteHop(number: 1, address: gateway, milliseconds: 0.6),
        TracerouteHop(number: 2, address: "198.51.100.1", milliseconds: 3.1),
        TracerouteHop(number: 3, address: nil, milliseconds: nil),
        TracerouteHop(number: 4, address: "203.0.113.1", milliseconds: 4.8),
        TracerouteHop(number: 5, address: CheckTargets.tracerouteTarget, milliseconds: 9.9),
    ])

    static var diagnosticsInput: DiagnosticsInput {
        let routerDNS = DNSServer(address: gateway, label: "ルーター", kind: .router)
        let dnsServers = [routerDNS] + CheckTargets.publicDNSServers
        let dnsTimes: [Double] = [8, 14, 11]
        return DiagnosticsInput(
            local: LocalInput(isConnected: true, interfaceName: "en0", ipv4: localIPv4, hasRoutableIPv6: true),
            router: RouterInput(gatewayAddress: gateway, statistics: PingStatistics(transmitted: 3, received: 3, roundTripTimes: [2.1, 2.4, 2.2])),
            internet: [
                PingOutcome(target: CheckTargets.pingTargets[0], statistics: PingStatistics(transmitted: 3, received: 3, roundTripTimes: [9.8, 10.4, 10.1])),
                PingOutcome(target: CheckTargets.pingTargets[1], statistics: PingStatistics(transmitted: 3, received: 3, roundTripTimes: [5.2, 5.6, 5.3])),
            ],
            dns: zip(dnsServers, dnsTimes).flatMap { server, time in
                CheckTargets.dnsQueryNames.map { name in
                    DNSOutcome(server: server, name: name, result: .success(milliseconds: time, addresses: ["192.0.2.1"]))
                }
            },
            web: [
                HTTPSOutcome(site: CheckTargets.httpsSites[0], result: .success(milliseconds: 48, statusCode: 301)),
                HTTPSOutcome(site: CheckTargets.httpsSites[1], result: .success(milliseconds: 62, statusCode: 200)),
            ],
            captivePortal: .notDetected,
            quality: [
                PingOutcome(target: PingTarget(address: gateway, label: "ゲートウェイ"), statistics: PingStatistics(
                    transmitted: 20, received: 20, roundTripTimes: (0..<20).map { 2.0 + Double($0 % 3) * 0.2 }
                )),
                PingOutcome(target: CheckTargets.qualityExternalTarget, statistics: PingStatistics(
                    transmitted: 20, received: 20, roundTripTimes: (0..<20).map { 10.0 + Double($0 % 4) * 0.3 }
                )),
            ]
        )
    }
}
#endif
