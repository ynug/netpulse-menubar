import Foundation

/// 測定した値から 🟢 / 🟡 / 🔴 と「原因の候補」を決める（docs/SPEC.md 4章）
public enum DiagnosticsEvaluator {
    public static func evaluate(_ input: DiagnosticsInput) -> DiagnosticsReport {
        let reachable = externalReachability(input)
        var stages: [StageResult] = []
        if let local = input.local { stages.append(evaluateMac(local)) }
        if let router = input.router {
            stages.append(evaluateRouter(router, externalReachable: reachable.any, fastestExternalMs: fastestExternalMs(input)))
        }
        if let internet = input.internet { stages.append(evaluateInternet(internet, publicDNSReachable: reachable.publicDNS)) }
        if let dns = input.dns { stages.append(evaluateDNS(dns)) }
        if let web = input.web { stages.append(evaluateWeb(web, captivePortal: input.captivePortal)) }
        let quality = input.quality.map(evaluateQuality)
        return DiagnosticsReport(
            stages: stages,
            quality: quality,
            cause: cause(of: stages, quality: quality ?? []),
            menuBarLevel: menuBarLevel(of: stages)
        )
    }

    // MARK: - 外部への到達性

    private struct Reachability {
        /// 外部IPへの ping が1つでも届いた
        var ping = false
        /// 公開DNSで1つでも名前解決できた
        var publicDNS = false
        var any: Bool { ping || publicDNS }
    }

    /// 外部 ping の中で最も速い応答時間（中央値、ms）
    private static func fastestExternalMs(_ input: DiagnosticsInput) -> Double? {
        input.internet?.compactMap { $0.statistics?.medianMs }.min()
    }

    private static func externalReachability(_ input: DiagnosticsInput) -> Reachability {
        var result = Reachability()
        result.ping = input.internet?.contains { ($0.statistics?.received ?? 0) > 0 } ?? false
        result.publicDNS = input.dns?.contains {
            if $0.server.kind == .publicResolver, case .success = $0.result { return true }
            return false
        } ?? false
        return result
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

    /// - Parameter fastestExternalMs: 外部 ping の最も速い応答時間（中央値）。ルーターより速ければ、ルーターの遅さは問題にしない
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

    // MARK: - 3. 外部への接続

    static func evaluateInternet(_ outcomes: [PingOutcome], publicDNSReachable: Bool) -> StageResult {
        let items = outcomes.map { outcome -> CheckItem in
            let id = "internet.\(outcome.target.address)"
            let title = "\(outcome.target.address)（\(outcome.target.label)）"
            guard let stats = outcome.statistics else {
                return CheckItem(id: id, title: title, detail: "pingを実行できません", level: .unknown)
            }
            if stats.received == 0 {
                return CheckItem(id: id, title: title, detail: "応答なし", level: .error)
            }
            return CheckItem(id: id, title: title, detail: Format.ping(stats), level: pingLevel(stats, warningMs: Thresholds.externalWarningMs))
        }

        let known = items.filter { $0.level != .unknown }
        guard !known.isEmpty else {
            return StageResult(stage: .internet, level: .unknown, items: items, message: nil)
        }
        if known.allSatisfy({ $0.level == .error }) {
            // ping が全滅でも、外部のDNSに届いていれば ping が遮断されているだけとみなす
            if publicDNSReachable {
                return StageResult(
                    stage: .internet, level: .warning, items: items,
                    message: "外部へのpingが届きません。pingが遮断されている可能性があります（外部のDNSには届いています）"
                )
            }
            return StageResult(
                stage: .internet, level: .error, items: items,
                message: "ルーターまでは届くが外に出られない → 回線かプロバイダーの障害の可能性"
            )
        }
        if known.contains(where: { $0.level == .error }) {
            return StageResult(stage: .internet, level: .warning, items: items, message: "一部の宛先にpingが届きません")
        }
        let level = StatusLevel.worst(of: known.map(\.level))
        return StageResult(
            stage: .internet, level: level, items: items,
            message: level == .warning ? "外部への応答が遅いか、パケットロスがあります" : nil
        )
    }

    // MARK: - 4. DNS

    static func evaluateDNS(_ outcomes: [DNSOutcome]) -> StageResult {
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
        if known.allSatisfy({ $0.level == .error }) {
            return StageResult(
                stage: .dns, level: .error, items: items,
                message: "どのDNSでも名前解決できません → DNSの通信が遮断されているか、外部に接続できていない可能性"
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

    // MARK: - 5. Web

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
            items.append(CheckItem(id: "web.captive", title: captiveTitle, detail: "ログイン画面で止まっています", level: .error))
            // ログイン画面が原因なら、それを最優先で伝える
            return StageResult(
                stage: .web, level: .error, items: items,
                message: "ホテルなどのログイン画面で止まっています → ブラウザで任意のWebページを開き、ログインしてください"
            )
        case .notDetected?:
            items.append(CheckItem(id: "web.captive", title: captiveTitle, detail: "なし", level: .ok))
        case let .unavailable(reason)?:
            items.append(CheckItem(id: "web.captive", title: captiveTitle, detail: reason, level: .unknown))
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

    /// 原因の候補：最初の 🔴 の段階、無ければ最初の 🟡 の段階、
    /// 段階チェックに問題が無ければパケットロス（20回の ping）
    static func cause(of stages: [StageResult], quality: [CheckItem] = []) -> DiagnosticsReport.Cause? {
        guard !stages.isEmpty else { return nil }
        let sorted = stages.sorted { $0.stage < $1.stage }
        for level in [StatusLevel.error, .warning] {
            if let stage = sorted.first(where: { $0.level == level }), let message = stage.message {
                return .init(level: level, message: message)
            }
        }
        if let lossy = quality.first(where: { $0.level == .warning || $0.level == .error }) {
            return .init(
                level: .warning,
                message: "\(lossy.title)へのパケットロスがあります → Wi-Fiの電波や回線が不安定な可能性"
            )
        }
        return .init(level: .ok, message: "問題は見つかりませんでした")
    }

    /// メニューバーの丸：外部につながらない（Mac か外部への接続が 🔴）なら 🔴、何か異常があれば 🟡
    static func menuBarLevel(of stages: [StageResult]) -> StatusLevel {
        let blocking: Set<DiagnosticStage> = [.mac, .internet]
        if stages.contains(where: { blocking.contains($0.stage) && $0.level == .error }) {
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
