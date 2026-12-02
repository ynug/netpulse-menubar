import Foundation
import Testing
@testable import NetPulseCore

@Suite("traceroute の解析")
struct TracerouteParserTests {
    @Test("途中のルーターが応答しなくても宛先に届けば到達")
    func reached() {
        let output = """
        traceroute to 8.8.8.8 (8.8.8.8), 12 hops max, 48 byte packets
         1  192.168.1.1  0.615 ms
         2  *
         3  *
         4  8.8.8.8  2.387 ms
        """
        let result = TracerouteParser.parse(output, target: "8.8.8.8")
        #expect(result.hops == [
            TracerouteHop(number: 1, address: "192.168.1.1", milliseconds: 0.615),
            TracerouteHop(number: 2, address: nil, milliseconds: nil),
            TracerouteHop(number: 3, address: nil, milliseconds: nil),
            TracerouteHop(number: 4, address: "8.8.8.8", milliseconds: 2.387),
        ])
        #expect(result.reachedTarget)
        #expect(result.summary == "8.8.8.8 まで届きました（4ホップ）")
    }

    @Test("途中で止まった場合は最後に応答したホップを示す")
    func stopped() {
        let output = """
         1  192.168.1.1  0.6 ms
         2  198.51.100.1  5.1 ms !H
         3  *
        """
        let result = TracerouteParser.parse(output, target: "8.8.8.8")
        #expect(!result.reachedTarget)
        #expect(result.summary == "ホップ2（198.51.100.1）の先で止まっています")
    }

    @Test("まったく応答が無い")
    func noReply() {
        let result = TracerouteParser.parse(" 1  *\n 2  *\n", target: "8.8.8.8")
        #expect(result.hops.count == 2)
        #expect(result.summary.hasPrefix("応答がありません"))
        #expect(TracerouteParser.parse("", target: "8.8.8.8").hops.isEmpty)
    }
}

@Suite("キャプティブポータルの検出")
struct CaptivePortalTests {
    @Test("Success が返ればログイン画面なし")
    func success() {
        let body = "<HTML><HEAD><TITLE>Success</TITLE></HEAD><BODY>Success</BODY></HTML>"
        #expect(CaptivePortalResult.evaluate(statusCode: 200, body: body) == .notDetected)
    }

    @Test("別の内容・リダイレクトならログイン画面あり")
    func detected() {
        #expect(CaptivePortalResult.evaluate(statusCode: 200, body: "<html>Hotel Wi-Fi login</html>") == .detected)
        #expect(CaptivePortalResult.evaluate(statusCode: 302, body: "") == .detected)
    }

    @Test("ログイン画面があれば Web は 🔴 で、原因はログイン画面")
    func webStage() {
        let site = HTTPSSite(url: URL(string: "https://cloudflare.com")!, label: "Cloudflare")
        let stage = DiagnosticsEvaluator.evaluateWeb(
            [HTTPSOutcome(site: site, result: .success(milliseconds: 50, statusCode: 302))],
            captivePortal: .detected
        )
        #expect(stage.level == .error)
        #expect(stage.message?.contains("ログイン画面") == true)
    }

    @Test("検出先に接続できないだけなら判定に使わない")
    func unavailable() {
        let site = HTTPSSite(url: URL(string: "https://cloudflare.com")!, label: "Cloudflare")
        let stage = DiagnosticsEvaluator.evaluateWeb(
            [HTTPSOutcome(site: site, result: .success(milliseconds: 50, statusCode: 200))],
            captivePortal: .unavailable(reason: "タイムアウト")
        )
        #expect(stage.level == .ok)
        #expect(stage.items.last?.level == .unknown)
    }
}

@Suite("パケットロス・ジッター（20回の ping）")
struct QualityTests {
    private let target = PingTarget(address: "8.8.8.8", label: "Google")

    private func stats(sent: Int = 20, times: [Double]) -> PingStatistics {
        PingStatistics(transmitted: sent, received: times.count, roundTripTimes: times)
    }

    @Test("ロス 5% 以上で 🟡、表示にジッターを含む")
    func loss() {
        let ok = DiagnosticsEvaluator.evaluateQuality([PingOutcome(target: target, statistics: stats(times: Array(repeating: 10, count: 20)))])
        #expect(ok.first?.level == .ok)
        #expect(ok.first?.detail == "10 ms・ジッター 0.0 ms・ロス 0%")

        let lossy = DiagnosticsEvaluator.evaluateQuality([PingOutcome(target: target, statistics: stats(times: Array(repeating: 10, count: 19)))])
        #expect(lossy.first?.level == .warning)
    }

    @Test("段階チェックに問題が無くても、パケットロスがあれば原因の候補に出す")
    func causeFromQuality() {
        let input = DiagnosticsInput(
            local: LocalInput(isConnected: true, interfaceName: "en0", ipv4: "192.168.1.23", hasRoutableIPv6: false),
            quality: [PingOutcome(target: target, statistics: stats(times: Array(repeating: 10, count: 15)))]
        )
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.cause?.level == .warning)
        #expect(report.cause?.message.contains("パケットロス") == true)
        // メニューバーの色には使わない（バックグラウンドでは計測しないため）
        #expect(report.menuBarLevel == .ok)
    }
}

@Suite("接続状態")
struct ConnectionDetailsTests {
    @Test("トンネルのインターフェース名", arguments: [
        ("utun4", true), ("ipsec0", true), ("ppp0", true), ("en0", false), ("bridge0", false),
    ])
    func tunnel(name: String, expected: Bool) {
        #expect(ConnectionDetails.isTunnelInterface(name) == expected)
    }

    @Test("有効なプロキシの種類")
    func proxies() {
        #expect(ConnectionDetails.enabledProxies(from: ["HTTPEnable": 0, "HTTPSEnable": 0]) == [])
        #expect(ConnectionDetails.enabledProxies(from: ["HTTPEnable": 1, "HTTPSEnable": 1, "ProxyAutoConfigEnable": 1]) == ["HTTP", "HTTPS", "自動設定（PAC）"])
    }

    @Test("チャンネルの表示")
    func channel() {
        #expect(WiFiDetails(rssi: -50, noise: -90, channel: 36, band: .ghz5, transmitRateMbps: 866).channelText == "36（5GHz）")
        #expect(WiFiDetails(rssi: -50, noise: -90, channel: 36, band: .ghz5, channelWidthMHz: 80, transmitRateMbps: 866).channelText == "36（5GHz・80MHz）")
        #expect(WiFiDetails(rssi: -50, noise: -90, channel: 6, band: nil, channelWidthMHz: 20, transmitRateMbps: 144).channelText == "6（20MHz）")
        #expect(WiFiDetails(rssi: -50, noise: -90, channel: 9, band: nil, transmitRateMbps: 0).channelText == "9")
        #expect(WiFiDetails(rssi: -50, noise: -90, channel: nil, band: nil, transmitRateMbps: 0).channelText == "—")
    }

    @Test("チャンネル幅（CWChannelWidth の値）", arguments: [
        (0, nil), (1, 20), (2, 40), (3, 80), (4, 160), (99, nil),
    ] as [(Int, Int?)])
    func channelWidth(raw: Int, expected: Int?) {
        #expect(WiFiDetails.channelWidthMHz(coreWLANRawValue: raw) == expected)
    }

    @Test("セキュリティ方式と規格（CoreWLAN の値との対応）")
    func securityAndPHY() {
        #expect(WiFiSecurity(rawValue: 0)?.title == "なし（暗号化されていない）")
        #expect(WiFiSecurity(rawValue: 4)?.title == "WPA2 パーソナル")
        #expect(WiFiSecurity(rawValue: 11)?.title == "WPA3 パーソナル")
        #expect(WiFiSecurity(rawValue: 13)?.title == "WPA2/WPA3 パーソナル")
        #expect(WiFiSecurity(rawValue: Int.max) == nil)
        #expect(WiFiPHYMode(rawValue: 0) == nil)
        #expect(WiFiPHYMode(rawValue: 5)?.title == "Wi-Fi 5（802.11ac）")
        #expect(WiFiPHYMode(rawValue: 6)?.title == "Wi-Fi 6（802.11ax）")
        #expect(WiFiPHYMode(rawValue: 7)?.title == "Wi-Fi 7（802.11be）")
    }

    @Test("MAC アドレスがプライベート（ローカル管理）か", arguments: [
        ("26:e3:39:c5:c6:56", true),
        ("d0:11:e5:a2:1f:59", false),
        ("02:00:00:00:00:00", true),
        ("fe:ff:ff:ff:ff:ff", true),
        ("00:00:00:00:00:00", false),
        ("2:e3:39:c5:c6:56", true),
        ("26:e3:39:c5:c6", nil),
        ("26:e3:39:c5:c6:zz", nil),
        ("26:e3:39:c5:c6:566", nil),
        ("", nil),
    ] as [(String, Bool?)])
    func privateAddress(address: String, expected: Bool?) {
        #expect(MACAddress.isLocallyAdministered(address) == expected)
    }

    @Test("電波強度の段階（境界の値を含む）", arguments: [
        (-30, "強い"), (-60, "強い"), (-61, "普通"), (-70, "普通"),
        (-71, "弱い"), (-80, "弱い"), (-81, "とても弱い"), (-95, "とても弱い"),
    ])
    func signalStrength(rssi: Int, expected: String) {
        #expect(WiFiDetails.SignalStrength(rssi: rssi)?.title == expected)
        #expect(WiFiDetails(rssi: rssi, noise: -90, channel: 36, band: .ghz5, transmitRateMbps: 866).rssiText == "\(rssi) dBm（\(expected)）")
    }

    @Test("電波強度が読めない（0）ときは段階を付けない")
    func signalStrengthUnknown() {
        #expect(WiFiDetails.SignalStrength(rssi: 0) == nil)
        #expect(WiFiDetails(rssi: 0, noise: 0, channel: 36, band: .ghz5, transmitRateMbps: 866).rssiText == "0 dBm")
    }

    @Test("MAC アドレスの種類の表示")
    func addressKind() {
        let base = (rssi: -50, noise: -90)
        #expect(WiFiDetails(rssi: base.rssi, noise: base.noise, channel: 36, band: .ghz5, transmitRateMbps: 866, isPrivateAddress: true).addressKindText == "プライベート（固定またはローテーション）")
        #expect(WiFiDetails(rssi: base.rssi, noise: base.noise, channel: 36, band: .ghz5, transmitRateMbps: 866, isPrivateAddress: false).addressKindText == "実機のアドレス（プライベートアドレスはオフ）")
        #expect(WiFiDetails(rssi: base.rssi, noise: base.noise, channel: 36, band: .ghz5, transmitRateMbps: 866).addressKindText == "—")
    }
}
