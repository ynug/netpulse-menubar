import AppKit

/// 「NetPulse について」：macOS 標準のパネルに、GitHub のリポジトリへのリンクを添えて表示する
@MainActor
enum AboutPanel {
    /// リポジトリ（ソースコード・リリース・不具合の報告先）
    static let repositoryURL = URL(string: "https://github.com/ynug/netpulse-menubar")!

    static func show() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let credits = NSMutableAttributedString(
            string: "ネットワークのどこに問題があるかを切り分けるメニューバーアプリ\n\n",
            attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph]
        )
        credits.append(NSAttributedString(
            string: "github.com/ynug/netpulse-menubar",
            attributes: [.font: font, .link: repositoryURL, .paragraphStyle: paragraph]
        ))
        // メニューバーのアプリは前面にいないため、先に前面に出す
        NSApplication.shared.activate()
        NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    /// ブラウザでリポジトリを開く
    static func openRepository() {
        NSWorkspace.shared.open(repositoryURL)
    }
}
