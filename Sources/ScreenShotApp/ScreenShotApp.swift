import ScreenShotCore
import SwiftUI

@main
struct ScreenShotApp: App {
    init() {
        // swift run 从终端启动时进程可能不是活跃应用，导致保存面板文本框
        // 拿不到键盘焦点（文件名无法键入）；启动即声明常规激活策略并激活
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: UITokens.Window.defaultWidth, height: UITokens.Window.defaultHeight)
    }
}
