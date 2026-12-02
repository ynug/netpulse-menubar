import Foundation

/// Cloudflare の `/cdn-cgi/trace` の応答（`key=value` の行）から IP アドレスを取り出す
public enum CloudflareTraceParser {
    public static func ipAddress(from body: String) -> String? {
        for line in body.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2, parts[0] == "ip" {
                let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }
}
