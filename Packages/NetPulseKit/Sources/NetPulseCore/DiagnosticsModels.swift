import Foundation

/// 段階チェックの段階（この順で確認する）
public enum DiagnosticStage: Int, CaseIterable, Comparable, Sendable {
    case mac = 1
    case router
    case internet
    case dns
    case web

    public var title: String {
        switch self {
        case .mac: "自分のMac"
        case .router: "ルーター"
        case .internet: "外部への接続"
        case .dns: "DNS"
        case .web: "Web（HTTPS）"
        }
    }

    public static func < (lhs: DiagnosticStage, rhs: DiagnosticStage) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - 入力（測定した生の値）

/// 段階チェックの入力。nil の段階は未実行（バックグラウンドのチェックでは web が nil）
public struct DiagnosticsInput: Equatable, Sendable {
    public var local: LocalInput?
    public var router: RouterInput?
    public var internet: [PingOutcome]?
    public var dns: [DNSOutcome]?
    public var web: [HTTPSOutcome]?
    /// キャプティブポータルの検出（Web の段階で判定する）
    public var captivePortal: CaptivePortalResult?
    /// パケットロス・ジッター（20回の ping）
    public var quality: [PingOutcome]?

    public init(
        local: LocalInput? = nil,
        router: RouterInput? = nil,
        internet: [PingOutcome]? = nil,
        dns: [DNSOutcome]? = nil,
        web: [HTTPSOutcome]? = nil,
        captivePortal: CaptivePortalResult? = nil,
        quality: [PingOutcome]? = nil
    ) {
        self.local = local
        self.router = router
        self.internet = internet
        self.dns = dns
        self.web = web
        self.captivePortal = captivePortal
        self.quality = quality
    }
}

/// 1. 自分のMac
public struct LocalInput: Equatable, Sendable {
    public let isConnected: Bool
    public let interfaceName: String?
    public let ipv4: String?
    /// リンクローカル以外の IPv6 アドレスがあるか
    public let hasRoutableIPv6: Bool

    public init(isConnected: Bool, interfaceName: String?, ipv4: String?, hasRoutableIPv6: Bool) {
        self.isConnected = isConnected
        self.interfaceName = interfaceName
        self.ipv4 = ipv4
        self.hasRoutableIPv6 = hasRoutableIPv6
    }
}

/// 2. ルーター
public struct RouterInput: Equatable, Sendable {
    /// デフォルトゲートウェイ（見つからなければ nil）
    public let gatewayAddress: String?
    /// ping の結果（ping を実行できなかった場合は nil）
    public let statistics: PingStatistics?

    public init(gatewayAddress: String?, statistics: PingStatistics?) {
        self.gatewayAddress = gatewayAddress
        self.statistics = statistics
    }
}

/// 3. 外部IPへの ping 1宛先分
public struct PingOutcome: Equatable, Sendable {
    public let target: PingTarget
    /// ping の結果（ping を実行できなかった場合は nil）
    public let statistics: PingStatistics?

    public init(target: PingTarget, statistics: PingStatistics?) {
        self.target = target
        self.statistics = statistics
    }
}

/// 4. DNS の問い合わせ1件分
public struct DNSOutcome: Equatable, Sendable {
    public enum Result: Equatable, Sendable {
        case success(milliseconds: Double, addresses: [String])
        case failure(reason: String)
        /// 確認できない（ローカルネットワークの許可が無いなど）。判定には使わない
        case unavailable(reason: String)
    }

    public let server: DNSServer
    public let name: String
    public let result: Result

    public init(server: DNSServer, name: String, result: Result) {
        self.server = server
        self.name = name
        self.result = result
    }
}

/// 5. HTTPS の到達確認1件分
public struct HTTPSOutcome: Equatable, Sendable {
    public enum Result: Equatable, Sendable {
        case success(milliseconds: Double, statusCode: Int)
        case failure(reason: String)
    }

    public let site: HTTPSSite
    public let result: Result

    public init(site: HTTPSSite, result: Result) {
        self.site = site
        self.result = result
    }
}

/// キャプティブポータル（ホテルなどのログイン画面）の検出結果
public enum CaptivePortalResult: Equatable, Sendable {
    /// ログイン画面で止まっていない
    case notDetected
    /// ログイン画面で止まっている
    case detected
    /// 確認できない（接続できないなど）
    case unavailable(reason: String)

    /// 検出先の応答から判定する（Apple の検出先は、ログイン画面が無ければ本文に Success を返す）
    public static func evaluate(statusCode: Int, body: String) -> CaptivePortalResult {
        statusCode == 200 && body.contains("<TITLE>Success</TITLE>") ? .notDetected : .detected
    }
}

// MARK: - 出力（判定結果）

/// 1項目の判定結果（画面の1行）
public struct CheckItem: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let detail: String
    public let level: StatusLevel
    /// 行の下に小さく出す補足（無ければ nil）
    public let note: String?

    public init(id: String, title: String, detail: String, level: StatusLevel, note: String? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.level = level
        self.note = note
    }
}

/// 1段階の判定結果
public struct StageResult: Equatable, Sendable, Identifiable {
    public let stage: DiagnosticStage
    public let level: StatusLevel
    public let items: [CheckItem]
    /// 原因の候補として表示する文（🟢 / 不明のときは nil）
    public let message: String?

    public var id: DiagnosticStage { stage }

    public init(stage: DiagnosticStage, level: StatusLevel, items: [CheckItem], message: String?) {
        self.stage = stage
        self.level = level
        self.items = items
        self.message = message
    }
}

/// 障害チェック全体の結果
public struct DiagnosticsReport: Equatable, Sendable {
    public struct Cause: Equatable, Sendable {
        public let level: StatusLevel
        public let message: String
    }

    public let stages: [StageResult]
    /// パケットロス・ジッター（20回の ping）の結果（未実行なら nil）
    public let quality: [CheckItem]?
    /// 一番上に表示する「原因の候補」（結果が無ければ nil）
    public let cause: Cause?
    /// メニューバーの丸の色
    public let menuBarLevel: StatusLevel

    public func stage(_ stage: DiagnosticStage) -> StageResult? {
        stages.first { $0.stage == stage }
    }
}
