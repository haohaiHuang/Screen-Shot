import CaptureLifecycle
import CoreGraphics
import Foundation
import ScreenShotCore

private let topColor: [UInt8] = [250, 12, 15, 255]
private let bottomColor: [UInt8] = [20, 250, 15, 255]
private let leftMarker: [UInt8] = [230, 18, 246, 255]
private let rightMarker: [UInt8] = [16, 237, 235, 255]

private func fill(_ color: [UInt8], in rect: CGRect, on context: CGContext) {
    context.setFillColor(
        red: CGFloat(color[0]) / 255, green: CGFloat(color[1]) / 255,
        blue: CGFloat(color[2]) / 255, alpha: 1
    )
    context.fill(rect)
}

private func frameCanvas(width: Int, height: Int) -> CGContext {
    CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
}

private func topDownPixels(_ image: CGImage) -> Data {
    let canvas = frameCanvas(width: image.width, height: image.height)
    canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return Data(bytes: canvas.data!, count: image.width * image.height * 4)
}

private func markedFrame(_ source: CGImage, offset: Int, top: Int, bottom: Int) -> CGImage {
    let width = 460
    let height = 600
    let left = 76
    let right = 64
    let bodyHeight = height - top - bottom
    let canvas = frameCanvas(width: width, height: height)
    canvas.draw(
        crop(source, offset: offset, height: bodyHeight),
        in: CGRect(x: left, y: bottom, width: source.width, height: bodyHeight))
    fill([50, 65, 80], in: CGRect(x: 0, y: bottom, width: left, height: bodyHeight), on: canvas)
    fill([70, 75, 80], in: CGRect(x: width - right, y: bottom, width: right, height: bodyHeight), on: canvas)
    fill(leftMarker, in: CGRect(x: 8, y: height - top - 93, width: 8, height: 3), on: canvas)
    fill(rightMarker, in: CGRect(x: width - 16, y: height - top - 94, width: 8, height: 4), on: canvas)
    fill(topColor, in: CGRect(x: 0, y: height - top, width: width, height: top), on: canvas)
    fill(bottomColor, in: CGRect(x: 0, y: 0, width: width, height: bottom), on: canvas)
    return canvas.makeImage()!
}

@MainActor
private func checkMarker(
    _ color: [UInt8], image: CGImage, pixels: Data,
    xRange: Range<Int>, yRange: Range<Int>, label: String
) {
    let boundsFit = xRange.upperBound <= image.width && yRange.upperBound <= image.height
    let fitsPosition =
        xRange.isEmpty || yRange.isEmpty
        || boundsFit
            && yRange.allSatisfy { y in
                xRange.allSatisfy { x in
                    let index = (y * image.width + x) * 4
                    return pixels[index..<(index + 4)].elementsEqual(color)
                }
            }
    let count = stride(from: 0, to: pixels.count, by: 4).count {
        pixels[$0..<($0 + 4)].elementsEqual(color)
    }
    let expected = xRange.count * yRange.count
    check(
        fitsPosition && count == expected,
        "\(label) 位置、宽度、行数与出现次数（像素 \(count)/\(expected)）")
}

@MainActor
private func checkFinished(
    _ session: StitchSession, reason: CaptureCompletionReason,
    width: Int, height: Int, lastRow: CGImage, label: String
) {
    check(session.state == .finished(reason) && session.canExport, "\(label) 结束原因（\(session.state)）")
    guard let image = session.preview else {
        check(false, "\(label) 有成品可校验")
        return
    }
    check(
        image.width == width && image.height == height && session.totalHeight == height,
        "\(label) 成品与界面高度（\(image.width)×\(image.height)，界面 \(session.totalHeight)）")
    check(
        imageBytes(crop(image, offset: image.height - 1, height: 1)) == imageBytes(lastRow),
        "\(label) 成品末行匹配源像素")
}

@MainActor
func runFixedRegionHeightTests() async {
    print("--- V101-T06 固定区域合成和成品高度 ---")
    let source = makeImage(width: 320, height: 900, seed: 0x1567)
    for (top, bottom) in [(40, 0), (0, 40)] {
        for include in [false, true] {
            let label = "T06 只框\(top > 0 ? "顶栏" : "底栏")、\(include ? "保留" : "排除")"
            let capture = FakeCapture()
            let session = StitchSession(appName: "Test", windowTitle: label, capture: capture)
            let task = Task { await session.start() }
            capture.yield(CapturedFrame(image: markedFrame(source, offset: 0, top: top, bottom: bottom)))
            check(await waitUntil { session.setupFrame != nil }, "\(label) 已显示设置首帧")
            session.beginCapture(top: top, bottom: bottom, includeFixedRegions: include)
            capture.yield(CapturedFrame(image: markedFrame(source, offset: 60, top: top, bottom: bottom)))
            check(await waitUntil { session.appendedCount == 1 }, "\(label) 自动侧裁后成功追加")
            await session.finish()
            await task.value

            guard let image = session.preview else {
                check(false, "\(label) 可导出")
                continue
            }
            let bodyHeight = top > 0 ? 560 : 620
            let bodyTop = include ? top : 0
            let width = include ? 460 : 368
            let height = bodyHeight + (include ? top + bottom : 0)
            check(
                session.state == .finished(.user) && image.width == width && image.height == height,
                "\(label) 成品尺寸（\(image.width)×\(image.height)，预期 \(width)×\(height)）")
            let pixels = topDownPixels(image)
            checkMarker(
                topColor, image: image, pixels: pixels,
                xRange: 0..<width, yRange: 0..<bodyTop, label: "\(label) 顶栏")
            let bodyEnd = bodyTop + bodyHeight
            checkMarker(
                bottomColor, image: image, pixels: pixels,
                xRange: 0..<width, yRange: bodyEnd..<height, label: "\(label) 底栏")
            checkMarker(
                leftMarker, image: image, pixels: pixels,
                xRange: include ? 8..<16 : 0..<0,
                yRange: (bodyTop + 90)..<(bodyTop + 93), label: "\(label) 左栏标记")
            checkMarker(
                rightMarker, image: image, pixels: pixels,
                xRange: include ? 444..<452 : 0..<0,
                yRange: (bodyTop + 90)..<(bodyTop + 94), label: "\(label) 右栏标记")
            let body = image.cropping(
                to: CGRect(
                    x: include ? 76 : 24, y: bodyTop,
                    width: source.width, height: bodyHeight))
            check(
                body.map(imageBytes) == imageBytes(crop(source, offset: 0, height: bodyHeight)),
                "\(label) 正文横纵坐标和接缝逐像素匹配")
        }
    }

    for (limit, offsets, expectedHeight, label) in [
        (599, [0], 0, "首帧正文和底栏放不下"),
        (660, [0, 60], 660, "有效追加恰好到上限"),
        (690, [0, 60, 120], 660, "下一段放不下且底栏不能超限")
    ] {
        let capture = FakeCapture()
        let session = StitchSession(appName: "Test", windowTitle: label, capture: capture, maxTotalHeight: limit)
        let task = Task { await session.start() }
        session.beginCapture(bottom: 40, includeFixedRegions: true)
        for (index, offset) in offsets.enumerated() {
            capture.yield(CapturedFrame(image: markedFrame(source, offset: offset, top: 0, bottom: 40)))
            if expectedHeight == 0 || index == offsets.count - 1 {
                check(await waitUntil { capture.stopCount == 1 }, "T06 \(label) 自动停止")
            } else {
                check(
                    await waitUntil { session.appendedCount == index && session.totalHeight > 0 },
                    "T06 \(label) 已消费前置帧 \(index)")
            }
        }
        await session.finish()
        await task.value

        if expectedHeight == 0 {
            if case .failed(let failure) = session.state {
                check(
                    failure.message.contains("599") && failure.message.contains("首帧"),
                    "T06 首帧超限说明原因")
            } else {
                check(false, "T06 首帧超限进入失败态（\(session.state)）")
            }
            check(
                session.preview == nil && session.totalHeight == 0 && !session.canExport,
                "T06 首帧超限无成品、无末行")
        } else {
            let first = markedFrame(source, offset: 0, top: 0, bottom: 40)
            checkFinished(
                session, reason: .heightLimit, width: 460, height: expectedHeight,
                lastRow: crop(first, offset: 599, height: 1), label: "T06 \(label)")
            let bodyLast = session.preview?.cropping(to: CGRect(x: 76, y: 619, width: 320, height: 1))
            check(
                bodyLast.map(imageBytes) == imageBytes(crop(source, offset: 619, height: 1)),
                "T06 \(label) 保留的正文末行对应源行 619")
            check(session.appendedCount == 1 && capture.stopCount == 1, "T06 \(label) 只保留一段且只停止一次")
        }
    }

    let recoveryCapture = FakeCapture()
    let recovery = StitchSession(
        appName: "Test", windowTitle: "Recovery cap", capture: recoveryCapture, maxTotalHeight: 625)
    let recoveryTask = Task { await recovery.start() }
    recovery.beginCapture(top: 40, left: 1, right: 1, includeFixedRegions: true)
    let recoverySource = makeImage(width: 160, height: 900, seed: 0x8899)
    func recoveryFrame(_ offset: Int) -> CGImage {
        let canvas = frameCanvas(width: 160, height: 600)
        canvas.draw(
            crop(recoverySource, offset: offset, height: 560),
            in: CGRect(x: 0, y: 0, width: 160, height: 560))
        fill(topColor, in: CGRect(x: 0, y: 560, width: 160, height: 40), on: canvas)
        return canvas.makeImage()!
    }
    for (index, offset) in [0, 60, 75].enumerated() {
        recoveryCapture.yield(CapturedFrame(image: recoveryFrame(offset)))
        check(
            await waitUntil { recovery.appendedCount == index && recovery.totalHeight > 0 },
            "T06 带顶栏补底夹具已消费帧 \(index)")
    }
    check(recovery.totalHeight == 563, "T06 补底前已验证正文 563 行")
    await recovery.finish()
    await recoveryTask.value
    let result = recovery.preview
    let lastRow = result.flatMap {
        $0.cropping(to: CGRect(x: 1, y: $0.height - 1, width: 158, height: 1))
    }
    let sourceRow = recoverySource.cropping(to: CGRect(x: 1, y: 584, width: 158, height: 1))!
    check(
        recovery.state == .finished(.heightLimit) && recovery.canExport && recoveryCapture.stopCount == 1,
        "T06 补底到上限保留结束原因且停止一次（\(recovery.state)）")
    check(
        result?.width == 160 && result?.height == 625 && recovery.totalHeight == 625,
        "T06 顶栏与补底合计 625 行（成品 \(result?.height ?? 0)，界面 \(recovery.totalHeight)）")
    check(
        lastRow.map(imageBytes) == imageBytes(sourceRow),
        "T06 补底成品末行的正文对应源行 584")

    // Corrupt chroma in the overlap while preserving the luminance used for registration.
    func badFrame(_ offset: Int, corrupt: Bool = false) -> CGImage {
        let frame = crop(recoverySource, offset: offset, height: 600)
        var pixels = topDownPixels(frame)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let corruptedOverlap = corrupt && i < 55 * 160 * 4
            pixels[i] = 50 + pixels[i] / 2 + (corruptedOverlap ? 30 : 0)
            pixels[i + 2] = 85 + pixels[i + 2] / 3 - (corruptedOverlap ? 80 : 0)
        }
        return CGImage(
            width: 160, height: 600, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: 160 * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: pixels as CFData)!, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent)!
    }
    let badCapture = FakeCapture()
    let badSession = StitchSession(appName: "Test", windowTitle: "Bad frame", capture: badCapture, maxTotalHeight: 680)
    let badTask = Task { await badSession.start() }
    badSession.beginCapture(bottom: 1, left: 1, right: 1)
    for (index, offset) in [0, 55].enumerated() {
        badCapture.yield(CapturedFrame(image: badFrame(offset)))
        check(
            await waitUntil { badSession.appendedCount == index && badSession.totalHeight > 0 },
            "T06 坏帧夹具已消费前置帧 \(index)")
    }
    badCapture.yield(CapturedFrame(image: badFrame(110, corrupt: true)))
    check(
        await waitUntil { badSession.verificationFailedCount == 1 || badCapture.stopCount > 0 }
            && badSession.verificationFailedCount == 1 && badSession.totalHeight == 654
            && badSession.state == .capturing,
        "T06 超预算坏帧被重叠校验拒绝并保留采集状态（\(badSession.state)）")
    badCapture.yield(CapturedFrame(image: badFrame(65)))
    check(
        await waitUntil { badSession.appendedCount == 2 || badCapture.stopCount > 0 }
            && badSession.appendedCount == 2 && badSession.state == .capturing,
        "T06 超预算坏帧未结束，之后的有效帧还能从原基准追加")
    await badSession.finish()
    await badTask.value
    let expectedLast = badFrame(65).cropping(to: CGRect(x: 1, y: 598, width: 158, height: 1))!
    checkFinished(
        badSession, reason: .user, width: 158, height: 664, lastRow: expectedLast,
        label: "T06 坏帧后正常结束")
}
