import CoreWLAN
import Darwin
import Foundation
import NetPulseCore
import SystemConfiguration

/// Wi-Fi・VPN・プロキシ・MTU を読む（Mac 内で完結し、通信はしない）
public enum ConnectionReader {
    /// Wi-Fi の情報（Wi-Fi に接続していなければ nil）
    /// - Note: SSID・BSSID・国コードは位置情報の許可が無いと読めないため読まない
    public static func wifi() -> WiFiDetails? {
        guard let interface = CWWiFiClient.shared().interface(), interface.powerOn(),
              let channel = interface.wlanChannel() else { return nil }
        // 電源が入っていても、どのネットワークにもつながっていなければ電波強度とリンク速度が0になる
        guard interface.rssiValue() != 0 || interface.transmitRate() > 0 else { return nil }
        let band: WiFiDetails.Band? = switch channel.channelBand {
        case .band2GHz: .ghz2_4
        case .band5GHz: .ghz5
        case .band6GHz: .ghz6
        default: nil
        }
        // 今使っている MAC アドレスはインターフェースのリンク層のアドレスから読む
        // （CWInterface.hardwareAddress() は実機のアドレスを返すため使わない）
        let currentAddress = interface.interfaceName.flatMap(linkAddress(of:))
        return WiFiDetails(
            rssi: interface.rssiValue(),
            noise: interface.noiseMeasurement(),
            channel: channel.channelNumber,
            band: band,
            channelWidthMHz: WiFiDetails.channelWidthMHz(coreWLANRawValue: channel.channelWidth.rawValue),
            transmitRateMbps: interface.transmitRate(),
            security: WiFiSecurity(rawValue: interface.security().rawValue),
            phyMode: WiFiPHYMode(rawValue: interface.activePHYMode().rawValue),
            isPrivateAddress: currentAddress.flatMap(MACAddress.isLocallyAdministered)
        )
    }

    /// VPN・プロキシ・MTU
    /// - Parameter interfaceName: Wi-Fi / 有線のインターフェース名（MTU を読む対象）
    public static func connection(interfaceName: String?) -> ConnectionDetails {
        ConnectionDetails(
            vpnActive: isVPNActive(),
            proxies: proxies(),
            mtu: interfaceName.flatMap(mtu(of:))
        )
    }

    /// VPN が有効か：既定の経路がトンネルを通っている、またはトンネルに IPv4 アドレスがある
    private static func isVPNActive() -> Bool {
        if let store = SCDynamicStoreCreate(nil, "NetPulse" as CFString, nil, nil),
           let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
           let primary = global["PrimaryInterface"] as? String,
           ConnectionDetails.isTunnelInterface(primary) {
            return true
        }
        return InterfaceAddressReader.read().contains {
            $0.family == .ipv4 && $0.isUp && ConnectionDetails.isTunnelInterface($0.interfaceName)
        }
    }

    private static func proxies() -> [String] {
        guard let settings = SCDynamicStoreCopyProxies(nil) as? [String: Any] else { return [] }
        let flags = settings.compactMapValues { $0 as? Int }
        return ConnectionDetails.enabledProxies(from: flags)
    }

    /// インターフェースの MTU（getifaddrs のリンク層の情報から読む）
    private static func mtu(of interfaceName: String) -> Int? {
        withLinkEntry(of: interfaceName) { entry in
            entry.ifa_data.map { Int($0.assumingMemoryBound(to: if_data.self).pointee.ifi_mtu) }
        }
    }

    /// インターフェースが今使っている MAC アドレス（例 `26:e3:39:c5:c6:56`）
    private static func linkAddress(of interfaceName: String) -> String? {
        withLinkEntry(of: interfaceName) { entry in
            guard let address = entry.ifa_addr,
                  let dataOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data) else { return nil }
            let dl = UnsafeRawPointer(address).load(as: sockaddr_dl.self)
            guard dl.sdl_alen == 6 else { return nil }
            // LLADDR と同じ：sdl_data の中で、インターフェース名の後ろにアドレスが続く
            let start = UnsafeRawPointer(address) + dataOffset + Int(dl.sdl_nlen)
            let bytes = UnsafeRawBufferPointer(start: start, count: 6)
            return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
        }
    }

    /// getifaddrs のリンク層（AF_LINK）のエントリを探して読む
    private static func withLinkEntry<T>(of interfaceName: String, _ body: (ifaddrs) -> T?) -> T? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(head) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard let address = entry.ifa_addr, Int32(address.pointee.sa_family) == AF_LINK,
                  String(cString: entry.ifa_name) == interfaceName else { continue }
            return body(entry)
        }
        return nil
    }
}
