import Foundation

/// DHCP オプションの値の解析
public enum DHCPOption {
    /// 4バイトずつ並んだ IPv4 アドレス（オプション3：ルーター、オプション6：DNSサーバー）を文字列にする
    /// 4バイトに満たない末尾は無視する
    public static func ipv4Addresses(from data: Data) -> [String] {
        let bytes = [UInt8](data)
        return stride(from: 0, to: bytes.count - bytes.count % 4, by: 4).map { index in
            bytes[index..<index + 4].map(String.init).joined(separator: ".")
        }
    }
}
