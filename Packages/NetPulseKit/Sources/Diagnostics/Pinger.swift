import NetPulseCore

/// macOS 標準の `ping` コマンドで応答時間とパケットロスを測る
public enum Pinger {
    static let executablePath = "/sbin/ping"

    /// - Parameters:
    ///   - address: 宛先（IPアドレス）
    ///   - count: 送る回数
    ///   - interval: 送る間隔（秒。0.1 以上）
    /// - Returns: 結果。ping を実行できない・出力を解析できない場合は nil
    public static func ping(_ address: String, count: Int, interval: Double = 0.2) async -> PingStatistics? {
        // 全体の上限：送信にかかる時間 + 最後の応答待ち1秒
        let deadline = Int((Double(count) * interval).rounded(.up)) + 1
        let arguments = [
            "-n", // 名前解決しない
            "-c", String(count),
            "-i", String(interval),
            "-W", "1000", // 1回ごとの応答待ち（ms）
            "-t", String(deadline), // 全体の上限（秒）
            address,
        ]
        do {
            let output = try await ProcessRunner.run(executablePath, arguments: arguments, timeout: .seconds(deadline + 2))
            return PingOutputParser.parse(output.standardOutput)
        } catch {
            return nil
        }
    }
}
