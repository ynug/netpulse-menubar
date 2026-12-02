#if DEBUG
import AppKit
import NetPulseCore
import SwiftUI

/// README 用に、画面を PNG に書き出す（Debug ビルドのみ）
/// 画面収録の権限は使わず、アプリ自身のビューを描画する
@MainActor
enum ScreenshotExporter {
    private static let appearances: [(suffix: String, name: NSAppearance.Name)] = [
        ("light", .aqua),
        ("dark", .darkAqua),
    ]

    static func export(model: AppModel, to directory: URL) async {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            print("書き出し先を作れません: \(error.localizedDescription)")
            return
        }

        for appearance in appearances {
            guard let nsAppearance = NSAppearance(named: appearance.name) else { continue }

            // メニューバー（表示形式ごと）
            for mode in MenuBarDisplayMode.allCases {
                let label = StatusItemLabelView()
                label.display = model.menuBarDisplay(mode: mode)
                label.frame = NSRect(x: 0, y: 0, width: label.fittingWidth, height: 24)
                await write(menuBar: label, appearance: nsAppearance, to: directory.appending(path: "menubar-\(mode.rawValue)-\(appearance.suffix).png"))
            }

            // ポップアップ
            await write(swiftUI: PopupView(model: model, openInWindow: {}).environment(\.showsAllDiagnostics, true), appearance: nsAppearance, to: directory.appending(path: "popup-\(appearance.suffix).png"))
        }
        print("書き出しました: \(directory.path)")
    }

    // MARK: - 描画

    private static func write(swiftUI view: some View, appearance: NSAppearance, to url: URL) async {
        let hosting = NSHostingView(rootView: view)
        hosting.frame.size = hosting.fittingSize
        let container = BackgroundView(frame: hosting.bounds, color: .windowBackgroundColor)
        container.addSubview(hosting)
        await write(container, appearance: appearance, cornerRadius: 12, to: url)
    }

    private static func write(menuBar label: NSView, appearance: NSAppearance, to url: URL) async {
        // メニューバー風の背景の上に、ラベルを左右の余白付きで置く
        let padding: CGFloat = 12
        let container = BackgroundView(
            frame: NSRect(x: 0, y: 0, width: label.frame.width + padding * 2, height: label.frame.height),
            color: .controlBackgroundColor
        )
        label.frame.origin = NSPoint(x: padding, y: 0)
        container.addSubview(label)
        await write(container, appearance: appearance, cornerRadius: 6, to: url)
    }

    private static func write(_ view: NSView, appearance: NSAppearance, cornerRadius: CGFloat, to url: URL) async {
        let window = NSWindow(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        // SwiftUI の描画が終わるのを少し待つ
        try? await Task.sleep(for: .milliseconds(300))
        view.layoutSubtreeIfNeeded()

        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = framed(rep, viewSize: view.bounds.size, cornerRadius: cornerRadius) else { return }
        do {
            try data.write(to: url)
        } catch {
            print("書き出せません: \(url.lastPathComponent): \(error.localizedDescription)")
        }
        window.contentView = nil
    }

    /// 角丸と影を付けた PNG（2倍の解像度）にする
    private static func framed(_ rep: NSBitmapImageRep, viewSize: NSSize, cornerRadius: CGFloat) -> Data? {
        let margin: CGFloat = 32
        let canvas = NSSize(width: viewSize.width + margin * 2, height: viewSize.height + margin * 2)
        let scale: CGFloat = 2
        guard let output = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(canvas.width * scale),
            pixelsHigh: Int(canvas.height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        output.size = canvas

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: output)

        let inner = NSRect(x: margin, y: margin, width: viewSize.width, height: viewSize.height)
        let path = NSBezierPath(roundedRect: inner, xRadius: cornerRadius, yRadius: cornerRadius)

        // 影
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 18
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.set()
        NSColor.black.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        // 本体（角丸で切り抜く）
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        rep.draw(in: inner)
        NSGraphicsContext.restoreGraphicsState()

        // 細い枠線
        NSColor.black.withAlphaComponent(0.12).setStroke()
        path.lineWidth = 1
        path.stroke()

        return output.representation(using: .png, properties: [:])
    }
}

/// 背景色を塗るだけのビュー
private final class BackgroundView: NSView {
    private let color: NSColor

    init(frame: NSRect, color: NSColor) {
        self.color = color
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("未使用") }

    override func draw(_ dirtyRect: NSRect) {
        // 外観（ライト / ダーク）に合わせた色で塗る
        effectiveAppearance.performAsCurrentDrawingAppearance {
            color.setFill()
            bounds.fill()
        }
    }
}
#endif
