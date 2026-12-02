import AppKit
import NetPulseCore

/// メニューバーに載せる自前のラベル（左に状態の丸、右にIPアドレス）
final class StatusItemLabelView: NSView {
    /// 左右の余白
    private static let horizontalPadding: CGFloat = 4
    /// 状態の丸の直径と、文字との間隔
    private static let dotDiameter: CGFloat = 7
    private static let dotSpacing: CGFloat = 4
    /// 2段表示の文字（約9pt、等幅数字）
    private static let twoLineFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
    /// 1段表示の文字（通常のメニューバーと同じ大きさ、等幅数字）
    private static let singleLineFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)

    var display = MenuBarDisplay(content: .noNetwork, dot: nil) {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    /// クリックはボタン（親ビュー）に任せる
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// 表示に必要な幅
    var fittingWidth: CGFloat {
        let textWidth = lines.map { $0.size().width }.max() ?? 0
        let dotWidth: CGFloat = display.dot != nil ? Self.dotDiameter : 0
        let gap: CGFloat = display.dot != nil && textWidth > 0 ? Self.dotSpacing : 0
        return ceil(Self.horizontalPadding * 2 + dotWidth + gap + textWidth)
    }

    var accessibilityText: String {
        let state = display.dot.map { "状態 \(Self.accessibilityName(of: $0))" }
        let text: String? = switch display.content {
        case .noNetwork: "No Network"
        case let .twoLines(top, bottom): "グローバルIP \(top)、ローカルIP \(bottom)"
        case let .singleLine(value): value
        case .dotOnly: nil
        }
        return [state, text].compactMap { $0 }.joined(separator: "、")
    }

    override func draw(_ dirtyRect: NSRect) {
        let lines = self.lines
        var x = Self.horizontalPadding

        if let dot = display.dot {
            let rect = NSRect(
                x: x,
                y: (bounds.height - Self.dotDiameter) / 2,
                width: Self.dotDiameter,
                height: Self.dotDiameter
            )
            Self.color(of: dot).setFill()
            NSBezierPath(ovalIn: rect).fill()
            x += Self.dotDiameter + Self.dotSpacing
        }

        let heights = lines.map { $0.size().height }
        // 行間を詰めて、メニューバーの高さの中央に収める
        let lineSpacing: CGFloat = lines.count > 1 ? -1 : 0
        let totalHeight = heights.reduce(0, +) + lineSpacing * CGFloat(max(lines.count - 1, 0))
        var y = (bounds.height - totalHeight) / 2
        for (line, height) in zip(lines, heights) {
            line.draw(at: NSPoint(x: x, y: y))
            y += height + lineSpacing
        }
    }

    static func color(of level: StatusLevel) -> NSColor {
        switch level {
        case .ok: .systemGreen
        case .warning: .systemYellow
        case .error: .systemRed
        case .unknown: .systemGray
        }
    }

    private static func accessibilityName(of level: StatusLevel) -> String {
        switch level {
        case .ok: "正常"
        case .warning: "一部異常"
        case .error: "外部につながらない"
        case .unknown: "不明"
        }
    }

    private var lines: [NSAttributedString] {
        switch display.content {
        case .noNetwork:
            [attributed("No Network", font: Self.singleLineFont)]
        case let .twoLines(top, bottom):
            [attributed(top, font: Self.twoLineFont), attributed(bottom, font: Self.twoLineFont)]
        case let .singleLine(value):
            [attributed(value, font: Self.singleLineFont)]
        case .dotOnly:
            []
        }
    }

    private func attributed(_ text: String, font: NSFont) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: NSColor.labelColor,
        ])
    }
}
