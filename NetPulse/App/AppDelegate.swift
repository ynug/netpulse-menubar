import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var statusItemController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if LaunchOptions.isDemo {
            model.applyDemo()
        }
        if let directory = LaunchOptions.exportDirectory {
            // スクリーンショットを書き出して終了する（メニューバーには出さない）
            Task {
                await ScreenshotExporter.export(model: model, to: directory)
                NSApplication.shared.terminate(nil)
            }
            return
        }
        #endif

        let controller = StatusItemController(model: model)
        statusItemController = controller
        model.start()

        #if DEBUG
        if LaunchOptions.opensPopover {
            controller.showPopover()
        }
        #endif
    }
}
