import AppKit
import CoreGraphics
import Foundation
import ImageExport

@main
struct ExportTestRunner {
    @MainActor
    static func main() {
        let width = 37
        let height = 61
        guard
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            fail("无法创建测试画布")
        }

        context.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else {
            fail("无法生成测试图像")
        }

        let name = NSPasteboard.Name("ScreenShot.ExportTests.\(UUID().uuidString)")
        let pasteboard = NSPasteboard(name: name)
        guard ImageClipboard.copy(image, to: pasteboard) else {
            fail("剪贴板写入返回失败")
        }

        guard
            let type = pasteboard.availableType(from: [.tiff, .png]),
            let data = pasteboard.data(forType: type),
            let copied = NSBitmapImageRep(data: data)
        else {
            fail("无法从剪贴板读回图像")
        }

        guard copied.pixelsWide == width, copied.pixelsHigh == height else {
            fail(
                "读回尺寸错误：\(copied.pixelsWide)×\(copied.pixelsHigh)，"
                    + "期望 \(width)×\(height)"
            )
        }

        print("PASS  剪贴板图像写入并读回")
        print("PASS  像素尺寸 \(width)×\(height) 保持不变")
        print("ALL EXPORT TESTS PASSED")
    }

    private static func fail(_ message: String) -> Never {
        fputs("FAIL  \(message)\n", stderr)
        exit(1)
    }
}
