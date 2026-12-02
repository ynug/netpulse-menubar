import Foundation
import Testing
@testable import NetPulseCore

@Suite("障害チェックの判定")
struct DiagnosticsEvaluatorTests {
    // MARK: - テスト用の値

    private let google = PingTarget(address: "8.8.8.8", label: "Google")
    private let cloudflare = PingTarget(address: "1.1.1.1", label: "Cloudflare")
    private let routerDNS = DNSServer(address: "192.168.1.1", label: "ルーター", kind: .router)
    private let googleDNS = DNSServer(address: "8.8.8.8", label: "Google", kind: .publicResolver)
    private let cloudflareDNS = DNSServer(address: "1.1.1.1", label: "Cloudflare", kind: .publicResolver)
    private let siteA = HTTPSSite(url: URL(string: "https://cloudflare.com")!, label: "Cloudflare")
    private let siteB = HTTPSSite(url: URL(string: "https://www.apple.com")!, label: "Apple")

    private func ping(_ times: [Double], sent: Int = 3) -> PingStatistics {
        PingStatistics(transmitted: sent, received: times.count, roundTripTimes: times)
    }

    private let goodLocal = LocalInput(isConnected: true, interfaceName: "en0", ipv4: "192.168.1.23", hasRoutableIPv6: false)

    private func dns(_ server: DNSServer, ok: Bool, ms: Double = 15) -> [DNSOutcome] {
        CheckTargets.dnsQueryNames.map { name in
            DNSOutcome(server: server, name: name, result: ok ? .success(milliseconds: ms, addresses: ["192.0.2.1"]) : .failure(reason: "タイムアウト"))
        }
    }

    /// すべて正常な入力
    private var healthy: DiagnosticsInput {
        DiagnosticsInput(
            local: goodLocal,
            router: RouterInput(gatewayAddress: "192.168.1.1", statistics: ping([2, 3, 2])),
            internet: [PingOutcome(target: google, statistics: ping([10, 12, 11])), PingOutcome(target: cloudflare, statistics: ping([5, 6, 5]))],
            dns: dns(routerDNS, ok: true) + dns(googleDNS, ok: true) + dns(cloudflareDNS, ok: true),
            web: [HTTPSOutcome(site: siteA, result: .success(milliseconds: 120, statusCode: 301)), HTTPSOutcome(site: siteB, result: .success(milliseconds: 200, statusCode: 200))]
        )
    }

    // MARK: - 全体

    @Test("すべて正常なら 🟢 で「問題は見つかりませんでした」")
    func allHealthy() {
        let report = DiagnosticsEvaluator.evaluate(healthy)
        #expect(report.stages.map(\.stage) == DiagnosticStage.allCases)
        #expect(report.stages.allSatisfy { $0.level == .ok })
        #expect(report.menuBarLevel == .ok)
        #expect(report.cause == .init(level: .ok, message: "問題は見つかりませんでした"))
    }

    @Test("未実行の段階は結果に含めない（バックグラウンドは1〜4のみ）")
    func partialInput() {
        var input = healthy
        input.web = nil
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.stages.map(\.stage) == [.mac, .router, .internet, .dns])
        #expect(DiagnosticsEvaluator.evaluate(DiagnosticsInput()).cause == nil)
        #expect(DiagnosticsEvaluator.evaluate(DiagnosticsInput()).menuBarLevel == .unknown)
    }

    // MARK: - 1. 自分のMac

    @Test("未接続・IPなし・リンクローカルは 🔴")
    func macErrors() {
        let cases: [LocalInput] = [
            LocalInput(isConnected: false, interfaceName: nil, ipv4: nil, hasRoutableIPv6: false),
            LocalInput(isConnected: true, interfaceName: "en0", ipv4: nil, hasRoutableIPv6: false),
            LocalInput(isConnected: true, interfaceName: "en0", ipv4: "169.254.3.4", hasRoutableIPv6: false),
        ]
        for local in cases {
            let stage = DiagnosticsEvaluator.evaluateMac(local)
            #expect(stage.level == .error)
            #expect(stage.message != nil)
        }
        #expect(DiagnosticsEvaluator.evaluateMac(cases[2]).message?.contains("DHCP") == true)
    }

    @Test("IPv6のみでも 🟢")
    func macIPv6Only() {
        let stage = DiagnosticsEvaluator.evaluateMac(LocalInput(isConnected: true, interfaceName: "en0", ipv4: nil, hasRoutableIPv6: true))
        #expect(stage.level == .ok)
    }

    @Test("Mac が 🔴 ならメニューバーも 🔴、原因は Mac")
    func macErrorIsCause() {
        var input = healthy
        input.local = LocalInput(isConnected: true, interfaceName: "en0", ipv4: "169.254.3.4", hasRoutableIPv6: false)
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.menuBarLevel == .error)
        #expect(report.cause?.message.contains("DHCP") == true)
    }

    // MARK: - 2. ルーター

    @Test("ゲートウェイの応答時間としきい値（中央値で 30ms）")
    func routerThreshold() {
        #expect(DiagnosticsEvaluator.evaluateRouter(RouterInput(gatewayAddress: "192.168.1.1", statistics: ping([29.9, 29.9, 29.9])), externalReachable: true).level == .ok)
        #expect(DiagnosticsEvaluator.evaluateRouter(RouterInput(gatewayAddress: "192.168.1.1", statistics: ping([30, 30, 30])), externalReachable: true).level == .warning)
    }

    @Test("1回だけ跳ねた値は中央値で無視する")
    func routerSpikeIgnored() {
        // 平均は 38ms だが、中央値は 5ms
        let result = DiagnosticsEvaluator.evaluateRouter(RouterInput(gatewayAddress: "192.168.1.1", statistics: ping([104, 5, 5])), externalReachable: true)
        #expect(result.level == .ok)
        #expect(result.items.first?.note == nil)
    }

    @Test("外部のほうが速ければ、ルーターの遅さは 🟢 で補足を付ける")
    func routerSlowerThanExternal() {
        let router = RouterInput(gatewayAddress: "192.168.1.1", statistics: ping([38, 37, 39]))
        let ok = DiagnosticsEvaluator.evaluateRouter(router, externalReachable: true, fastestExternalMs: 10)
        #expect(ok.level == .ok)
        #expect(ok.items.first?.note?.contains("後回し") == true)
        #expect(ok.message == nil)
        // 外部のほうが遅い・外部の結果が無いときは 🟡
        #expect(DiagnosticsEvaluator.evaluateRouter(router, externalReachable: true, fastestExternalMs: 45).level == .warning)
        #expect(DiagnosticsEvaluator.evaluateRouter(router, externalReachable: true, fastestExternalMs: nil).level == .warning)
    }

    @Test("ルーターが外部より遅くても、ロスがあれば 🟡")
    func routerSlowerThanExternalWithLoss() {
        let stats = PingStatistics(transmitted: 3, received: 2, roundTripTimes: [38, 39])
        #expect(DiagnosticsEvaluator.evaluateRouter(RouterInput(gatewayAddress: "192.168.1.1", statistics: stats), externalReachable: true, fastestExternalMs: 10).level == .warning)
    }

    @Test("evaluate では外部 ping の最も速い中央値と比べる")
    func routerComparedInFullEvaluation() {
        var input = healthy
        input.router = RouterInput(gatewayAddress: "192.168.1.1", statistics: ping([38, 37, 39]))
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.stages.first { $0.stage == .router }?.level == .ok)
    }

    @Test("中央値（奇数・偶数・空）")
    func median() {
        #expect(ping([104, 5, 6]).medianMs == 6)
        #expect(PingStatistics(transmitted: 4, received: 4, roundTripTimes: [1, 4, 2, 3]).medianMs == 2.5)
        #expect(PingStatistics(transmitted: 3, received: 0, roundTripTimes: []).medianMs == nil)
    }

    @Test("ゲートウェイのパケットロス 5% 以上は 🟡")
    func routerLoss() {
        // 20回中1回ロス = 5%
        let stats = PingStatistics(transmitted: 20, received: 19, roundTripTimes: Array(repeating: 2, count: 19))
        #expect(DiagnosticsEvaluator.evaluateRouter(RouterInput(gatewayAddress: "192.168.1.1", statistics: stats), externalReachable: true).level == .warning)
    }

    @Test("ルーターが応答しなくても外部に届いていれば 🟡（pingに応答しない設定）")
    func routerNoReplyButExternalOK() {
        var input = healthy
        input.router = RouterInput(gatewayAddress: "192.168.1.1", statistics: ping([]))
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.stage(.router)?.level == .warning)
        #expect(report.menuBarLevel == .warning)
    }

    @Test("ルーターが応答せず外部にも届かなければ 🔴、原因はルーター")
    func routerDown() {
        var input = healthy
        input.router = RouterInput(gatewayAddress: "192.168.1.1", statistics: ping([]))
        input.internet = [PingOutcome(target: google, statistics: ping([])), PingOutcome(target: cloudflare, statistics: ping([]))]
        input.dns = dns(routerDNS, ok: false) + dns(googleDNS, ok: false)
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.stage(.router)?.level == .error)
        #expect(report.menuBarLevel == .error)
        #expect(report.cause?.message.hasPrefix("ルーターから応答がありません") == true)
    }

    @Test("ゲートウェイが無ければ 🔴、ping を実行できなければ不明")
    func routerMissing() {
        #expect(DiagnosticsEvaluator.evaluateRouter(RouterInput(gatewayAddress: nil, statistics: nil), externalReachable: false).level == .error)
        #expect(DiagnosticsEvaluator.evaluateRouter(RouterInput(gatewayAddress: "192.168.1.1", statistics: nil), externalReachable: false).level == .unknown)
    }

    // MARK: - 3. 外部への接続

    @Test("外部 ping のしきい値（100ms）")
    func internetThreshold() {
        let slow = DiagnosticsEvaluator.evaluateInternet([PingOutcome(target: google, statistics: ping([100, 100, 100]))], publicDNSReachable: true)
        #expect(slow.level == .warning)
        let fast = DiagnosticsEvaluator.evaluateInternet([PingOutcome(target: google, statistics: ping([99, 99, 99]))], publicDNSReachable: true)
        #expect(fast.level == .ok)
    }

    @Test("ping も外部DNSも全滅なら 🔴（外に出られない）")
    func internetDown() {
        var input = healthy
        input.internet = [PingOutcome(target: google, statistics: ping([])), PingOutcome(target: cloudflare, statistics: ping([]))]
        input.dns = dns(routerDNS, ok: false) + dns(googleDNS, ok: false) + dns(cloudflareDNS, ok: false)
        input.web = nil
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.stage(.internet)?.level == .error)
        #expect(report.menuBarLevel == .error)
        #expect(report.cause?.message == "ルーターまでは届くが外に出られない → 回線かプロバイダーの障害の可能性")
    }

    @Test("ping が全滅でも外部DNSに届けば 🟡（pingの遮断）")
    func internetICMPBlocked() {
        var input = healthy
        input.internet = [PingOutcome(target: google, statistics: ping([])), PingOutcome(target: cloudflare, statistics: ping([]))]
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.stage(.internet)?.level == .warning)
        #expect(report.menuBarLevel == .warning)
        #expect(report.cause?.message.contains("pingが遮断されている可能性") == true)
    }

    @Test("ルーター配布のDNSだけが届いても「外部に届いた」とはみなさない")
    func routerDNSDoesNotCountAsExternal() {
        let stage = DiagnosticsEvaluator.evaluate(DiagnosticsInput(
            internet: [PingOutcome(target: google, statistics: ping([]))],
            dns: dns(routerDNS, ok: true) + dns(googleDNS, ok: false)
        )).stage(.internet)
        #expect(stage?.level == .error)
    }

    @Test("一部の宛先だけ届かなければ 🟡")
    func internetPartial() {
        let stage = DiagnosticsEvaluator.evaluateInternet(
            [PingOutcome(target: google, statistics: ping([])), PingOutcome(target: cloudflare, statistics: ping([5, 5, 5]))],
            publicDNSReachable: true
        )
        #expect(stage.level == .warning)
    }

    @Test("ping を実行できなければ不明（全体の判定に使わない）")
    func internetUnknown() {
        var input = healthy
        input.internet = [PingOutcome(target: google, statistics: nil)]
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.stage(.internet)?.level == .unknown)
        #expect(report.menuBarLevel == .ok)
    }

    // MARK: - 4. DNS

    @Test("ルーター配布のDNSだけが失敗したら回避方法を表示")
    func routerDNSOnlyFails() {
        let stage = DiagnosticsEvaluator.evaluateDNS(dns(routerDNS, ok: false) + dns(googleDNS, ok: true) + dns(cloudflareDNS, ok: true))
        #expect(stage.level == .warning)
        #expect(stage.message == "ルーターのDNSの不調 → DNSを 1.1.1.1 などに変えれば回避できます")
    }

    @Test("すべてのDNSが失敗したら 🔴")
    func allDNSFail() {
        let stage = DiagnosticsEvaluator.evaluateDNS(dns(routerDNS, ok: false) + dns(googleDNS, ok: false))
        #expect(stage.level == .error)
    }

    @Test("公開DNSの一部が失敗したら 🟡")
    func someDNSFail() {
        let stage = DiagnosticsEvaluator.evaluateDNS(dns(routerDNS, ok: true) + dns(googleDNS, ok: false) + dns(cloudflareDNS, ok: true))
        #expect(stage.level == .warning)
        #expect(stage.message == "一部のDNSで名前解決できません")
    }

    @Test("DNS の応答時間のしきい値（200ms）と、名前の一部だけ失敗")
    func dnsThresholdAndPartialNames() {
        #expect(DiagnosticsEvaluator.evaluateDNS(dns(googleDNS, ok: true, ms: 199)).level == .ok)
        #expect(DiagnosticsEvaluator.evaluateDNS(dns(googleDNS, ok: true, ms: 200)).level == .warning)
        let partial = [
            DNSOutcome(server: googleDNS, name: "google.com", result: .success(milliseconds: 10, addresses: ["192.0.2.1"])),
            DNSOutcome(server: googleDNS, name: "apple.com", result: .failure(reason: "タイムアウト")),
        ]
        let stage = DiagnosticsEvaluator.evaluateDNS(partial)
        #expect(stage.level == .warning)
        #expect(stage.items.count == 1)
    }

    @Test("DNS が 🔴 でも外部に接続できていればメニューバーは 🟡")
    func dnsErrorMenuBar() {
        var input = healthy
        input.dns = dns(routerDNS, ok: false) + dns(googleDNS, ok: false) + dns(cloudflareDNS, ok: false)
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.stage(.dns)?.level == .error)
        #expect(report.stage(.internet)?.level == .ok)
        #expect(report.menuBarLevel == .warning)
        #expect(report.cause?.level == .error)
    }

    // MARK: - 5. Web

    @Test("HTTPS のしきい値（1秒）と失敗")
    func web() {
        #expect(DiagnosticsEvaluator.evaluateWeb([HTTPSOutcome(site: siteA, result: .success(milliseconds: 999, statusCode: 200))]).level == .ok)
        #expect(DiagnosticsEvaluator.evaluateWeb([HTTPSOutcome(site: siteA, result: .success(milliseconds: 1000, statusCode: 200))]).level == .warning)
        let partial = DiagnosticsEvaluator.evaluateWeb([
            HTTPSOutcome(site: siteA, result: .failure(reason: "タイムアウト")),
            HTTPSOutcome(site: siteB, result: .success(milliseconds: 100, statusCode: 200)),
        ])
        #expect(partial.level == .warning)
        let all = DiagnosticsEvaluator.evaluateWeb([
            HTTPSOutcome(site: siteA, result: .failure(reason: "タイムアウト")),
            HTTPSOutcome(site: siteB, result: .failure(reason: "タイムアウト")),
        ])
        #expect(all.level == .error)
    }

    // MARK: - 原因の候補

    @Test("原因の候補は最初の 🔴、無ければ最初の 🟡")
    func causeOrder() {
        var input = healthy
        // 2. ルーターが 🟡（ロスあり）、4. DNS が 🔴
        input.router = RouterInput(gatewayAddress: "192.168.1.1", statistics: ping([50, 50], sent: 3))
        input.dns = dns(routerDNS, ok: false) + dns(googleDNS, ok: false) + dns(cloudflareDNS, ok: false)
        let report = DiagnosticsEvaluator.evaluate(input)
        #expect(report.cause?.level == .error)
        #expect(report.cause?.message.hasPrefix("どのDNSでも") == true)

        input.dns = healthy.dns
        let warningOnly = DiagnosticsEvaluator.evaluate(input)
        #expect(warningOnly.cause?.level == .warning)
        #expect(warningOnly.cause?.message.hasPrefix("ルーターまでの応答が遅い") == true)
    }

    @Test("StatusLevel.worst は unknown を無視する")
    func worst() {
        #expect(StatusLevel.worst(of: [.ok, .unknown, .warning]) == .warning)
        #expect(StatusLevel.worst(of: [.unknown, .unknown]) == .unknown)
        #expect(StatusLevel.worst(of: []) == .unknown)
    }
}

@Suite("障害チェックの判定（確認できないDNS）")
struct DiagnosticsEvaluatorUnavailableDNSTests {
    private let routerDNS = DNSServer(address: "192.168.1.1", label: "ルーター", kind: .router)
    private let googleDNS = DNSServer(address: "8.8.8.8", label: "Google", kind: .publicResolver)

    @Test("ローカルネットワークの許可が無いルーターDNSは不明とし、「ルーターのDNSの不調」にしない")
    func routerDNSUnavailable() {
        let outcomes = [
            DNSOutcome(server: routerDNS, name: "google.com", result: .unavailable(reason: "ローカルネットワークの許可が必要")),
            DNSOutcome(server: googleDNS, name: "google.com", result: .success(milliseconds: 10, addresses: ["192.0.2.1"])),
        ]
        let stage = DiagnosticsEvaluator.evaluateDNS(outcomes)
        #expect(stage.level == .ok)
        #expect(stage.items.first?.level == .unknown)
        #expect(stage.items.first?.detail == "ローカルネットワークの許可が必要")
    }

    @Test("確認できないDNSしか無ければ不明")
    func allUnavailable() {
        let stage = DiagnosticsEvaluator.evaluateDNS([
            DNSOutcome(server: routerDNS, name: "google.com", result: .unavailable(reason: "x")),
        ])
        #expect(stage.level == .unknown)
    }
}
