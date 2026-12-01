import AppKit
import CoreGraphics
import Foundation
import ImageIO
import ImageExport

@main
struct ExportTestRunner {
    @MainActor
    static func main() throws {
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

        try verifyPNGSaving(image)

        print("--- 剪贴板图像尺寸 ---")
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

    private static func verifyPNGSaving(_ image: CGImage) throws {
        print("--- PNG 安全保存 ---")
        let files = FileManager.default
        let directory = files.temporaryDirectory
            .appendingPathComponent("ScreenShot.ExportTests.\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: directory) }

        let existing = directory.appendingPathComponent("旧 图 #1.png")
        let fresh = directory.appendingPathComponent("新图.png")
        guard let replacement = image.cropping(to: CGRect(x: 0, y: 0, width: 19, height: 29)) else {
            fail("无法生成覆盖用图像")
        }

        try PNGExport.write(image, to: existing)
        checkPNG(at: existing, matching: image, "正常新建 PNG 可完整解码且尺寸正确")
        let original = try Data(contentsOf: existing)

        for target in [existing, fresh] {
            try checkRejectedPNG(Data([0x89]), image: replacement, target: target)
        }
        let afterShortWrite = try Data(contentsOf: existing)
        check(afterShortWrite == original, "短写被拒绝，已有 PNG 逐字节保持不变")
        check(!files.fileExists(atPath: fresh.path), "短写被拒绝，新目标未创建")

        try checkRejectedPNG(original.dropLast(), image: image, target: fresh)
        check(!files.fileExists(atPath: fresh.path), "只有结尾字节缺失的 PNG 也被拒绝")
        try checkRejectedPNG(original, image: replacement, target: fresh)
        check(!files.fileExists(atPath: fresh.path), "可解码但尺寸不符的 PNG 被拒绝")

        // 模拟保存面板确认后，目标已被锁定，实际文件系统拒绝替换。
        var lockedURL = existing
        var attributes = URLResourceValues()
        attributes.isUserImmutable = true
        try lockedURL.setResourceValues(attributes)
        defer {
            attributes.isUserImmutable = false
            try? lockedURL.setResourceValues(attributes)
        }
        do {
            try PNGExport.write(replacement, to: existing)
            fail("替换锁定的文件应失败")
        } catch let error as NSError {
            check(error.domain == NSPOSIXErrorDomain, "已验证的 PNG 在提交环节被文件系统拒绝")
        }
        let afterFailedReplacement = try Data(contentsOf: existing)
        check(afterFailedReplacement == original, "替换失败后原 PNG 逐字节保持不变")
        let afterFailures = try files.contentsOfDirectory(atPath: directory.path)
        check(afterFailures == [existing.lastPathComponent], "多次失败后暂存文件全部清理")

        attributes.isUserImmutable = false
        try lockedURL.setResourceValues(attributes)
        try PNGExport.write(replacement, to: existing)
        checkPNG(at: existing, matching: replacement, "解除锁定后重试并覆盖为完整 PNG")
        let afterRetry = try files.contentsOfDirectory(atPath: directory.path)
        check(afterRetry == [existing.lastPathComponent], "保存成功后暂存目录已清理")
    }

    private static func checkRejectedPNG(_ data: Data, image: CGImage, target: URL) throws {
        do {
            try PNGExport.write(image, to: target) { _, stagedURL in
                // 复现 ImageIO 报告写入成功，但实际只写入部分字节的情况。
                try data.write(to: stagedURL)
            }
            fail("无效暂存 PNG 应被拒绝：\(target.lastPathComponent)")
        } catch let error as CocoaError where error.code == .fileReadCorruptFile {
            return
        }
    }

    private static func checkPNG(at url: URL, matching image: CGImage, _ message: String) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil),
              decoded.width == image.width, decoded.height == image.height,
              decoded.dataProvider?.data != nil
        else {
            fail(message)
        }
        print("PASS  \(message)")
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
