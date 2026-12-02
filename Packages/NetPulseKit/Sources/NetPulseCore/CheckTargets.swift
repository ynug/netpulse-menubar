import Foundation

/// 障害チェックの問い合わせ先（docs/SPEC.md 7章「外部問い合わせ先一覧」）
/// ここに無い宛先への通信は追加しない。変更する場合は SPEC.md と合わせて合意を取る
public enum CheckTargets {
    /// 外部 ping の宛先
    public static let pingTargets: [PingTarget] = [
        PingTarget(address: "8.8.8.8", label: "Google"),
        PingTarget(address: "1.1.1.1", label: "Cloudflare"),
    ]

    /// 公開DNSサーバー（ルーター配布のDNSは実行時に取得する）
    public static let publicDNSServers: [DNSServer] = [
        DNSServer(address: "8.8.8.8", label: "Google", kind: .publicResolver),
        DNSServer(address: "1.1.1.1", label: "Cloudflare", kind: .publicResolver),
    ]

    /// DNSで問い合わせる名前
    public static let dnsQueryNames = ["google.com", "apple.com"]

    /// HTTPS の到達確認先（HEAD リクエスト。リダイレクトは追わない）
    public static let httpsSites: [HTTPSSite] = [
        HTTPSSite(url: URL(string: "https://cloudflare.com")!, label: "Cloudflare"),
        HTTPSSite(url: URL(string: "https://www.apple.com")!, label: "Apple"),
    ]

    /// キャプティブポータル（ホテルなどのログイン画面）の検出先（Apple。macOS 自身も使っている）
    public static let captivePortalURL = URL(string: "http://captive.apple.com/hotspot-detect.html")!

    /// パケットロス・ジッターの計測（20回の ping）の宛先。ゲートウェイは実行時に取得する
    public static let qualityExternalTarget = PingTarget(address: "8.8.8.8", label: "Google")
    public static let qualityPingCount = 20

    /// traceroute の宛先
    public static let tracerouteTarget = "8.8.8.8"

    /// グローバルIPの取得先（Cloudflare）
    public static let globalIPv4TraceURL = URL(string: "https://1.1.1.1/cdn-cgi/trace")!
    public static let globalIPv6TraceURL = URL(string: "https://[2606:4700:4700::1111]/cdn-cgi/trace")!
}

public struct PingTarget: Equatable, Hashable, Sendable {
    public let address: String
    public let label: String

    public init(address: String, label: String) {
        self.address = address
        self.label = label
    }
}

public struct DNSServer: Equatable, Hashable, Sendable {
    public enum Kind: Sendable {
        /// ルーター（DHCP）配布のDNS
        case router
        /// 公開DNS（Google / Cloudflare）
        case publicResolver
    }

    public let address: String
    public let label: String
    public let kind: Kind

    public init(address: String, label: String, kind: Kind) {
        self.address = address
        self.label = label
        self.kind = kind
    }
}

public struct HTTPSSite: Equatable, Hashable, Sendable {
    public let url: URL
    public let label: String

    public init(url: URL, label: String) {
        self.url = url
        self.label = label
    }

    public var host: String { url.host() ?? url.absoluteString }
}
