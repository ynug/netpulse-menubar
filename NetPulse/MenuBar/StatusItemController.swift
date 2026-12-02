import AppKit
import NetPulseCore
import Observation
import SwiftUI

/// ポップアップの表示状態（切り離し中は「ウィンドウで開く」ボタンを隠す）
@MainActor
@Observable
final class PopoverState {
    var isDetached = false
}

/// メニューバーの項目（2段表示のラベル）と、クリックで開くポップアップを管理する。
/// ポップアップはドラッグ（AppKit 標準の切り離し）またはボタン（専用のウィンドウ）で、閉じないウィンドウにできる
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let labelView = StatusItemLabelView()
    private let popover = NSPopover()
    private let model: AppModel
    private let popoverState = PopoverState()
    /// 「ウィンドウで開く」ボタンで開くウィンドウ（初めて開くときに作る）
    private var detachedWindow: NSWindow?

    init(model: AppModel) {
        self.model = model
        super.init()

        if let button = statusItem.button {
            labelView.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(labelView)
            NSLayoutConstraint.activate([
                labelView.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                labelView.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                labelView.topAnchor.constraint(equalTo: button.topAnchor),
                labelView.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            ])
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.setAccessibilityLabel("NetPulse")
        }

        let popupView = PopupView(model: model, popoverState: popoverState) { [weak self] in self?.detachToWindow() }
        let hosting = NSHostingController(rootView: popupView)
        hosting.sizingOptions = .preferredContentSize
        // 切り離したウィンドウのタイトルになる
        hosting.title = "NetPulse"
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.delegate = self

        observeModel()
    }

    /// ポップアップを開く
    func showPopover() {
        guard let button = statusItem.button, !popover.isShown else { return }
        model.popupWillOpen()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    // MARK: - 切り離し

    /// ドラッグで切り離せるようにする。
    /// 自前のウィンドウ（detachableWindow(for:)）は返さない：返すとポップアップが閉じた扱いにならず、
    /// ウィンドウを閉じたあとメニューバーから開けなくなるため。AppKit 標準の切り離しなら、閉じたときに通常どおり閉じる
    func popoverShouldDetach(_ popover: NSPopover) -> Bool {
        true
    }

    func popoverDidDetach(_ popover: NSPopover) {
        popoverState.isDetached = true
    }

    func popoverDidClose(_ notification: Notification) {
        popoverState.isDetached = false
    }

    /// 「ウィンドウで開く」ボタン：ポップアップのあった位置にウィンドウを開き、ポップアップを閉じる
    private func detachToWindow() {
        let window = makeDetachedWindow()
        if let popoverWindow = popover.contentViewController?.view.window {
            let frame = window.frameRect(forContentRect: popoverWindow.frame)
            window.setFrameTopLeftPoint(NSPoint(x: frame.minX, y: frame.maxY))
        }
        popover.performClose(nil)
        showDetachedWindow()
    }

    private func makeDetachedWindow() -> NSWindow {
        if let detachedWindow { return detachedWindow }
        let hosting = NSHostingController(rootView: PopupView(model: model))
        hosting.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: hosting)
        window.title = "NetPulse"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        detachedWindow = window
        return window
    }

    private func showDetachedWindow() {
        guard let window = detachedWindow else { return }
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - メニューバー

    /// モデルが変わるたびにラベルを描き直す
    private func observeModel() {
        withObservationTracking {
            render(model.menuBarDisplay)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeModel() }
        }
    }

    private func render(_ display: MenuBarDisplay) {
        labelView.display = display
        statusItem.length = labelView.fittingWidth
        statusItem.button?.setAccessibilityValue(labelView.accessibilityText)
    }

    /// クリック：ウィンドウ（または切り離したポップアップ）を開いていれば前面に出し、そうでなければポップアップを開閉する
    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let popoverWindow = popover.contentViewController?.view.window
        if let window = detachedWindow, window.isVisible {
            model.popupWillOpen()
            showDetachedWindow()
        } else if popover.isShown, popover.isDetached, let popoverWindow, popoverWindow.isVisible {
            model.popupWillOpen()
            NSApplication.shared.activate()
            popoverWindow.makeKeyAndOrderFront(nil)
        } else if popover.isShown, popoverWindow?.isVisible == true {
            popover.performClose(sender)
        } else {
            // 「表示中」の扱いなのに画面に出ていなければ、状態を戻してから開き直す
            if popover.isShown { popover.close() }
            showPopover()
        }
    }
}
