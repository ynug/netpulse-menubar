import AppKit
import Diagnostics
import NetPulseCore
import Observation
import ServiceManagement

/// アプリ全体の状態と、チェックの実行タイミングの管理
@MainActor
@Observable
final class AppModel {
    // MARK: - 状態

    private(set) var path: NetworkPathSnapshot?
    private(set) var localIPv4: String?
    private(set) var globalIPv4: String?
    private(set) var globalIPv6: String?

    /// 障害チェックタブに表示する結果（段階チェック1〜5。実行中は途中までの結果）
    private(set) var fullReport: DiagnosticsReport?
    /// メニューバーの丸の色（最後に終わったチェックの結果）
    private(set) var menuBarLevel: StatusLevel?
    /// 実行中のチェックの範囲（実行していなければ nil）
    private(set) var runningScope: DiagnosticsRunner.Scope?
    /// 最後に段階チェック1〜5が終わった時刻
    private(set) var lastFullCheck: Date?

    /// メニューバーの表示形式（UserDefaults に保存する）
    var displayMode: MenuBarDisplayMode = AppModel.loadDisplayMode() {
        didSet {
            guard !isDemo else { return }
            UserDefaults.standard.set(displayMode.rawValue, forKey: Self.displayModeKey)
        }
    }

    /// ログイン時に起動するか（状態はシステムから読む）
    private(set) var launchAtLogin = false

    /// Wi-Fi の情報（Wi-Fi でなければ nil）
    private(set) var wifi: WiFiDetails?
    /// VPN・プロキシ・MTU
    private(set) var connection: ConnectionDetails?
    /// traceroute の結果と実行中か
    private(set) var traceroute: TracerouteResult?
    private(set) var isTracerouteRunning = false

    var menuBarDisplay: MenuBarDisplay {
        menuBarDisplay(mode: displayMode)
    }

    func menuBarDisplay(mode: MenuBarDisplayMode) -> MenuBarDisplay {
        MenuBarDisplay.make(
            mode: mode,
            isConnected: path?.isConnected ?? false,
            status: menuBarLevel,
            globalIPv4: globalIPv4,
            globalIPv6: globalIPv6,
            localIP: localIPv4
        )
    }

    var isFullCheckRunning: Bool { runningScope == .full }

    // MARK: - タイミングの設定（docs/SPEC.md 4章「実行タイミングと範囲」）

    /// バックグラウンドのチェック間隔
    private static let backgroundInterval: Duration = .seconds(60)
    /// グローバルIPの確認間隔
    private static let globalIPInterval: Duration = .seconds(600)
    /// ポップアップを開いたとき、前回からこの時間以内なら再実行しない
    private static let fullCheckFreshness: TimeInterval = 30
    /// ネットワークの変化が落ち着くまで待つ時間（短時間に何度も通知が来るため）
    private static let networkChangeDebounce: Duration = .seconds(1)

    // MARK: - 内部

    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var checkTask: Task<Void, Never>?
    @ObservationIgnored private var networkChangeTask: Task<Void, Never>?
    @ObservationIgnored private var runID = 0
    @ObservationIgnored private var wakeObserver: (any NSObjectProtocol)?
    @ObservationIgnored private(set) var isDemo = false
    @ObservationIgnored private var tracerouteTask: Task<Void, Never>?

    /// 監視とタイマーを始める
    func start() {
        guard tasks.isEmpty, !isDemo else { return }
        refreshLaunchAtLogin()

        // ネットワークの変化
        tasks.append(Task { [weak self] in
            for await snapshot in NetworkPathObserver.updates() {
                self?.apply(snapshot)
            }
        })
        // バックグラウンドのチェック（段階チェック1〜4）
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.backgroundInterval)
                self?.requestBackgroundCheck()
            }
        })
        // グローバルIPの定期確認
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.globalIPInterval)
                self?.refreshGlobalIPs()
            }
        })
        // スリープ復帰
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshGlobalIPs()
                self?.requestFullCheck(force: true)
            }
        }
    }

    /// ポップアップを開くとき
    func popupWillOpen() {
        guard !isDemo else { return }
        refreshLaunchAtLogin()
        refreshDetails()
        requestFullCheck(force: false)
    }

    /// システム設定の Wi-Fi のページを開く（接続中のネットワークの詳細はそこから見る）
    func openWiFiSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension") else { return }
        NSWorkspace.shared.open(url)
    }

    /// traceroute を実行する（ボタンを押したときだけ）
    func runTraceroute() {
        guard !isDemo, !isTracerouteRunning else { return }
        isTracerouteRunning = true
        tracerouteTask = Task { [weak self] in
            let result = await TracerouteRunner.run()
            self?.traceroute = result
            self?.isTracerouteRunning = false
        }
    }

    /// Wi-Fi・VPN・プロキシ・MTU を読み直す（Mac 内で完結するのですぐ終わる）
    private func refreshDetails() {
        guard !isDemo else { return }
        wifi = path?.connectionType == .wifi ? ConnectionReader.wifi() : nil
        connection = path?.isConnected == true ? ConnectionReader.connection(interfaceName: path?.primaryInterfaceName) : nil
    }

    // MARK: - 設定（⚙︎ メニュー）

    private static let displayModeKey = "menuBarDisplayMode"

    private static func loadDisplayMode() -> MenuBarDisplayMode {
        UserDefaults.standard.string(forKey: displayModeKey).flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .defaultMode
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !isDemo else { return }
        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            // 登録に失敗した場合は、システム設定のログイン項目を開いてユーザーに任せる
            SMAppService.openSystemSettingsLoginItems()
        }
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
        refreshLaunchAtLogin()
    }

    private func refreshLaunchAtLogin() {
        guard !isDemo else { return }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// 段階チェック1〜5を実行する
    /// - Parameter force: false なら、前回から30秒以内は実行しない
    func requestFullCheck(force: Bool) {
        guard !isDemo else { return }
        if !force, let lastFullCheck, Date().timeIntervalSince(lastFullCheck) < Self.fullCheckFreshness {
            return
        }
        if runningScope == .full { return }
        refreshGlobalIPs()
        refreshDetails()
        startCheck(.full)
    }

    // MARK: - 実行

    private func requestBackgroundCheck() {
        // 何か実行中なら、その結果でメニューバーが更新されるので待たない
        guard !isDemo, runningScope == nil else { return }
        startCheck(.background)
    }

    private func apply(_ snapshot: NetworkPathSnapshot) {
        let changed = snapshot != path
        path = snapshot
        localIPv4 = LocalIPSelector.primaryIPv4(
            from: InterfaceAddressReader.read(),
            preferredInterface: snapshot.primaryInterfaceName
        )
        guard changed else { return }

        if !snapshot.isConnected {
            globalIPv4 = nil
            globalIPv6 = nil
        }
        // 変化が落ち着いてから、グローバルIPと段階チェックを実行する
        networkChangeTask?.cancel()
        networkChangeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.networkChangeDebounce)
            guard !Task.isCancelled, let self else { return }
            self.refreshGlobalIPs()
            self.refreshDetails()
            // ネットワークが変わったら、前の traceroute の結果は意味がないので消す
            self.tracerouteTask?.cancel()
            self.traceroute = nil
            self.isTracerouteRunning = false
            self.checkTask?.cancel()
            self.runningScope = nil
            self.startCheck(.full)
        }
    }

    private func startCheck(_ scope: DiagnosticsRunner.Scope) {
        guard let path else { return }
        checkTask?.cancel()
        runID += 1
        let id = runID
        runningScope = scope
        if scope == .full {
            fullReport = nil
        }

        checkTask = Task { [weak self] in
            let input = await DiagnosticsRunner.run(scope: scope, path: path) { [weak self] partial in
                await self?.applyProgress(partial, scope: scope, runID: id)
            }
            self?.finishCheck(input, scope: scope, runID: id)
        }
    }

    private func applyProgress(_ partial: DiagnosticsInput, scope: DiagnosticsRunner.Scope, runID id: Int) {
        guard id == runID, scope == .full else { return }
        fullReport = DiagnosticsEvaluator.evaluate(partial)
    }

    private func finishCheck(_ input: DiagnosticsInput, scope: DiagnosticsRunner.Scope, runID id: Int) {
        guard id == runID else { return }
        let report = DiagnosticsEvaluator.evaluate(input)
        menuBarLevel = report.menuBarLevel
        if scope == .full {
            fullReport = report
            lastFullCheck = Date()
        }
        runningScope = nil
    }

    private func refreshGlobalIPs() {
        guard !isDemo, path?.isConnected == true else { return }
        Task { [weak self] in
            let ips = await DiagnosticsRunner.fetchGlobalIPs()
            self?.globalIPv4 = ips.ipv4
            self?.globalIPv6 = ips.ipv6
        }
    }
}

#if DEBUG
// MARK: - デモモード（スクリーンショット用のダミーの値。Debug ビルドのみ）

extension AppModel {
    func applyDemo() {
        isDemo = true
        path = NetworkPathSnapshot(isConnected: true, primaryInterfaceName: "en0", connectionType: .wifi)
        localIPv4 = DemoData.localIPv4
        globalIPv4 = DemoData.globalIPv4
        globalIPv6 = DemoData.globalIPv6
        let report = DiagnosticsEvaluator.evaluate(DemoData.diagnosticsInput)
        fullReport = report
        menuBarLevel = report.menuBarLevel
        lastFullCheck = DemoData.checkedAt
        wifi = DemoData.wifi
        connection = DemoData.connection
        traceroute = DemoData.traceroute
    }
}
#endif
