import Darwin
import NetPulseCore

/// Mac のネットワークインターフェースのアドレスを読み取る（`getifaddrs`）
public enum InterfaceAddressReader {
    public static func read() -> [InterfaceAddress] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }

        var result: [InterfaceAddress] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard let socketAddress = entry.ifa_addr else { continue }

            let family: InterfaceAddress.Family
            switch Int32(socketAddress.pointee.sa_family) {
            case AF_INET: family = .ipv4
            case AF_INET6: family = .ipv6
            default: continue
            }

            guard let address = numericHost(socketAddress) else { continue }
            let flags = Int32(entry.ifa_flags)
            result.append(InterfaceAddress(
                interfaceName: String(cString: entry.ifa_name),
                family: family,
                address: address,
                isUp: flags & IFF_UP != 0 && flags & IFF_RUNNING != 0,
                isLoopback: flags & IFF_LOOPBACK != 0
            ))
        }
        return result
    }

    /// ソケットアドレスを数値表記の文字列にする
    private static func numericHost(_ socketAddress: UnsafeMutablePointer<sockaddr>) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let status = getnameinfo(
            socketAddress, socklen_t(socketAddress.pointee.sa_len),
            &buffer, socklen_t(buffer.count),
            nil, 0, NI_NUMERICHOST
        )
        guard status == 0 else { return nil }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }
}
