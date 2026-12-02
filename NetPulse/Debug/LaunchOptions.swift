#if DEBUG
import Foundation

/// 起動時の引数（Debug ビルドのみ）
///
///     --demo                       ダミーの値で表示する（実際の通信はしない）
///     --open-popover               起動直後にポップアップを開く
///     --export-screenshots <dir>   ダミーの値で画面を PNG に書き出して終了する（--demo を含む）
enum LaunchOptions {
    private static let arguments = CommandLine.arguments

    static var exportDirectory: URL? {
        value(after: "--export-screenshots").map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static var isDemo: Bool {
        arguments.contains("--demo") || exportDirectory != nil
    }

    static var opensPopover: Bool {
        arguments.contains("--open-popover")
    }

    private static func value(after flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}
#endif
