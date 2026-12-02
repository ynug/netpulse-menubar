import NetPulseCore

/// macOS 標準の `traceroute` コマンドで経路を調べる（ボタンを押したときだけ実行する）
public enum TracerouteRunner {
    static let executablePath = "/usr/sbin/traceroute"
    /// 最大ホップ数
    static let maxHops = 16

    /// - Returns: 結果。traceroute を実行できない場合は nil
    public static func run(to target: String = CheckTargets.tracerouteTarget) async -> TracerouteResult? {
        let arguments = [
            "-I", // ICMP ECHO を使う（UDP より応答が得やすい）
            "-n", // 名前解決しない
            "-q", "1", // 1ホップにつき1回
            "-w", "1", // 応答待ち1秒
            "-m", String(maxHops),
            target,
        ]
        do {
            let output = try await ProcessRunner.run(executablePath, arguments: arguments, timeout: .seconds(maxHops * 2 + 5))
            return TracerouteParser.parse(output.standardOutput, target: target)
        } catch {
            return nil
        }
    }
}
