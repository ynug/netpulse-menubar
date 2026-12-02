import Foundation
import NetPulseCore
import SystemConfiguration

/// インターフェースのネットワーク設定（ゲートウェイ・DHCPで配布されたDNS）を読む
public enum NetworkConfigReader {
    public struct Config: Equatable, Sendable {
        /// デフォルトゲートウェイ（ルーター）
        public let router: String?
        /// DHCP で配布された DNS サーバー（オプション6）
        public let dhcpDNSServers: [String]
    }

    /// 指定したインターフェース（例 `en0`）の設定を読む
    public static func read(interfaceName: String) -> Config {
        guard let store = SCDynamicStoreCreate(nil, "NetPulse" as CFString, nil, nil) else {
            return Config(router: nil, dhcpDNSServers: [])
        }

        // State:/Network/Service/<ID>/IPv4 のうち、InterfaceName が一致するサービスを探す
        let pattern = "State:/Network/Service/[^/]+/IPv4" as CFString
        let keys = (SCDynamicStoreCopyKeyList(store, pattern) as? [String]) ?? []
        for key in keys {
            guard let value = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
                  value["InterfaceName"] as? String == interfaceName else { continue }
            let serviceID = key.split(separator: "/")[3]
            return Config(
                router: value["Router"] as? String,
                dhcpDNSServers: dhcpDNSServers(store: store, serviceID: String(serviceID))
            )
        }
        return Config(router: nil, dhcpDNSServers: [])
    }

    /// DHCP のオプション6（DNSサーバー。4バイトずつの IPv4 アドレス）を読む
    /// State:/Network/Service/<ID>/DHCP の Option_6 に入っている
    private static func dhcpDNSServers(store: SCDynamicStore, serviceID: String) -> [String] {
        let key = "State:/Network/Service/\(serviceID)/DHCP" as CFString
        guard let info = SCDynamicStoreCopyValue(store, key) as? [String: Any],
              let data = info["Option_6"] as? Data else { return [] }
        return DHCPOption.ipv4Addresses(from: data)
    }
}
