import Foundation
import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// M3：对选中窗口静态捕获并保存 PNG
enum WindowCapture {
    /// 按窗口所在显示器的缩放因子全分辨率捕获（Retina 正确）
    @MainActor
    static func capture(window: WindowInfo) async throws -> CGImage {
        let filter = SCContentFilter(desktopIndependentWindow: window.scWindow)
        let config = SCStreamConfiguration()
        // contentRect 为点坐标，乘以 pointPixelScale 得到物理像素
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int((filter.contentRect.width * scale).rounded())
        config.height = Int((filter.contentRect.height * scale).rounded())
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// 弹出保存面板并将图像写为 PNG；用户取消时返回 nil
    @MainActor
    static func savePNG(_ image: CGImage, suggestedName: String) async throws -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = sanitize(suggestedName) + ".png"

        // swift run 启动的进程可能不是活跃应用：面板可点击但文本框拿不到
        // 键盘焦点（文件名无法键入）。弹面板前显式激活。
        NSApp.activate()

        guard await panel.begin() == .OK, let url = panel.url else { return nil }

        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else {
            throw CocoaError(.fileWriteUnsupportedScheme)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    /// 文件名中替换掉路径分隔符等不安全字符
    private static func sanitize(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "ScreenShot" : cleaned
    }
}
