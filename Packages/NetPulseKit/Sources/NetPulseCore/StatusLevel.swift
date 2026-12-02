/// 判定結果の色
public enum StatusLevel: Int, Comparable, Sendable, CaseIterable {
    /// 判定できない（コマンドが無い・未実行など）。全体の判定には使わない
    case unknown = -1
    /// 🟢 正常
    case ok = 0
    /// 🟡 一部異常
    case warning = 1
    /// 🔴 異常
    case error = 2

    public static func < (lhs: StatusLevel, rhs: StatusLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// 複数の結果をまとめる（いちばん悪いもの。unknown は無視し、すべて unknown なら unknown）
    public static func worst<S: Sequence>(of levels: S) -> StatusLevel where S.Element == StatusLevel {
        levels.filter { $0 != .unknown }.max() ?? .unknown
    }
}
