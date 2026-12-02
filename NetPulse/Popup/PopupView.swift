import Diagnostics
import NetPulseCore
import SwiftUI

/// メニューバーをクリックしたときに開くポップアップ
struct PopupView: View {
    @Bindable var model: AppModel
    /// ポップアップの状態（ウィンドウで表示中は nil）
    var popoverState: PopoverState?
    /// ウィンドウとして切り離す操作（ウィンドウで表示中は nil）
    var openInWindow: (@MainActor () -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            HeaderView(model: model)
            Divider()
            DiagnosticsView(model: model)
            Divider()
            FooterView(model: model, openInWindow: popoverState?.isDetached == true ? nil : openInWindow)
        }
        .frame(width: 460)
    }
}

/// ヘッダー：IPアドレスと接続方法
private struct HeaderView: View {
    let model: AppModel

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            AddressRow(title: "ローカルIP", value: model.localIPv4)
            AddressRow(title: "グローバルIPv4", value: model.globalIPv4)
            AddressRow(title: "グローバルIPv6", value: model.globalIPv6)
            GridRow {
                Text("接続方法").foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text(connectionTypeText)
                    // ネットワーク名（SSID）は位置情報の許可が無いと読めないため、システム設定で見てもらう
                    if model.path?.connectionType == .wifi {
                        Button("Wi-Fi 設定を開く") {
                            model.openWiFiSettings()
                        }
                        .controlSize(.small)
                        .help("ネットワーク名や詳細は、システム設定でネットワーク名の横の「詳細…」から確認できます")
                    }
                }
            }
        }
        .font(.body)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connectionTypeText: LocalizedStringKey {
        switch model.path?.connectionType {
        case .wifi: "Wi-Fi"
        case .wired: "有線"
        case .other: "その他"
        case .none?, nil: "未接続"
        }
    }
}

/// クリックでコピーできるIPアドレスの行
private struct AddressRow: View {
    let title: LocalizedStringKey
    let value: String?

    @State private var copied = false

    var body: some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            if let value {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: value).monospacedDigit()
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .help("クリックでコピー")
            } else {
                Text(verbatim: "—").foregroundStyle(.secondary)
            }
        }
    }
}

/// フッター：再チェック・最終チェック時刻・⚙︎ メニュー
private struct FooterView: View {
    @Bindable var model: AppModel
    let openInWindow: (@MainActor () -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Button("すべて再チェック") {
                model.requestFullCheck(force: true)
            }
            .disabled(model.isFullCheckRunning)

            if let last = model.lastFullCheck {
                Text("最終チェック \(last, format: .dateTime.hour().minute().second())")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer()

            if let openInWindow {
                Button {
                    openInWindow()
                } label: {
                    Image(systemName: "macwindow")
                        .accessibilityLabel(Text("ウィンドウで開く"))
                }
                .buttonStyle(.borderless)
                .help("ウィンドウで開く（ほかのアプリを使っても閉じません）")
            }

            Menu {
                Picker("メニューバーの表示", selection: $model.displayMode) {
                    ForEach(MenuBarDisplayMode.allCases, id: \.self) { mode in
                        Text(verbatim: mode.title).tag(mode)
                    }
                }
                .pickerStyle(.inline)

                Divider()

                Toggle("ログイン時に起動", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))

                Divider()

                Button("NetPulse について") {
                    AboutPanel.show()
                }
                Button("GitHub で開く") {
                    AboutPanel.openRepository()
                }

                Divider()

                Button("NetPulse を終了") {
                    NSApplication.shared.terminate(nil)
                }
            } label: {
                Image(systemName: "gearshape")
                    .accessibilityLabel(Text("設定"))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("設定")
        }
        .padding(12)
    }
}
