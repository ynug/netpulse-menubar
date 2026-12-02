/// 🟡 / 🔴 のしきい値（docs/SPEC.md 4章「しきい値」）
public enum Thresholds {
    /// ゲートウェイ ping の応答時間（ms、3回の中央値）。これ以上で 🟡。
    /// ただし外部 ping のほうが速ければ、ルーターが ping への応答を後回しにしているだけとみなして 🟢 のままにする
    public static let gatewayWarningMs: Double = 30
    /// 外部 ping の応答時間（ms）。これ以上で 🟡
    public static let externalWarningMs: Double = 100
    /// パケットロス率（0〜1）。これ以上で 🟡
    public static let packetLossWarning: Double = 0.05
    /// DNS の応答時間（ms）。これ以上で 🟡
    public static let dnsWarningMs: Double = 200
    /// HTTPS の応答時間（ms）。これ以上で 🟡
    public static let httpsWarningMs: Double = 1000

    // Wi-Fi の電波強度（dBm）の段階。色の判定には使わず、言葉で表示するだけ
    /// これ以上で「強い」
    public static let wifiStrongRSSI = -60
    /// これ以上で「普通」
    public static let wifiFairRSSI = -70
    /// これ以上で「弱い」。これより下は「とても弱い」
    public static let wifiWeakRSSI = -80
}
