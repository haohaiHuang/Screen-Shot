import AppKit
import CoreGraphics

/// 将最终长图写入 macOS 系统剪贴板。
public enum ImageClipboard {
    @MainActor
    @discardableResult
    public static func copy(
        _ image: CGImage,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        let size = NSSize(width: image.width, height: image.height)
        let output = NSImage(cgImage: image, size: size)
        pasteboard.clearContents()
        return pasteboard.writeObjects([output])
    }
}
