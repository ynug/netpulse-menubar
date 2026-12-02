import SwiftUI

@main
struct NetPulseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // メニューバー（NSStatusItem）は AppDelegate で作る。
        // ウィンドウは持たない（設定はポップアップの ⚙︎ メニューにある）が、App にはシーンが1つ必要なため空のシーンを置く
        Settings {
            EmptyView()
        }
    }
}
