import NetPulseCore

/// 段階チェックを手前から順に実行する
public enum DiagnosticsRunner {
    public enum Scope: Sendable {
        /// バックグラウンド（60秒ごと）：段階チェック1〜4
        case background
        /// ポップアップを開いたとき・再チェック：段階チェック1〜5、キャプティブポータル、パケットロス・ジッター（20回の ping）
        case full
    }

    /// 各段階で送る ping の回数
    static let pingCount = 3

    /// 段階チェックを実行する
    /// - Parameter progress: 段階が終わるたびに、それまでの結果を渡す（画面を順に更新するため）
    /// - Returns: すべての結果
    public static func run(
        scope: Scope,
        path: NetworkPathSnapshot,
        progress: @Sendable (DiagnosticsInput) async -> Void
    ) async -> DiagnosticsInput {
        var input = DiagnosticsInput()

        // 1. 自分のMac
        let interface = path.primaryInterfaceName
        let addresses = InterfaceAddressReader.read()
        let hasRoutableIPv6 = addresses.contains {
            $0.interfaceName == interface && $0.family == .ipv6 && $0.isUp && !$0.address.lowercased().hasPrefix("fe80")
        }
        input.local = LocalInput(
            isConnected: path.isConnected,
            interfaceName: interface,
            ipv4: LocalIPSelector.primaryIPv4(from: addresses, preferredInterface: interface),
            hasRoutableIPv6: hasRoutableIPv6
        )
        await progress(input)
        // 接続していなければ、これ以上は確認しない
        guard path.isConnected, let interface, !Task.isCancelled else { return input }

        // 2. ルーター
        let config = NetworkConfigReader.read(interfaceName: interface)
        var gatewayStatistics: PingStatistics?
        if let router = config.router {
            gatewayStatistics = await Pinger.ping(router, count: pingCount)
        }
        input.router = RouterInput(gatewayAddress: config.router, statistics: gatewayStatistics)
        await progress(input)
        guard !Task.isCancelled else { return input }

        // パケットロス・ジッター（20回の ping、約4秒）は、段階チェックと並行して計測する
        let qualityTask: Task<[PingOutcome], Never>? = scope == .full ? Task {
            var targets = [CheckTargets.qualityExternalTarget]
            if let router = config.router {
                targets.insert(PingTarget(address: router, label: "ゲートウェイ"), at: 0)
            }
            return await pingAll(targets, count: CheckTargets.qualityPingCount)
        } : nil
        defer { qualityTask?.cancel() }

        // 3. 外部への接続 と 4. DNS は互いに独立しているので同時に行う（判定は両方の結果を使う）
        let dnsServers = config.dhcpDNSServers.map { DNSServer(address: $0, label: "ルーター", kind: .router) }
            + CheckTargets.publicDNSServers
        async let pings = pingAll(CheckTargets.pingTargets, count: pingCount)
        async let dns = queryAll(servers: dnsServers, names: CheckTargets.dnsQueryNames)
        input.internet = await pings
        input.dns = await dns
        await progress(input)
        guard scope == .full, !Task.isCancelled else { return input }

        // 5. Web（HTTPS とキャプティブポータル）
        async let web = probeAll(CheckTargets.httpsSites)
        async let captive = HTTPClient.captivePortal()
        input.web = await web
        input.captivePortal = await captive
        await progress(input)

        if let qualityTask {
            input.quality = await qualityTask.value
            await progress(input)
        }
        return input
    }

    /// グローバルIPv4 / IPv6 を同時に取得する
    public static func fetchGlobalIPs() async -> (ipv4: String?, ipv6: String?) {
        async let ipv4 = HTTPClient.globalIP(from: CheckTargets.globalIPv4TraceURL)
        async let ipv6 = HTTPClient.globalIP(from: CheckTargets.globalIPv6TraceURL)
        return await (ipv4, ipv6)
    }

    // MARK: - 並列実行（結果は入力の順に並べる）

    private static func pingAll(_ targets: [PingTarget], count: Int) async -> [PingOutcome] {
        await withTaskGroup(of: (Int, PingOutcome).self) { group in
            for (index, target) in targets.enumerated() {
                group.addTask {
                    (index, PingOutcome(target: target, statistics: await Pinger.ping(target.address, count: count)))
                }
            }
            return await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func queryAll(servers: [DNSServer], names: [String]) async -> [DNSOutcome] {
        let pairs = servers.flatMap { server in names.map { (server, $0) } }
        return await withTaskGroup(of: (Int, DNSOutcome).self) { group in
            for (index, pair) in pairs.enumerated() {
                group.addTask {
                    let result = await DNSClient.query(server: pair.0.address, name: pair.1)
                    return (index, DNSOutcome(server: pair.0, name: pair.1, result: result))
                }
            }
            return await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func probeAll(_ sites: [HTTPSSite]) async -> [HTTPSOutcome] {
        await withTaskGroup(of: (Int, HTTPSOutcome).self) { group in
            for (index, site) in sites.enumerated() {
                group.addTask { (index, await HTTPClient.probe(site)) }
            }
            return await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}
