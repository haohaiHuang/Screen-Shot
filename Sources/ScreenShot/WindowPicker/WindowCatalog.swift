import Foundation
import ScreenCaptureKit
import CoreGraphics

/// 可选择的窗口条目（对 SCWindow 的轻量封装）
struct WindowInfo: Identifiable, Hashable {
    let id: CGWindowID
    let title: String
    let appName: String
    let frame: CGRect
    /// 原始 SCWindow，供缩略图捕获与后续 M3/M4 捕获会话使用
    let scWindow: SCWindow

    static func == (lhs: WindowInfo, rhs: WindowInfo) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// 窗口目录：枚举当前可见窗口并为每个窗口生成缩略图
@MainActor
final class WindowCatalog: ObservableObject {
    @Published private(set) var windows: [WindowInfo] = []
    @Published private(set) var thumbnails: [CGWindowID: CGImage] = [:]
    @Published private(set) var isLoading = false
    /// 权限拒绝或其他错误的用户可读描述；nil 表示正常
    @Published private(set) var errorMessage: String?

    private static let thumbWidth = 320

    func refresh() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let ownPID = ProcessInfo.processInfo.processIdentifier

            windows = content.windows
                .filter { $0.windowLayer == 0 }                       // 常规应用窗口
                .filter { $0.owningApplication?.processID != ownPID } // 排除自身
                .filter { $0.frame.width >= 200 && $0.frame.height >= 150 } // 过滤过小工具窗
                .map {
                    WindowInfo(
                        id: $0.windowID,
                        title: $0.title ?? "",
                        appName: $0.owningApplication?.applicationName ?? "未知应用",
                        frame: $0.frame,
                        scWindow: $0
                    )
                }

            await loadThumbnails()
        } catch {
            windows = []
            errorMessage = "无法读取窗口列表：\(error.localizedDescription)。请检查「系统设置 → 隐私与安全性 → 屏幕录制」中是否已允许本应用。"
        }
    }

    private func loadThumbnails() async {
        var result: [CGWindowID: CGImage] = [:]
        for window in windows {
            let filter = SCContentFilter(desktopIndependentWindow: window.scWindow)
            let config = SCStreamConfiguration()
            let scale = CGFloat(Self.thumbWidth) / window.frame.width
            config.width = Self.thumbWidth
            config.height = max(1, Int(window.frame.height * scale))
            config.showsCursor = false
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                result[window.id] = image
            }
        }
        thumbnails = result
        // 全部失败通常是屏幕录制权限缺失
        if result.isEmpty && !windows.isEmpty {
            errorMessage = "无法捕获窗口画面。请在「系统设置 → 隐私与安全性 → 屏幕录制」中允许本应用后点击刷新。"
        }
    }
}
