import AppKit
import CoreGraphics
import Foundation
import ImageExport

@main
struct ExportTestRunner {
    @MainActor
    static func main() {
        print("--- 导出操作状态 ---")
        var operation = ExportOperationState()
        check(!operation.isSaving, "初始状态未在保存")
        check(operation.feedback == nil, "初始状态没有导出反馈")

        check(operation.beginSaving(), "首次保存进入进行中")
        check(operation.isSaving, "保存进行中状态可见")
        check(!operation.beginSaving(), "保存进行中拒绝重复触发")

        operation.finishSaving(
            .success(fileName: "测试长图.png", width: 1200, height: 4800)
        )
        check(!operation.isSaving, "保存成功后退出进行中")
        check(
            operation.feedback?.message == "已保存：测试长图.png（1200×4800px）",
            "保存成功包含文件名和像素尺寸"
        )

        check(operation.beginSaving(), "已有成功结果时仍可再次保存")
        operation.finishSaving(.cancelled)
        check(!operation.isSaving, "取消保存后退出进行中")
        check(
            operation.feedback?.message == "已保存：测试长图.png（1200×4800px）",
            "取消保存不覆盖已有成功结果"
        )

        check(operation.beginSaving(), "取消后可重新保存")
        operation.finishSaving(.failure("磁盘空间不足"))
        check(
            operation.feedback?.message == "保存失败：磁盘空间不足",
            "保存失败显示真实原因"
        )
        check(operation.feedback?.isFailure == true, "保存失败可识别为错误反馈")
        check(operation.beginSaving(), "保存失败后允许重试")
        operation.finishSaving(
            .success(fileName: "重试成功.png", width: 1200, height: 4800)
        )
        check(
            operation.feedback?.message == "已保存：重试成功.png（1200×4800px）",
            "保存重试成功会替换失败反馈"
        )

        operation.recordCopy(.failure("系统剪贴板未接受图像"))
        check(
            operation.feedback?.message == "复制失败：系统剪贴板未接受图像",
            "复制失败显示真实原因"
        )
        operation.recordCopy(.success(width: 1200, height: 4800))
        check(
            operation.feedback?.message == "已复制到剪贴板（1200×4800px）",
            "复制失败后可重试并显示像素尺寸"
        )

        print("--- 剪贴板图像尺寸 ---")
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

    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else {
            fail(message)
        }
        print("PASS  \(message)")
    }

    private static func fail(_ message: String) -> Never {
        fputs("FAIL  \(message)\n", stderr)
        exit(1)
    }
}
