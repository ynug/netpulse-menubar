import Foundation

/// ping の結果
public struct PingStatistics: Equatable, Sendable {
    public let transmitted: Int
    public let received: Int
    /// 応答ごとの往復時間（ms、受信順）
    public let roundTripTimes: [Double]

    public init(transmitted: Int, received: Int, roundTripTimes: [Double]) {
        self.transmitted = transmitted
        self.received = received
        self.roundTripTimes = roundTripTimes
    }

    /// パケットロス率（0〜1）
    public var lossRate: Double {
        guard transmitted > 0 else { return 1 }
        return Double(max(transmitted - received, 0)) / Double(transmitted)
    }

    /// 平均応答時間（ms）
    public var averageMs: Double? {
        guard !roundTripTimes.isEmpty else { return nil }
        return roundTripTimes.reduce(0, +) / Double(roundTripTimes.count)
    }

    /// 応答時間の中央値（ms）。1回だけ跳ねた値に引っ張られないよう、判定に使う
    public var medianMs: Double? {
        guard !roundTripTimes.isEmpty else { return nil }
        let sorted = roundTripTimes.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// ジッター（ms）：連続する応答時間の差の絶対値の平均
    public var jitterMs: Double? {
        guard roundTripTimes.count >= 2 else { return nil }
        let diffs = zip(roundTripTimes.dropFirst(), roundTripTimes).map { abs($0 - $1) }
        return diffs.reduce(0, +) / Double(diffs.count)
    }
}

/// macOS の `ping` コマンドの出力を解析する
public enum PingOutputParser {
    /// - Returns: 統計行が見つからなければ nil
    public static func parse(_ output: String) -> PingStatistics? {
        var transmitted: Int?
        var received: Int?
        var times: [Double] = []

        for line in output.split(whereSeparator: \.isNewline) {
            // 例: 64 bytes from 1.1.1.1: icmp_seq=0 ttl=59 time=3.120 ms
            // 重複応答（DUP!）は数えない
            if line.contains("bytes from"), !line.contains("DUP!"), let time = value(after: "time=", in: line) {
                times.append(time)
            }
            // 例: 3 packets transmitted, 3 packets received, 0.0% packet loss
            if line.contains("packets transmitted") {
                let numbers = line.split(separator: ",").compactMap { part in
                    part.split(separator: " ").first.flatMap { Int($0) }
                }
                if numbers.count >= 2 {
                    transmitted = numbers[0]
                    received = numbers[1]
                }
            }
        }

        guard let transmitted, let received else { return nil }
        return PingStatistics(transmitted: transmitted, received: received, roundTripTimes: times)
    }

    private static func value(after key: String, in line: Substring) -> Double? {
        guard let range = line.range(of: key) else { return nil }
        let rest = line[range.upperBound...]
        let number = rest.prefix { $0.isNumber || $0 == "." }
        return Double(number)
    }
}
