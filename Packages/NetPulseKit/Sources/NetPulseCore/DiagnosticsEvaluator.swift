import Foundation

/// 測定した値から 🟢 / 🟡 / 🔴 と「原因の候補」を決める（docs/SPEC.md 4章）
public enum DiagnosticsEvaluator {
    public static func evaluate(_ input: DiagnosticsInput) -> DiagnosticsReport {
        let webReachable = webReachability(input.web)
        let externalReachable = publicDNSReachable(input.dns) || webReachable == true
        var stages: [StageResult] = []
        if let local = input.local { stages.append(evaluateMac(local)) }
        if let router = input.router {
            stages.append(evaluateRouter(router, externalReachable: externalReachable, fastestExternalMs: fastestPublicDNSMs(input.dns)))
        }
        if let dns = input.dns { stages.append(evaluateDNS(dns, webReachable: webReachable)) }
        if let web = input.web { stages.append(evaluateWeb(web, captivePortal: input.captivePortal)) }
        let quality = input.quality.map(evaluateQuality)
        // 外部に出られない：公開DNSがすべて失敗し、HTTPS でも接続できない（確認していない場合も含む）
        let externalUnreachable = publicDNSAllFailed(input.dns ?? []) && webReachable != true
        return DiagnosticsReport(
            stages: stages,
            quality: quality,
            cause: cause(of: stages, quality: quality ?? []),
            menuBarLevel: menuBarLevel(of: stages, externalUnreachable: externalUnreachable)
        )
    }

    // MARK: - 外部への到達性（公開DNSと HTTPS で判断する。外部への ping は行わない）

    /// 公開DNSで1つでも名前解決できたか
    private static func publicDNSReachable(_ outcomes: [DNSOutcome]?) -> Bool {
        outcomes?.contains {
            if $0.server.kind == .publicResolver, case .success = $0.result { return true }
            return false
        } ?? false
    }

    /// 公開DNSがすべて失敗したか（成功が1つも無く、失敗が1つ以上ある。確認できないものは数えない）
    /// バックグラウンドのチェックでは、これが true のときだけ HTTPS で外部に出られるかを確認する
    public static func publicDNSAllFailed(_ outcomes: [DNSOutcome]) -> Bool {
        let results = outcomes.filter { $0.server.kind == .publicResolver }.map(\.result)
        let hasSuccess = results.contains { if case .success = $0 { return true }; return false }
        let hasFailure = results.contains { if case .failure = $0 { return true }; return false }
        return hasFailure && !hasSuccess
    }

    /// HTTPS で1つでも接続できたか（確認していなければ nil）
    private static func webReachability(_ outcomes: [HTTPSOutcome]?) -> Bool? {
        guard let outcomes, !outcomes.isEmpty else { return nil }
        return outcomes.contains { if case .success = $0.result { return true }; return false }
    }

    /// 公開DNSの最も速い応答時間（ms）。ルーターの応答時間と比べるために使う
    private static func fastestPublicDNSMs(_ outcomes: [DNSOutcome]?) -> Double? {
        outcomes?.compactMap { outcome -> Double? in
            guard outcome.server.kind == .publicResolver, case let .success(ms, _) = outcome.result else { return nil }
            return ms
        }.min()
    }

    // MARK: - 1. 自分のMac

    static func evaluateMac(_ local: LocalInput) -> StageResult {
        let title = "インターフェース"
        guard local.isConnected, let interface = local.interfaceName else {
            return StageResult(
                stage: .mac, level: .error,
                items: [CheckItem(id: "mac.interface", title: title, detail: "接続していません", level: .error)],
                message: "ネットワークに接続していません → Wi-Fi・ケーブルの接続を確認してください"
            )
        }
        if let ipv4 = local.ipv4, LocalIPSelector.isLinkLocalIPv4(ipv4) {
            return StageResult(
                stage: .mac, level: .error,
                items: [CheckItem(id: "mac.interface", title: title, detail: "\(interface)  \(ipv4)（DHCPの失敗）", level: .error)],
                message: "DHCPでIPアドレスを取得できていません → Wi-Fiの再接続やルーターの再起動を試してください"
            )
        }
        guard local.ipv4 != nil || local.hasRoutableIPv6 else {
            return StageResult(
                stage: .mac, level: .error,
                items: [CheckItem(id: "mac.interface", title: title, detail: "\(interface)  IPアドレスなし", level: .error)],
                message: "IPアドレスを取得できていません → Wi-Fiの再接続やルーターの再起動を試してください"
            )
        }
        return StageResult(
            stage: .mac, level: .ok,
            items: [CheckItem(id: "mac.interface", title: title, detail: "\(interface)  \(local.ipv4 ?? "IPv6のみ")", level: .ok)],
            message: nil
        )
    }

    // MARK: - 2. ルーター

    /// - Parameter externalReachable: 公開DNSまたは HTTPS で外部に届いたか
    /// - Parameter fastestExternalMs: 公開DNSの最も速い応答時間。ルーターより速ければ、ルーターの遅さは問題にしない
    static func evaluateRouter(_ router: RouterInput, externalReachable: Bool, fastestExternalMs: Double? = nil) -> StageResult {
        guard let gateway = router.gatewayAddress else {
            return StageResult(
                stage: .router, level: .error,
                items: [CheckItem(id: "router.gateway", title: "ゲートウェイ", detail: "見つかりません", level: .error)],
                message: "ルーター（デフォルトゲートウェイ）が見つかりません → ルーターとの接続を確認してください"
            )
        }
        let title = "ゲートウェイ \(gateway)"
        guard let stats = router.statistics else {
            return StageResult(
                stage: .router, level: .unknown,
                items: [CheckItem(id: "router.gateway", title: title, detail: "pingを実行できません", level: .unknown)],
                message: nil
            )
        }
        if stats.received == 0 {
            // ルーターが ping に応答しない設定でも、外部に届いていれば 🟡 にとどめる
            if externalReachable {
                return StageResult(
                    stage: .router, level: .warning,
                    items: [CheckItem(id: "router.gateway", title: title, detail: "pingに応答しません", level: .warning)],
                    message: "ルーターがpingに応答しません（外部には接続できているため、pingに応答しない設定の可能性）"
                )
            }
            return StageResult(
                stage: .router, level: .error,
                items: [CheckItem(id: "router.gateway", title: title, detail: "応答なし", level: .error)],
                message: "ルーターから応答がありません → ルーターの電源やWi-Fiの接続を確認してください"
            )
        }
        if stats.lossRate < Thresholds.packetLossWarning, let median = stats.medianMs,
           median >= Thresholds.gatewayWarningMs, let external = fastestExternalMs, external < median {
            // 外部への通信もこのルーターを通るので、外部のほうが速いなら通信自体は遅くない
            return StageResult(
                stage: .router, level: .ok,
                items: [CheckItem(
                    id: "router.gateway", title: title, detail: Format.ping(stats), level: .ok,
                    note: "外部より遅いのは、ルーターがpingへの応答を後回しにしているためと考えられます（通信への影響はありません）"
                )],
                message: nil
            )
        }
        let level = pingLevel(stats, warningMs: Thresholds.gatewayWarningMs, useMedian: true)
        return StageResult(
            stage: .router, level: level,
            items: [CheckItem(id: "router.gateway", title: title, detail: Format.ping(stats), level: level)],
            message: level == .warning ? "ルーターまでの応答が遅いか、パケットロスがあります → Wi-Fiの電波状況を確認してください" : nil
        )
    }

    // MARK: - 3. DNS

    /// - Parameter webReachable: HTTPS で1つでも接続できたか（確認していなければ nil）。
    ///   公開DNSがすべて失敗したときに、DNSの遮断か、外に出られないのかを分けるために使う
    static func evaluateDNS(_ outcomes: [DNSOutcome], webReachable: Bool? = nil) -> StageResult {
        // サーバーごとにまとめる（並び順は入力の順）
        var servers: [DNSServer] = []
        for outcome in outcomes where !servers.contains(outcome.server) {
            servers.append(outcome.server)
        }

        var serverLevels: [DNSServer: StatusLevel] = [:]
        let items = servers.map { server -> CheckItem in
            let results = outcomes.filter { $0.server == server }.map(\.result)
            var times: [Double] = []
            var failures: [String] = []
            var unavailable: [String] = []
            for result in results {
                switch result {
                case let .success(ms, _): times.append(ms)
                case let .failure(reason): failures.append(reason)
                case let .unavailable(reason): unavailable.append(reason)
                }
            }
            let level: StatusLevel
            let detail: String
            if times.isEmpty, failures.isEmpty {
                level = .unknown
                detail = unavailable.first ?? "確認できません"
            } else if times.isEmpty {
                level = .error
                detail = "失敗（\(failures.first ?? "不明")）"
            } else {
                let average = times.reduce(0, +) / Double(times.count)
                if !failures.isEmpty {
                    level = .warning
                    detail = "\(Format.milliseconds(average))・一部失敗"
                } else {
                    level = average >= Thresholds.dnsWarningMs ? .warning : .ok
                    detail = Format.milliseconds(average)
                }
            }
            serverLevels[server] = level
            let label = server.kind == .router ? "ルーター配布" : server.label
            return CheckItem(id: "dns.\(server.address)", title: "\(server.address)（\(label)）", detail: detail, level: level)
        }

        let known = items.filter { $0.level != .unknown }
        guard !known.isEmpty else {
            return StageResult(stage: .dns, level: .unknown, items: items, message: nil)
        }
        let routerAnyFailed = servers.contains { $0.kind == .router && serverLevels[$0] == .error }
        if publicDNSAllFailed(outcomes), webReachable == true, !routerAnyFailed {
            // 社内のDNSしか使わせないネットワークなど。公開DNSには届かないが、外には出られている
            return StageResult(
                stage: .dns, level: .warning, items: items,
                message: "外部のDNS（8.8.8.8・1.1.1.1）への通信が遮断されている可能性があります（Webには接続できています）"
            )
        }
        if known.allSatisfy({ $0.level == .error }) {
            return StageResult(
                stage: .dns, level: .error, items: items,
                message: "どのDNSでも名前解決できません → DNSの通信が遮断されているか、外部に接続できていない可能性"
            )
        }
        if publicDNSAllFailed(outcomes), webReachable != true {
            // ルーター配布のDNSは使えるが、公開DNSにも HTTPS にも届かない
            return StageResult(
                stage: .dns, level: .error, items: items,
                message: "ルーターまでは届くが外に出られない → 回線かプロバイダーの障害の可能性"
            )
        }
        let routerServers = servers.filter { $0.kind == .router && serverLevels[$0] != .unknown }
        let publicServers = servers.filter { $0.kind == .publicResolver }
        let routerAllFailed = !routerServers.isEmpty && routerServers.allSatisfy { serverLevels[$0] == .error }
        let publicAnyOK = publicServers.contains { serverLevels[$0] != .error }
        if routerAllFailed, publicAnyOK {
            return StageResult(
                stage: .dns, level: .warning, items: items,
                message: "ルーターのDNSの不調 → DNSを 1.1.1.1 などに変えれば回避できます"
            )
        }
        if known.contains(where: { $0.level == .error }) {
            return StageResult(stage: .dns, level: .warning, items: items, message: "一部のDNSで名前解決できません")
        }
        let level = StatusLevel.worst(of: known.map(\.level))
        return StageResult(
            stage: .dns, level: level, items: items,
            message: level == .warning ? "DNSの応答が遅いか、一部の名前を解決できません" : nil
        )
    }

    // MARK: - 4. Web

    /// キャプティブポータルの行の ID（原因の候補で最優先にするため）
    static let captivePortalItemID = "web.captive"

    static func evaluateWeb(_ outcomes: [HTTPSOutcome], captivePortal: CaptivePortalResult? = nil) -> StageResult {
        var items = outcomes.map { outcome -> CheckItem in
            let id = "web.\(outcome.site.host)"
            let title = "\(outcome.site.host)（\(outcome.site.label)）"
            switch outcome.result {
            case let .success(ms, _):
                let level: StatusLevel = ms >= Thresholds.httpsWarningMs ? .warning : .ok
                return CheckItem(id: id, title: title, detail: Format.milliseconds(ms), level: level)
            case let .failure(reason):
                return CheckItem(id: id, title: title, detail: "失敗（\(reason)）", level: .error)
            }
        }
        let captiveTitle = "ログイン画面（キャプティブポータル）"
        switch captivePortal {
        case .detected?:
            items.append(CheckItem(id: captivePortalItemID, title: captiveTitle, detail: "ログイン画面で止まっています", level: .error))
            // ログイン画面が原因なら、それを最優先で伝える
            return StageResult(
                stage: .web, level: .error, items: items,
                message: "ホテルなどのログイン画面で止まっています → ブラウザで任意のWebページを開き、ログインしてください"
            )
        case .notDetected?:
            items.append(CheckItem(id: captivePortalItemID, title: captiveTitle, detail: "なし", level: .ok))
        case let .unavailable(reason)?:
            items.append(CheckItem(id: captivePortalItemID, title: captiveTitle, detail: reason, level: .unknown))
        case nil:
            break
        }

        let known = items.filter { $0.level != .unknown }
        guard !known.isEmpty else {
            return StageResult(stage: .web, level: .unknown, items: items, message: nil)
        }
        if known.allSatisfy({ $0.level == .error }) {
            return StageResult(
                stage: .web, level: .error, items: items,
                message: "Webサイトに接続できません → プロキシ・ファイアウォール・MTUの設定、またはホテルなどのログイン画面の可能性"
            )
        }
        if known.contains(where: { $0.level == .error }) {
            return StageResult(stage: .web, level: .warning, items: items, message: "一部のWebサイトに接続できません")
        }
        let level = StatusLevel.worst(of: known.map(\.level))
        return StageResult(
            stage: .web, level: level, items: items,
            message: level == .warning ? "Webサイトの応答が遅くなっています" : nil
        )
    }

    // MARK: - パケットロス・ジッター（20回の ping）

    /// 判定はパケットロスだけで行う（応答時間は段階チェックで判定済み）
    static func evaluateQuality(_ outcomes: [PingOutcome]) -> [CheckItem] {
        outcomes.map { outcome in
            let id = "quality.\(outcome.target.address)"
            let title = "\(outcome.target.address)（\(outcome.target.label)）"
            guard let stats = outcome.statistics else {
                return CheckItem(id: id, title: title, detail: "pingを実行できません", level: .unknown)
            }
            if stats.received == 0 {
                return CheckItem(id: id, title: title, detail: "応答なし", level: .error)
            }
            let jitter = stats.jitterMs.map(Format.milliseconds) ?? "—"
            let detail = "\(stats.averageMs.map(Format.milliseconds) ?? "—")・ジッター \(jitter)・ロス \(Format.percent(stats.lossRate))"
            let level: StatusLevel = stats.lossRate >= Thresholds.packetLossWarning ? .warning : .ok
            return CheckItem(id: id, title: title, detail: detail, level: level)
        }
    }

    // MARK: - まとめ

    /// 原因の候補：キャプティブポータルを検出していれば最優先、次に最初の 🔴 の段階、無ければ最初の 🟡 の段階、
    /// 段階チェックに問題が無ければパケットロス（20回の ping）
    static func cause(of stages: [StageResult], quality: [CheckItem] = []) -> DiagnosticsReport.Cause? {
        guard !stages.isEmpty else { return nil }
        if let web = stages.first(where: { $0.stage == .web }),
           web.items.contains(where: { $0.id == captivePortalItemID && $0.level == .error }),
           let message = web.message {
            return .init(level: .error, message: message)
        }
        let sorted = stages.sorted { $0.stage < $1.stage }
        for level in [StatusLevel.error, .warning] {
            if let stage = sorted.first(where: { $0.level == level }), let message = stage.message {
                return .init(level: level, message: message)
            }
        }
        if let lossy = quality.first(where: { $0.level == .warning || $0.level == .error }) {
            return .init(
                level: .warning,
                message: "\(lossy.title)へのパケットロスがあります → Wi-Fiの電波やLANの接続が不安定な可能性"
            )
        }
        return .init(level: .ok, message: "問題は見つかりませんでした")
    }

    /// メニューバーの丸：外部につながらない（Mac が 🔴、または外部に出られない）なら 🔴、何か異常があれば 🟡
    /// - Parameter externalUnreachable: 公開DNSがすべて失敗し、HTTPS でも接続できない
    static func menuBarLevel(of stages: [StageResult], externalUnreachable: Bool = false) -> StatusLevel {
        if externalUnreachable || stages.contains(where: { $0.stage == .mac && $0.level == .error }) {
            return .error
        }
        let worst = StatusLevel.worst(of: stages.map(\.level))
        return worst == .error ? .warning : worst
    }

    /// - Parameter useMedian: 応答時間を中央値で判定する（false なら平均）
    private static func pingLevel(_ stats: PingStatistics, warningMs: Double, useMedian: Bool = false) -> StatusLevel {
        if stats.received == 0 { return .error }
        if stats.lossRate >= Thresholds.packetLossWarning { return .warning }
        if let time = useMedian ? stats.medianMs : stats.averageMs, time >= warningMs { return .warning }
        return .ok
    }
}

/// 表示用の数値の書式
public enum Format {
    public static func milliseconds(_ value: Double) -> String {
        value < 10 ? String(format: "%.1f ms", value) : String(format: "%.0f ms", value)
    }

    public static func percent(_ rate: Double) -> String {
        String(format: "%.0f%%", rate * 100)
    }

    public static func ping(_ stats: PingStatistics) -> String {
        let time = stats.averageMs.map(milliseconds) ?? "—"
        return "\(time)・ロス \(percent(stats.lossRate))"
    }
}
