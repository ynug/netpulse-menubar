/// メニューバーの表示形式（docs/SPEC.md 2章）
public enum MenuBarDisplayMode: String, CaseIterable, Sendable {
    /// 丸 ＋ 上段グローバルIP／下段ローカルIP
    case twoLines
    /// 丸 ＋ グローバルIP
    case globalOnly
    /// 丸 ＋ ローカルIP
    case localOnly
    /// 丸だけ（IPを表示したくない場合）
    case colorOnly

    public static let defaultMode: MenuBarDisplayMode = .twoLines

    public var title: String {
        switch self {
        case .twoLines: "2段（グローバル / ローカル）"
        case .globalOnly: "グローバルIPのみ"
        case .localOnly: "ローカルIPのみ"
        case .colorOnly: "色のみ（IPを表示しない）"
        }
    }
}

/// メニューバーに表示する内容
public struct MenuBarDisplay: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        /// 未接続（1段で `No Network`）
        case noNetwork
        /// 2段表示（上段：グローバルIP、下段：ローカルIP）
        case twoLines(top: String, bottom: String)
        /// 1段表示
        case singleLine(String)
        /// 文字なし（丸だけ）
        case dotOnly
    }

    public let content: Content
    /// 状態の丸の色（nil なら丸を出さない）
    public let dot: StatusLevel?

    public init(content: Content, dot: StatusLevel?) {
        self.content = content
        self.dot = dot
    }

    /// 取得できない値の代わりに表示する文字
    public static let placeholder = "—"
    /// 1段に表示する最大文字数（IPv4の最大長 `255.255.255.255` に合わせる）
    public static let maxAddressLength = 15

    /// 状態から表示内容を作る
    /// - Parameters:
    ///   - mode: 表示形式
    ///   - isConnected: ネットワークに接続しているか
    ///   - status: 最後のチェックの結果（まだ無ければ nil）
    ///   - globalIPv4: グローバルIPv4（取得できなければ nil）
    ///   - globalIPv6: グローバルIPv6（省略形。取得できなければ nil）
    ///   - localIP: ローカルIP（取得できなければ nil）
    public static func make(
        mode: MenuBarDisplayMode,
        isConnected: Bool,
        status: StatusLevel?,
        globalIPv4: String?,
        globalIPv6: String?,
        localIP: String?
    ) -> MenuBarDisplay {
        guard isConnected else {
            // 「色のみ」では文字を出さず灰色の丸にする（詳しくはポップアップで確認できる）
            return mode == .colorOnly
                ? MenuBarDisplay(content: .dotOnly, dot: .unknown)
                : MenuBarDisplay(content: .noNetwork, dot: nil)
        }
        // グローバルIPはIPv4を優先。IPv6だけの場合はIPv6を表示し、長すぎれば末尾を切る
        let global = globalIPv4 ?? globalIPv6.map { truncate($0) } ?? placeholder
        let local = localIP ?? placeholder
        switch mode {
        case .twoLines:
            return MenuBarDisplay(content: .twoLines(top: global, bottom: local), dot: status)
        case .globalOnly:
            return MenuBarDisplay(content: .singleLine(global), dot: status)
        case .localOnly:
            return MenuBarDisplay(content: .singleLine(local), dot: status)
        case .colorOnly:
            // 丸しか無いので、チェック前でも灰色で出す
            return MenuBarDisplay(content: .dotOnly, dot: status ?? .unknown)
        }
    }

    /// 長すぎる文字列の末尾を `…` で切る
    public static func truncate(_ text: String, maxLength: Int = maxAddressLength) -> String {
        guard maxLength > 0, text.count > maxLength else { return text }
        return String(text.prefix(maxLength - 1)) + "…"
    }
}
