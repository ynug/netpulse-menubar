/// ネットワークインターフェースに割り当てられたアドレス1件
public struct InterfaceAddress: Equatable, Sendable {
    public enum Family: Sendable {
        case ipv4
        case ipv6
    }

    /// インターフェース名（例 `en0`）
    public let interfaceName: String
    public let family: Family
    /// 数値表記のアドレス（例 `192.168.1.23`）
    public let address: String
    /// インターフェースが有効（UP かつ RUNNING）か
    public let isUp: Bool
    public let isLoopback: Bool

    public init(interfaceName: String, family: Family, address: String, isUp: Bool, isLoopback: Bool) {
        self.interfaceName = interfaceName
        self.family = family
        self.address = address
        self.isUp = isUp
        self.isLoopback = isLoopback
    }
}

/// 表示するローカルIPを選ぶ
public enum LocalIPSelector {
    /// 表示するローカルIPv4を返す
    /// - Parameters:
    ///   - addresses: すべてのインターフェースのアドレス
    ///   - preferredInterface: 優先するインターフェース名（Wi-Fi / 有線のうち、OSが優先して使っているもの）
    /// - Returns: 優先インターフェースのIPv4。優先インターフェースが無い場合は、最初に見つかった `en*` のIPv4
    public static func primaryIPv4(from addresses: [InterfaceAddress], preferredInterface: String?) -> String? {
        let candidates = addresses.filter { $0.family == .ipv4 && $0.isUp && !$0.isLoopback }
        if let preferredInterface {
            return candidates.first { $0.interfaceName == preferredInterface }?.address
        }
        return candidates.first { $0.interfaceName.hasPrefix("en") }?.address
    }

    /// リンクローカルアドレス（169.254.x.x：DHCPでIPを取得できなかったときに自動で付くもの）か
    public static func isLinkLocalIPv4(_ address: String) -> Bool {
        address.hasPrefix("169.254.")
    }
}
