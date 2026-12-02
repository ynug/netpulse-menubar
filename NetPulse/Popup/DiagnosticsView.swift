import Diagnostics
import NetPulseCore
import SwiftUI

extension EnvironmentValues {
    /// スクロールさせずに全体を表示する（スクリーンショットの書き出し用）
    @Entry var showsAllDiagnostics = false
}

/// 障害チェックの結果：原因の候補、段階チェック、追加の診断項目
struct DiagnosticsView: View {
    let model: AppModel
    @Environment(\.showsAllDiagnostics) private var showsAll

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CauseBanner(cause: model.fullReport?.cause, isRunning: model.isFullCheckRunning)
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)

            if showsAll {
                content
            } else {
                ScrollView { content }
                    .frame(maxHeight: 540)
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(DiagnosticStage.allCases, id: \.self) { stage in
                StageSection(
                    stage: stage,
                    result: model.fullReport?.stage(stage),
                    isRunning: model.isFullCheckRunning
                )
            }

            Divider().padding(.vertical, 2)

            QualitySection(items: model.fullReport?.quality, isRunning: model.isFullCheckRunning)
            if let wifi = model.wifi {
                WiFiSection(wifi: wifi)
            }
            if let connection = model.connection {
                ConnectionSection(connection: connection, ipv6Reachable: model.globalIPv6 != nil)
            }
            TracerouteSection(model: model)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }
}

/// 一番上の「原因の候補」
private struct CauseBanner: View {
    let cause: DiagnosticsReport.Cause?
    let isRunning: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let cause {
                StatusDot(level: cause.level)
                Text(verbatim: cause.message)
                    .fixedSize(horizontal: false, vertical: true)
            } else if isRunning {
                ProgressView().controlSize(.small)
                Text("確認中…")
            } else {
                Text("まだチェックしていません")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .font(.body.weight(.medium))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// 見出し（丸 または 実行中の表示 ＋ タイトル）
private struct SectionHeader: View {
    let title: String
    var level: StatusLevel?
    var showsDot = true
    var isRunning = false

    var body: some View {
        HStack(spacing: 6) {
            if isRunning {
                ProgressView().controlSize(.mini)
            } else if showsDot {
                StatusDot(level: level)
            }
            Text(verbatim: title)
                .font(.body.weight(.semibold))
        }
    }
}

/// 判定付きの1行
private struct CheckItemRow: View {
    let item: CheckItem

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                StatusDot(level: item.level, size: 6)
                Text(verbatim: item.title)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(verbatim: item.detail)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .font(.callout)
            if let note = item.note {
                Text(verbatim: note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 12)
            }
        }
        .padding(.leading, 16)
    }
}

/// 値を表示するだけの1行（判定はしない）
private struct InfoRow: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            Spacer(minLength: 8)
            Text(verbatim: value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .font(.callout)
        .padding(.leading, 16)
    }
}

/// 段階チェックの1段階分
private struct StageSection: View {
    let stage: DiagnosticStage
    let result: StageResult?
    let isRunning: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(
                title: "\(stage.rawValue). \(stage.title)",
                level: result?.level,
                isRunning: result == nil && isRunning
            )
            ForEach(result?.items ?? []) { item in
                CheckItemRow(item: item)
            }
        }
    }
}

/// パケットロス・ジッター（20回の ping）
private struct QualitySection: View {
    let items: [CheckItem]?
    let isRunning: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(
                title: "回線の安定性（20回のping）",
                level: items.map { StatusLevel.worst(of: $0.map(\.level)) },
                isRunning: items == nil && isRunning
            )
            ForEach(items ?? []) { item in
                CheckItemRow(item: item)
            }
        }
    }
}

/// Wi-Fi の情報
private struct WiFiSection: View {
    let wifi: WiFiDetails

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Wi-Fi", showsDot: false)
            InfoRow(title: "電波強度（RSSI）", value: wifi.rssiText)
            InfoRow(title: "ノイズ", value: "\(wifi.noise) dBm")
            InfoRow(title: "チャンネル", value: wifi.channelText)
            InfoRow(title: "リンク速度", value: String(format: "%.0f Mbps", wifi.transmitRateMbps))
            InfoRow(title: "規格", value: wifi.phyMode?.title ?? "—")
            InfoRow(title: "セキュリティ", value: wifi.security?.title ?? "—")
            InfoRow(title: "MACアドレス", value: wifi.addressKindText)
        }
    }
}

/// VPN・プロキシ・MTU・IPv6
private struct ConnectionSection: View {
    let connection: ConnectionDetails
    let ipv6Reachable: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "接続", showsDot: false)
            InfoRow(title: "VPN", value: connection.vpnActive ? "あり" : "なし")
            InfoRow(
                title: "プロキシ",
                value: connection.proxies.isEmpty ? "なし" : connection.proxies.joined(separator: "・"))
            InfoRow(title: "MTU", value: connection.mtu.map(String.init) ?? "—")
            InfoRow(title: "IPv6での外部接続", value: ipv6Reachable ? "できる" : "できない")
        }
    }
}

/// traceroute（ボタンを押したときだけ実行）
private struct TracerouteSection: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionHeader(
                    title: "traceroute（\(CheckTargets.tracerouteTarget)）", showsDot: false,
                    isRunning: model.isTracerouteRunning)
                Spacer()
                Button(model.traceroute == nil ? "実行" : "再実行") {
                    model.runTraceroute()
                }
                .controlSize(.small)
                .disabled(model.isTracerouteRunning)
            }

            if model.isTracerouteRunning {
                Text("経路を調べています（最大30秒ほど）…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 16)
            } else if let result = model.traceroute {
                Text(verbatim: result.summary)
                    .font(.callout.weight(.medium))
                    .padding(.leading, 16)
                ForEach(result.hops) { hop in
                    HStack(spacing: 6) {
                        Text(verbatim: "\(hop.number)")
                            .frame(width: 18, alignment: .trailing)
                        Text(verbatim: hop.address ?? "*")
                        Spacer(minLength: 8)
                        Text(verbatim: hop.milliseconds.map(Format.milliseconds) ?? "応答なし")
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout.monospacedDigit())
                    .padding(.leading, 16)
                }
            } else {
                Text("どこで通信が止まっているかを調べます")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 16)
            }
        }
    }
}

/// 🟢 / 🟡 / 🔴 の丸
struct StatusDot: View {
    let level: StatusLevel?
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityLabel(Text(accessibilityText))
    }

    private var color: Color {
        guard let level else { return .secondary.opacity(0.3) }
        return Color(nsColor: StatusItemLabelView.color(of: level))
    }

    private var accessibilityText: LocalizedStringKey {
        switch level {
        case .ok?: "正常"
        case .warning?: "一部異常"
        case .error?: "異常"
        case .unknown?, nil: "不明"
        }
    }
}
