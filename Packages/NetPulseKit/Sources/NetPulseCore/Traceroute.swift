/// traceroute の1ホップ
public struct TracerouteHop: Equatable, Sendable, Identifiable {
    public let number: Int
    /// 応答したルーターのアドレス（応答なしなら nil）
    public let address: String?
    public let milliseconds: Double?

    public var id: Int { number }

    public init(number: Int, address: String?, milliseconds: Double?) {
        self.number = number
        self.address = address
        self.milliseconds = milliseconds
    }
}

/// traceroute の結果
public struct TracerouteResult: Equatable, Sendable {
    public let target: String
    public let hops: [TracerouteHop]

    public init(target: String, hops: [TracerouteHop]) {
        self.target = target
        self.hops = hops
    }

    /// 宛先まで届いたか
    public var reachedTarget: Bool {
        hops.contains { $0.address == target }
    }

    /// 結果の一言
    public var summary: String {
        if let hop = hops.first(where: { $0.address == target }) {
            return "\(target) まで届きました（\(hop.number)ホップ）"
        }
        if let last = hops.last(where: { $0.address != nil }), let address = last.address {
            return "ホップ\(last.number)（\(address)）の先で止まっています"
        }
        return "応答がありません（ルーターまで届いていない可能性）"
    }
}

/// macOS の `traceroute -n -q 1` の出力を解析する
public enum TracerouteParser {
    public static func parse(_ output: String, target: String) -> TracerouteResult {
        var hops: [TracerouteHop] = []
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            // 例: " 1  192.168.1.1  0.592 ms" / " 2  *"
            guard fields.count >= 2, let number = Int(fields[0]) else { continue }
            if fields[1] == "*" {
                hops.append(TracerouteHop(number: number, address: nil, milliseconds: nil))
            } else {
                let ms = fields.count >= 3 ? Double(fields[2]) : nil
                hops.append(TracerouteHop(number: number, address: String(fields[1]), milliseconds: ms))
            }
        }
        return TracerouteResult(target: target, hops: hops)
    }
}
