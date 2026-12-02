/// Wi-Fi の情報
/// - Note: SSID・BSSID は位置情報の許可が無いと読めないため扱わない（docs/SPEC.md 4章）
public struct WiFiDetails: Equatable, Sendable {
    public enum Band: Sendable {
        case ghz2_4
        case ghz5
        case ghz6

        public var title: String {
            switch self {
            case .ghz2_4: "2.4GHz"
            case .ghz5: "5GHz"
            case .ghz6: "6GHz"
            }
        }
    }

    /// 電波強度（dBm）
    public let rssi: Int
    /// ノイズ（dBm）
    public let noise: Int
    public let channel: Int?
    public let band: Band?
    /// チャンネル幅（MHz）
    public let channelWidthMHz: Int?
    /// リンク速度（Mbps）
    public let transmitRateMbps: Double
    /// セキュリティ方式
    public let security: WiFiSecurity?
    /// 規格（PHY モード）
    public let phyMode: WiFiPHYMode?
    /// Wi-Fi の MAC アドレスがプライベートアドレスか（読めなければ nil）
    public let isPrivateAddress: Bool?

    public init(
        rssi: Int, noise: Int, channel: Int?, band: Band?, channelWidthMHz: Int? = nil, transmitRateMbps: Double,
        security: WiFiSecurity? = nil, phyMode: WiFiPHYMode? = nil, isPrivateAddress: Bool? = nil
    ) {
        self.rssi = rssi
        self.noise = noise
        self.channel = channel
        self.band = band
        self.channelWidthMHz = channelWidthMHz
        self.transmitRateMbps = transmitRateMbps
        self.security = security
        self.phyMode = phyMode
        self.isPrivateAddress = isPrivateAddress
    }

    /// チャンネルの表示（例 `36（5GHz・80MHz）`）
    public var channelText: String {
        guard let channel else { return "—" }
        let notes = [band?.title, channelWidthMHz.map { "\($0)MHz" }].compactMap { $0 }
        return notes.isEmpty ? "\(channel)" : "\(channel)（\(notes.joined(separator: "・"))）"
    }

    /// 電波強度の段階（色は付けず、言葉だけで表す。docs/SPEC.md 4章）
    public enum SignalStrength: Sendable {
        case strong
        case fair
        case weak
        case veryWeak

        public var title: String {
            switch self {
            case .strong: "強い"
            case .fair: "普通"
            case .weak: "弱い"
            case .veryWeak: "とても弱い"
            }
        }

        /// RSSI（dBm）から段階を求める。0 は読めなかった値なので nil
        public init?(rssi: Int) {
            guard rssi < 0 else { return nil }
            switch rssi {
            case Thresholds.wifiStrongRSSI...: self = .strong
            case Thresholds.wifiFairRSSI...: self = .fair
            case Thresholds.wifiWeakRSSI...: self = .weak
            default: self = .veryWeak
            }
        }
    }

    /// 電波強度の表示（例 `-52 dBm（強い）`）
    public var rssiText: String {
        guard let strength = SignalStrength(rssi: rssi) else { return "\(rssi) dBm" }
        return "\(rssi) dBm（\(strength.title)）"
    }

    /// MAC アドレスの種類の表示
    public var addressKindText: String {
        switch isPrivateAddress {
        case true?: "プライベート（固定またはローテーション）"
        case false?: "実機のアドレス（プライベートアドレスはオフ）"
        case nil: "—"
        }
    }

    /// CoreWLAN の CWChannelWidth の値から MHz を求める
    public static func channelWidthMHz(coreWLANRawValue raw: Int) -> Int? {
        switch raw {
        case 1: 20
        case 2: 40
        case 3: 80
        case 4: 160
        default: nil
        }
    }
}

/// Wi-Fi のセキュリティ方式（CoreWLAN の CWSecurity に対応）
public enum WiFiSecurity: Int, Sendable, CaseIterable {
    case none = 0
    case wep = 1
    case wpaPersonal = 2
    case wpaPersonalMixed = 3
    case wpa2Personal = 4
    case personal = 5
    case dynamicWEP = 6
    case wpaEnterprise = 7
    case wpaEnterpriseMixed = 8
    case wpa2Enterprise = 9
    case enterprise = 10
    case wpa3Personal = 11
    case wpa3Enterprise = 12
    case wpa3Transition = 13
    case owe = 14
    case oweTransition = 15

    public var title: String {
        switch self {
        case .none: "なし（暗号化されていない）"
        case .wep: "WEP"
        case .wpaPersonal: "WPA パーソナル"
        case .wpaPersonalMixed: "WPA/WPA2 パーソナル"
        case .wpa2Personal: "WPA2 パーソナル"
        case .personal: "パーソナル"
        case .dynamicWEP: "ダイナミック WEP"
        case .wpaEnterprise: "WPA エンタープライズ"
        case .wpaEnterpriseMixed: "WPA/WPA2 エンタープライズ"
        case .wpa2Enterprise: "WPA2 エンタープライズ"
        case .enterprise: "エンタープライズ"
        case .wpa3Personal: "WPA3 パーソナル"
        case .wpa3Enterprise: "WPA3 エンタープライズ"
        case .wpa3Transition: "WPA2/WPA3 パーソナル"
        case .owe: "拡張オープン（OWE）"
        case .oweTransition: "拡張オープン（OWE 移行モード）"
        }
    }
}

/// Wi-Fi の規格（CoreWLAN の CWPHYMode に対応。0 は未接続なので含めない）
public enum WiFiPHYMode: Int, Sendable, CaseIterable {
    case a = 1
    case b = 2
    case g = 3
    case n = 4
    case ac = 5
    case ax = 6
    case be = 7

    public var title: String {
        switch self {
        case .a: "802.11a"
        case .b: "802.11b"
        case .g: "802.11g"
        case .n: "Wi-Fi 4（802.11n）"
        case .ac: "Wi-Fi 5（802.11ac）"
        case .ax: "Wi-Fi 6（802.11ax）"
        case .be: "Wi-Fi 7（802.11be）"
        }
    }
}

/// MAC アドレスの判定
public enum MACAddress {
    /// プライベートアドレス（ローカル管理のアドレス）か。
    /// 先頭バイトの下から2ビット目（U/L ビット）が立っていればローカル管理。形式が不正なら nil
    public static func isLocallyAdministered(_ address: String) -> Bool? {
        let parts = address.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6, parts.allSatisfy({ (1...2).contains($0.count) }) else { return nil }
        let bytes = parts.compactMap { UInt8($0, radix: 16) }
        guard bytes.count == 6 else { return nil }
        return bytes[0] & 0x02 != 0
    }
}

/// 接続状態（VPN・プロキシ・MTU）
public struct ConnectionDetails: Equatable, Sendable {
    public let vpnActive: Bool
    /// 有効なプロキシの種類（例 ["HTTP", "HTTPS"]）
    public let proxies: [String]
    /// Wi-Fi / 有線のインターフェースの MTU
    public let mtu: Int?

    public init(vpnActive: Bool, proxies: [String], mtu: Int?) {
        self.vpnActive = vpnActive
        self.proxies = proxies
        self.mtu = mtu
    }

    /// VPN などのトンネルのインターフェース名か
    public static func isTunnelInterface(_ name: String) -> Bool {
        ["utun", "ipsec", "ppp", "tun", "tap"].contains { name.hasPrefix($0) }
    }

    /// プロキシの設定（SCDynamicStoreCopyProxies の値）から、有効なプロキシの種類を取り出す
    public static func enabledProxies(from settings: [String: Int]) -> [String] {
        let keys: [(key: String, title: String)] = [
            ("HTTPEnable", "HTTP"),
            ("HTTPSEnable", "HTTPS"),
            ("SOCKSEnable", "SOCKS"),
            ("ProxyAutoConfigEnable", "自動設定（PAC）"),
            ("ProxyAutoDiscoveryEnable", "自動検出"),
        ]
        return keys.filter { settings[$0.key] == 1 }.map(\.title)
    }
}
