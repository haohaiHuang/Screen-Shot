import CaptureLifecycle
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import ScreenShotCore

var failures = 0

@MainActor
func check(_ condition: Bool, _ name: String) {
    if condition {
        print("PASS  \(name)")
    } else {
        failures += 1
        print("FAIL  \(name)")
    }
}

print("--- 捕获生命周期状态转换 ---")

var normal = CaptureLifecycle()
check(normal.phase == .starting, "初始状态为 starting")
check(normal.didStart(), "starting 可进入 capturing")
check(normal.phase == .capturing && normal.phase.canFinish, "capturing 可主动结束")
check(!normal.didStart(), "重复启动被拒绝")
check(normal.beginFinishing(), "capturing 可进入 finishing")
check(!normal.beginFinishing(), "重复结束被拒绝")
check(normal.didFinish(reason: .user), "finishing 可完成为 user")
check(normal.phase.canExport, "用户正常结束后可导出")
check(!normal.fail(.streamEnded), "完成后不会被迟到的流回调改写")

var limited = CaptureLifecycle()
_ = limited.didStart()
_ = limited.beginFinishing()
_ = limited.didFinish(reason: .heightLimit)
check(limited.phase == .finished(.heightLimit), "高度上限结束原因保留")
check(limited.phase.canExport, "达到高度上限仍可导出已有长图")

var cancelled = CaptureLifecycle()
check(cancelled.beginFinishing(), "启动中允许取消")
check(cancelled.didFinish(reason: .cancelled), "取消形成终态")
check(!cancelled.phase.canExport, "取消后不可导出")

var failed = CaptureLifecycle()
_ = failed.didStart()
check(failed.fail(.streamEnded), "捕获中可进入失败态")
check(failed.phase == .failed(.streamEnded), "流意外结束原因保留")
check(!failed.beginFinishing(), "失败后不能再次结束")

let changed = CaptureFailure.frameSizeChanged(
    expectedWidth: 800,
    expectedHeight: 600,
    actualWidth: 1000,
    actualHeight: 700
)
check(
    changed.message.contains("800×600") && changed.message.contains("1000×700"),
    "尺寸变化错误包含前后尺寸"
)

var sizes = CaptureFrameSizeValidator()
check(sizes.validate(width: 800, height: 600) == nil, "首帧锁定尺寸")
check(sizes.validate(width: 800, height: 600) == nil, "相同尺寸继续捕获")
check(
    sizes.validate(width: 801, height: 600)
        == .frameSizeChanged(
            expectedWidth: 800,
            expectedHeight: 600,
            actualWidth: 801,
            actualHeight: 600
        ),
    "尺寸变化产生明确失败"
)

print("---")

@MainActor
final class FakeCapture: CaptureFrameSource {
    typealias FrameStream = FrameCapture.FrameStream
    private(set) var stopCount = 0
    private(set) var closeCount = 0
    var suspendsStartup = false
    var suspendsStop = false
    var failsStartupAfterResume = false
    private(set) var hasParkedStartup = false
    private var startupContinuation: CheckedContinuation<FrameStream, any Error>?
    private var stopContinuation: CheckedContinuation<Void, Never>?
    private let continuation: FrameStream.Continuation
    let frames: FrameStream

    init() {
        (frames, continuation) = FrameCapture.makeFrameStream()
    }

    func start() async throws -> FrameStream {
        if suspendsStartup {
            hasParkedStartup = true
            return try await withCheckedThrowingContinuation { startupContinuation = $0 }
        }
        return frames
    }

    @discardableResult
    func yield(_ frame: CapturedFrame) -> FrameStream.Continuation.YieldResult {
        continuation.yield(frame)
    }

    func closeFrames() {
        closeCount += 1
        continuation.finish()
    }

    func stop() async throws {
        stopCount += 1
        if suspendsStop && stopCount == 1 {
            await withCheckedContinuation { stopContinuation = $0 }
        }
        continuation.finish()
    }

    func resumeStartup() {
        if failsStartupAfterResume {
            startupContinuation?.resume(throwing: CocoaError(.fileReadUnknown))
        } else {
            startupContinuation?.resume(returning: frames)
        }
        startupContinuation = nil
    }

    func resumeStop() {
        stopContinuation?.resume()
        stopContinuation = nil
    }
}

func makeImage(width: Int, height: Int, seed: UInt32 = 0x1357) -> CGImage {
    let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    var state = seed
    for y in 0..<height {
        for x in 0..<width {
            state = state &* 1_664_525 &+ 1_013_904_223
            let noise = CGFloat((state >> 24) & 0xff) / 255
            let vertical = CGFloat(y) / CGFloat(max(1, height - 1))
            context.setFillColor(red: noise, green: vertical, blue: CGFloat(x % 29) / 28, alpha: 1)
            context.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
    }
    return context.makeImage()!
}

func crop(_ image: CGImage, offset: Int, height: Int) -> CGImage {
    image.cropping(to: CGRect(x: 0, y: offset, width: image.width, height: height))!
}

func imageBytes(_ image: CGImage) -> Data {
    let context = CGContext(
        data: nil,
        width: image.width,
        height: image.height,
        bitsPerComponent: 8,
        bytesPerRow: image.width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.translateBy(x: 0, y: CGFloat(image.height))
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return Data(bytes: context.data!, count: image.width * image.height * 4)
}

func makeSample(status: SCFrameStatus, width: Int, height: Int, contentRect: CGRect?, screenRect: CGRect? = nil)
    -> CMSampleBuffer
{
    var pixelBuffer: CVPixelBuffer?
    CVPixelBufferCreate(
        kCFAllocatorDefault,
        width,
        height,
        kCVPixelFormatType_32BGRA,
        [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true]
            as CFDictionary,
        &pixelBuffer
    )
    let buffer = pixelBuffer!
    CVPixelBufferLockBaseAddress(buffer, [])
    memset(CVPixelBufferGetBaseAddress(buffer), 0x80, CVPixelBufferGetBytesPerRow(buffer) * height)
    CVPixelBufferUnlockBaseAddress(buffer, [])

    var format: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: kCFAllocatorDefault,
        imageBuffer: buffer,
        formatDescriptionOut: &format
    )
    var timing = CMSampleTimingInfo(
        duration: CMTime(value: 1, timescale: 30),
        presentationTimeStamp: .zero,
        decodeTimeStamp: .invalid
    )
    var sample: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(
        allocator: kCFAllocatorDefault,
        imageBuffer: buffer,
        formatDescription: format!,
        sampleTiming: &timing,
        sampleBufferOut: &sample
    )
    let attachments = CMSampleBufferGetSampleAttachmentsArray(sample!, createIfNecessary: true)!
    let attachment = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: NSMutableDictionary.self)
    attachment[SCStreamFrameInfo.status] = NSNumber(value: status.rawValue)
    if let contentRect {
        attachment[SCStreamFrameInfo.contentRect] = contentRect.dictionaryRepresentation as NSDictionary
    }
    if let screenRect {
        attachment[SCStreamFrameInfo.screenRect] = screenRect.dictionaryRepresentation as NSDictionary
    }
    return sample!
}

@MainActor
func waitUntil(_ condition: @escaping @MainActor () -> Bool) async -> Bool {
    for _ in 0..<200 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

@MainActor
func runCaptureSessionTests() async {
    print("--- 首尾帧、边界和尺寸附件合成回归 ---")

    let startedSample = makeSample(
        status: .started, width: 100, height: 80, contentRect: CGRect(x: 0, y: 0, width: 100, height: 80),
        screenRect: CGRect(x: 0, y: 0, width: 50, height: 40))
    let idleSample = makeSample(
        status: .idle, width: 100, height: 80, contentRect: CGRect(x: 0, y: 0, width: 100, height: 80),
        screenRect: CGRect(x: 0, y: 0, width: 50, height: 40))
    let started = FrameCapture.decode(startedSample)
    check(started?.image.width == 100, "ScreenCaptureKit .started 携带图像时可解码")
    check(FrameCapture.decode(idleSample) == nil, ".idle 不伪造新图像帧")

    let setupCapture = FakeCapture()
    let setupSession = StitchSession(appName: "Test", windowTitle: "Started", capture: setupCapture)
    let setupTask = Task { await setupSession.start() }
    check(await waitUntil { setupSession.state == .capturing }, "首帧到达前捕获流已启动")
    check(
        setupSession.isAwaitingSetup
            && setupSession.presentationPhase == .waitingForFirstFrame,
        "首帧到达前的 capturing 派生为等待首帧"
    )
    if let started {
        setupCapture.yield(started)
        check(await waitUntil { setupSession.setupFrame != nil }, ".started 首帧可显示在设置画面")
    }
    if setupSession.setupFrame != nil {
        check(
            setupSession.state == .capturing
                && setupSession.presentationPhase == .selectingRegion,
            "暂存首帧后仍为 capturing，但派生为框选"
        )
    }
    setupSession.beginCapture()
    check(
        setupSession.state == .capturing && setupSession.presentationPhase == .stitching
            && setupSession.preview != nil,
        "确认设置后派生为正式拼接并显示首帧预览"
    )
    await setupSession.finish()
    await setupTask.value
    check(
        setupSession.canExport && setupSession.presentationPhase == .completed(.user),
        "有效 .started 后仅有 .idle 仍可结束并导出"
    )

    let completeSetupCapture = FakeCapture()
    let completeSetupSession = StitchSession(appName: "Test", windowTitle: "Complete", capture: completeSetupCapture)
    let completeSetupTask = Task { await completeSetupSession.start() }
    completeSetupCapture.yield(CapturedFrame(image: makeImage(width: 100, height: 80)))
    check(await waitUntil { completeSetupSession.setupFrame != nil }, ".complete 首帧暂存在设置画面")
    completeSetupSession.beginCapture()
    await completeSetupSession.finish()
    await completeSetupTask.value
    check(completeSetupSession.canExport, "确认设置将已显示的首帧作为拼接起点")

    let skipCapture = FakeCapture()
    let skipSession = StitchSession(appName: "Test", windowTitle: "Skip", capture: skipCapture)
    let skipTask = Task { await skipSession.start() }
    skipSession.skipSetup()
    check(
        skipSession.preview == nil && skipSession.presentationPhase == .waitingForFirstFrame,
        "跳过设置后未收到有效帧时仍派生为等待首帧"
    )
    skipCapture.yield(CapturedFrame(image: makeImage(width: 96, height: 72)))
    check(await waitUntil { skipSession.totalHeight == 72 }, "跳过设置后第一张有效帧作为拼接首帧")
    await skipSession.finish()
    await skipTask.value
    check(skipSession.canExport, "跳过设置后首个有效帧可结束导出")

    let tall = makeImage(width: 160, height: 900, seed: 0x8899)
    let letterboxed = InsetCanvasGeometry(
        imageSize: CGSize(width: 840, height: 784), in: CGSize(width: 600, height: 392))
    check(letterboxed.imageRect == CGRect(x: 90, y: 0, width: 420, height: 392), "横向留白不进入图片局部坐标")
    let rightPoint = letterboxed.sourcePixel(at: CGPoint(x: 411, y: 196))
    check(rightPoint.x == 822 && rightPoint.y == 392, "2× 右边界在图片局部点坐标按一次换算得到源像素")
    let verticalLetterbox = InsetCanvasGeometry(
        imageSize: CGSize(width: 840, height: 784), in: CGSize(width: 420, height: 500))
    check(verticalLetterbox.imageRect == CGRect(x: 0, y: 54, width: 420, height: 392), "纵向留白居中布置活动图像")
    var selection = InsetSelection()
    selection.set(40, for: .bottom, width: 840, height: 784)
    selection.set(32, for: .right, width: 840, height: 784)
    selection.set(900, for: .top, width: 840, height: 784)
    selection.set(900, for: .left, width: 840, height: 784)
    check(
        selection[.top] == 724 && selection[.bottom] == 40 && selection[.left] == 788 && selection[.right] == 32,
        "四边统一限制保留宽高各 20 源像素，对边保持不变"
    )
    for edge in InsetEdge.allCases {
        let handle = letterboxed.handleRect(for: edge, selection: selection)
        check(
            letterboxed.hitEdge(at: CGPoint(x: handle.midX, y: handle.midY), selection: selection) == edge,
            "\(edge)相对边在 2× 最小活动区仍有独立把手命中"
        )
    }
    for edge in InsetEdge.allCases {
        selection.set(-60, for: edge, width: 840, height: 784)
        check(selection[edge] == 0, "\(edge)超出源图夹至零")
    }
    check(
        letterboxed.hitEdge(at: CGPoint(x: 66, y: 196), selection: selection) == nil,
        "2× 图像外留白不参与最近边命中"
    )
    check(
        letterboxed.hitEdge(at: CGPoint(x: 300, y: 24), selection: selection) == .top
            && letterboxed.hitEdge(at: CGPoint(x: 300, y: 24.5), selection: selection) == nil
            && letterboxed.hitEdge(at: CGPoint(x: 100, y: 10), selection: selection) == .top,
        "24 pt 命中距离包含端点，顶边和左边等距时优先顶边"
    )
    check(
        letterboxed.hitEdge(at: CGPoint(x: 510, y: 270), selection: selection) == .right
            && letterboxed.hitEdge(at: CGPoint(x: 300, y: 392), selection: selection) == .bottom
            && letterboxed.hitEdge(at: CGPoint(x: 510.01, y: 270), selection: selection) == nil,
        "图像右边线与底边线自身可命中，外侧留白不可命中"
    )
    let wideCanvas = InsetCanvasGeometry(
        imageSize: CGSize(width: 544, height: 260), in: CGSize(width: 544, height: 260)
    )
    var overlapping = InsetSelection()
    overlapping.set(101, for: .top, width: 544, height: 260)
    overlapping.set(332, for: .right, width: 544, height: 260)
    let rightHandle = wideCanvas.handleRect(for: .right, selection: overlapping)
    let intersection = CGPoint(x: rightHandle.midX, y: rightHandle.midY)
    check(
        wideCanvas.hitEdge(at: intersection, selection: overlapping) == .top
            && wideCanvas.hitEdge(at: intersection, selection: overlapping, preferredHandle: .right) == .right,
        "重叠把手优先命中显示在前的键盘焦点边"
    )
    for (edge, translation) in [
        (InsetEdge.top, CGSize(width: 5, height: 11.25)),
        (.right, CGSize(width: -11.25, height: 5)),
        (.bottom, CGSize(width: 5, height: -11.25)),
        (.left, CGSize(width: 11.25, height: 5))
    ] {
        let delta = letterboxed.sourceInsetDelta(translation, edge: edge)
        selection.set(delta, for: edge, width: 840, height: 784)
        check(selection[edge] == 23, "\(edge)在 2× 按正确轴和方向换算位移并四舍五入")
    }
    check(
        letterboxed.sourceInsetDelta(.zero, edge: .top) == 0,
        "按在把手或命中带上时零位移保持原来的源像素边界"
    )
    let first = crop(tall, offset: 0, height: 600)
    let second = crop(tall, offset: 55, height: 600)
    let third = crop(tall, offset: 110, height: 600)
    let buffered = FrameCapture.makeFrameStream()
    buffered.continuation.yield(CapturedFrame(image: first))
    buffered.continuation.yield(CapturedFrame(image: second))
    buffered.continuation.yield(CapturedFrame(image: third))
    buffered.continuation.finish()
    var bufferedIterator = buffered.stream.makeAsyncIterator()
    let bufferedSecond = try? await bufferedIterator.next()
    let bufferedThird = try? await bufferedIterator.next()
    let exhaustedBuffer = try? await bufferedIterator.next()
    check(
        bufferedSecond?.image === second && bufferedThird?.image === third && exhaustedBuffer == nil,
        "生产缓冲只保留最新两帧，并在关闭后按到达顺序排空"
    )
    let orderedCapture = FakeCapture()
    orderedCapture.suspendsStop = true
    let orderedSession = StitchSession(appName: "Test", windowTitle: "Ordered", capture: orderedCapture)
    orderedSession.beginCapture(bottom: 1, left: 1, right: 1)
    let orderedStart = Task { await orderedSession.start() }
    orderedCapture.yield(CapturedFrame(image: first))
    check(await waitUntil { orderedSession.totalHeight == 599 }, "开始帧已作为尾帧消费基准")
    let finishOrdered = Task {
        orderedCapture.yield(CapturedFrame(image: second))
        orderedCapture.yield(CapturedFrame(image: third))
        await orderedSession.finish()
    }
    check(await waitUntil { orderedCapture.stopCount == 1 }, "正常结束进入唯一的 stop")
    let previewDuringFinish = orderedSession.preview
    check(
        orderedSession.state == .finishing && orderedSession.presentationPhase == .finishing
            && previewDuringFinish != nil && !orderedSession.canExport,
        "结束暂停时派生为收尾，保留预览且尚不可导出"
    )
    let lateFrameResult = orderedCapture.yield(CapturedFrame(image: first))
    let rejectedLateFrame: Bool
    if case .terminated = lateFrameResult {
        rejectedLateFrame = true
    } else {
        rejectedLateFrame = false
    }
    check(rejectedLateFrame, "结束边界后的迟到帧不能进入缓冲区")
    orderedCapture.resumeStop()
    await finishOrdered.value
    await orderedStart.value
    check(orderedCapture.closeCount == 1 && orderedCapture.stopCount == 1, "正常结束只关闭一次入口和底层流")
    check(orderedSession.appendedCount == 2 && orderedSession.totalHeight == 709, "结束边界前两张有效尾帧按序拼接")
    check(
        orderedSession.presentationPhase == .completed(.user)
            && orderedSession.preview != nil && orderedSession.preview !== previewDuringFinish,
        "收尾后以最终长图替换实时预览并进入成功态"
    )
    if let orderedImage = orderedSession.preview {
        let expectedOrdered = tall.cropping(to: CGRect(x: 1, y: 0, width: 158, height: 709))!
        let actualBytes = imageBytes(orderedImage)
        let expectedBytes = imageBytes(expectedOrdered)
        check(actualBytes == expectedBytes, "正常结束的尾帧覆盖源行 0–708 且无缺行、重复行")
        if actualBytes != expectedBytes {
            var firstDifference = 0
            for (index, pair) in zip(actualBytes, expectedBytes).enumerated() where pair.0 != pair.1 {
                firstDifference = index
                break
            }
            print("  像素首个差异偏移 \(firstDifference)，实际 \(actualBytes.count) 字节，期望 \(expectedBytes.count) 字节")
        }
    } else {
        check(false, "正常结束的尾帧覆盖源行 0–708 且无缺行、重复行")
    }
    check(orderedSession.canExport, "正常结束已消费尾帧后可导出")
    let frozenImage = orderedSession.preview
    if case .terminated = orderedCapture.yield(CapturedFrame(image: first)) {
        check(
            orderedSession.state == .finished(.user) && orderedSession.preview === frozenImage,
            "结束后迟到帧不能改写结束原因或结果")
    } else {
        check(false, "结束后迟到帧不能改写结束原因或结果")
    }

    let bufferedCancel = FakeCapture()
    let cancelledSession = StitchSession(appName: "Test", windowTitle: "Buffered cancel", capture: bufferedCancel)
    cancelledSession.beginCapture(bottom: 1, left: 1, right: 1)
    let cancelledStart = Task { await cancelledSession.start() }
    bufferedCancel.yield(CapturedFrame(image: first))
    check(await waitUntil { cancelledSession.totalHeight == 599 }, "活跃取消夹具首帧已消费")
    bufferedCancel.yield(CapturedFrame(image: second))
    bufferedCancel.yield(CapturedFrame(image: third))
    await cancelledSession.cancel()
    await cancelledStart.value
    check(
        cancelledSession.state == .finished(.cancelled) && cancelledSession.totalHeight == 599
            && cancelledSession.appendedCount == 0 && !cancelledSession.canExport,
        "活跃取消丢弃缓冲帧且没有可导出结果"
    )
    check(bufferedCancel.closeCount == 1 && bufferedCancel.stopCount == 1, "活跃取消只关闭并停止流一次")

    let incompleteCapture = FakeCapture()
    let incompleteSession = StitchSession(appName: "Test", windowTitle: "Unverified tail", capture: incompleteCapture)
    incompleteSession.beginCapture(left: 1, right: 1)
    let incompleteStart = Task { await incompleteSession.start() }
    incompleteCapture.yield(CapturedFrame(image: first))
    check(await waitUntil { incompleteSession.totalHeight == 600 }, "T05 无尾部证据夹具首帧已消费")
    incompleteCapture.yield(CapturedFrame(image: crop(tall, offset: 100, height: 600)))
    check(await waitUntil { incompleteSession.appendedCount == 1 }, "T05 无尾部证据夹具已追加")
    await incompleteSession.finish()
    await incompleteStart.value
    let expectedVerified = tall.cropping(to: CGRect(x: 1, y: 0, width: 158, height: 628))!
    check(
        incompleteSession.canExport && incompleteSession.preview.map(imageBytes) == imageBytes(expectedVerified),
        "T05 证据不足时仍可导出逐像素一致的已验证正文")
    check(incompleteSession.tailIncomplete, "T05 结束后报告末尾可能不完整")
    check(!orderedSession.tailIncomplete, "T05 手动底栏跳过自动补回及提示")

    let limitCapture = FakeCapture()
    limitCapture.suspendsStop = true
    let limitSession = StitchSession(
        appName: "Test", windowTitle: "Tail limit", capture: limitCapture, maxTotalHeight: 680)
    limitSession.beginCapture(bottom: 1, left: 1, right: 1)
    let limitStart = Task { await limitSession.start() }
    limitCapture.yield(CapturedFrame(image: first))
    check(await waitUntil { limitSession.totalHeight == 599 }, "高度上限夹具首帧已消费")
    let finishAtLimit = Task {
        limitCapture.yield(CapturedFrame(image: second))
        limitCapture.yield(CapturedFrame(image: third))
        await limitSession.finish()
    }
    check(await waitUntil { limitCapture.stopCount == 1 }, "高度上限只停止一次")
    limitCapture.resumeStop()
    await finishAtLimit.value
    await limitStart.value
    check(limitSession.state == .finished(.heightLimit), "边界尾帧触发高度上限后保留正确结束原因")
    check(limitSession.appendedCount == 1 && limitSession.totalHeight == 654, "超限尾帧之前的有效尾帧保留")
    check(limitSession.canExport, "高度上限后此前已验证内容可导出")
    check(limitCapture.stopCount == 1, "尾帧触发高度上限不会重复停止流")

    let repeatCapture = FakeCapture()
    repeatCapture.suspendsStop = true
    let repeatSession = StitchSession(appName: "Test", windowTitle: "Repeat", capture: repeatCapture)
    repeatSession.beginCapture()
    let repeatStart = Task { await repeatSession.start() }
    repeatCapture.yield(CapturedFrame(image: makeImage(width: 100, height: 80)))
    check(await waitUntil { repeatSession.totalHeight > 0 }, "重复结束夹具首帧已消费")
    let firstFinish = Task { await repeatSession.finish() }
    check(await waitUntil { repeatCapture.stopCount == 1 }, "并发结束首个请求停止流")
    await repeatSession.finish()
    check(repeatCapture.stopCount == 1, "重复结束只执行一次 stop")
    repeatCapture.resumeStop()
    await firstFinish.value
    repeatCapture.closeFrames()
    await repeatStart.value
    check(repeatSession.state == .finished(.user), "重复结束后仅形成一个正常终态")

    let startupCapture = FakeCapture()
    startupCapture.suspendsStartup = true
    startupCapture.suspendsStop = true
    let startupSession = StitchSession(appName: "Test", windowTitle: "Cancel", capture: startupCapture)
    let startupTask = Task { await startupSession.start() }
    check(await waitUntil { startupCapture.hasParkedStartup }, "启动挂起夹具已进入 start")
    let cancelTask = Task { await startupSession.cancel() }
    check(await waitUntil { startupSession.state == .finishing }, "启动中取消先进入 finishing")
    check(startupSession.state == .finishing, "启动中取消在 stop 完成前保持 finishing")
    check(startupCapture.stopCount == 0, "启动完成前不会抢先 stop")
    startupCapture.resumeStartup()
    check(await waitUntil { startupCapture.stopCount == 1 }, "启动完成后请求停止底层流")
    startupCapture.yield(CapturedFrame(image: makeImage(width: 80, height: 60)))
    startupCapture.resumeStop()
    await cancelTask.value
    await startupTask.value
    startupCapture.yield(CapturedFrame(image: makeImage(width: 80, height: 60, seed: 9)))
    check(startupSession.state == .finished(.cancelled) && !startupSession.canExport, "取消后迟到帧不能改写终态或生成导出图")

    let startupErrorCapture = FakeCapture()
    startupErrorCapture.suspendsStartup = true
    startupErrorCapture.failsStartupAfterResume = true
    let startupErrorSession = StitchSession(
        appName: "Test", windowTitle: "Late start error", capture: startupErrorCapture)
    let startupErrorTask = Task { await startupErrorSession.start() }
    check(await waitUntil { startupErrorCapture.hasParkedStartup }, "迟到启动错误夹具已挂起")
    let cancelBeforeError = Task { await startupErrorSession.cancel() }
    check(await waitUntil { startupErrorSession.state == .finishing }, "启动错误返回前取消已进入 finishing")
    startupErrorCapture.resumeStartup()
    await cancelBeforeError.value
    await startupErrorTask.value
    check(startupErrorSession.state == .finished(.cancelled) && !startupErrorSession.canExport, "取消后的迟到启动错误不能改写终态")

    let retinaCapture = FakeCapture()
    let retinaSession = StitchSession(appName: "Test", windowTitle: "Retina", capture: retinaCapture)
    retinaSession.beginCapture()
    let retinaTask = Task { await retinaSession.start() }
    let initialRetina = FrameCapture.decode(
        makeSample(
            status: .complete, width: 100, height: 80, contentRect: CGRect(x: 0, y: 0, width: 50, height: 40),
            screenRect: CGRect(x: 0, y: 0, width: 50, height: 40)))!
    retinaCapture.yield(initialRetina)
    check(await waitUntil { retinaSession.totalHeight == 80 }, "Retina 首帧使用输出位图完成拼接")
    retinaCapture.yield(FrameCapture.decode(makeSample(status: .complete, width: 100, height: 80, contentRect: nil))!)
    let consumedMissing = await waitUntil { retinaSession.state != .capturing || retinaSession.discardedCount == 1 }
    check(consumedMissing && retinaSession.discardedCount == 1, "Retina 已消费暂缺尺寸附件的静止帧")
    retinaCapture.yield(
        FrameCapture.decode(
            makeSample(
                status: .complete, width: 100, height: 80, contentRect: CGRect(x: 0, y: 0, width: 50, height: 40),
                screenRect: CGRect(x: 0, y: 0, width: 50, height: 40)))!)
    let consumedRestored = await waitUntil { retinaSession.state != .capturing || retinaSession.discardedCount == 2 }
    check(consumedRestored && retinaSession.discardedCount == 2, "Retina 已消费尺寸附件恢复的静止帧")
    await retinaSession.finish()
    retinaCapture.closeFrames()
    await retinaTask.value
    check(retinaSession.state == .finished(.user) && retinaSession.canExport, "Retina 尺寸附件暂缺后恢复仍可导出")

    let missingFirstCapture = FakeCapture()
    let missingFirstSession = StitchSession(
        appName: "Test", windowTitle: "Missing first rect", capture: missingFirstCapture)
    missingFirstSession.beginCapture()
    let missingFirstTask = Task { await missingFirstSession.start() }
    missingFirstCapture.yield(
        FrameCapture.decode(makeSample(status: .complete, width: 100, height: 80, contentRect: nil))!)
    check(await waitUntil { missingFirstSession.totalHeight == 80 }, "缺少尺寸附件的首帧已消费")
    missingFirstCapture.yield(
        FrameCapture.decode(
            makeSample(
                status: .complete, width: 100, height: 80, contentRect: CGRect(x: 0, y: 0, width: 50, height: 40),
                screenRect: CGRect(x: 0, y: 0, width: 50, height: 40)))!)
    let consumedAfterMissingFirst = await waitUntil {
        missingFirstSession.state != .capturing || missingFirstSession.discardedCount == 1
    }
    check(consumedAfterMissingFirst && missingFirstSession.discardedCount == 1, "首帧缺失尺寸附件后消费恢复帧")
    await missingFirstSession.finish()
    missingFirstCapture.closeFrames()
    await missingFirstTask.value
    if missingFirstSession.state != .finished(.user) {
        print("  缺附件首帧后的状态 \(missingFirstSession.state.statusText)，高度 \(missingFirstSession.totalHeight)")
    }
    check(missingFirstSession.state == .finished(.user) && missingFirstSession.canExport, "首帧 Retina 尺寸附件缺失后恢复不误报")

    let resizeCapture = FakeCapture()
    let resizeSession = StitchSession(appName: "Test", windowTitle: "Resize", capture: resizeCapture)
    resizeSession.beginCapture()
    let resizeTask = Task { await resizeSession.start() }
    resizeCapture.yield(
        FrameCapture.decode(
            makeSample(
                status: .complete, width: 100, height: 80, contentRect: CGRect(x: 0, y: 0, width: 50, height: 40),
                screenRect: CGRect(x: 0, y: 0, width: 50, height: 40)))!)
    check(await waitUntil { resizeSession.totalHeight == 80 }, "resize 夹具首帧已消费")
    resizeCapture.yield(
        FrameCapture.decode(
            makeSample(
                status: .complete, width: 100, height: 80, contentRect: CGRect(x: 0, y: 0, width: 50, height: 40),
                screenRect: CGRect(x: 0, y: 0, width: 60, height: 40)))!)
    check(
        await waitUntil {
            if case .failed(.frameSizeChanged(50, 40, 60, 40)) = resizeSession.state { true } else { false }
        }, "位图不变而真实窗口矩形变化时报告精确 resize")
    resizeCapture.closeFrames()
    await resizeTask.value

    let bitmapCapture = FakeCapture()
    let bitmapSession = StitchSession(appName: "Test", windowTitle: "Bitmap resize", capture: bitmapCapture)
    bitmapSession.skipSetup()
    let bitmapTask = Task { await bitmapSession.start() }
    bitmapCapture.yield(CapturedFrame(image: makeImage(width: 100, height: 80), contentWidth: 50, contentHeight: 40))
    check(await waitUntil { bitmapSession.totalHeight == 80 }, "位图尺寸夹具首帧已消费")
    bitmapCapture.yield(CapturedFrame(image: makeImage(width: 102, height: 80), contentWidth: 50, contentHeight: 40))
    check(
        await waitUntil {
            if case .failed(let reason) = bitmapSession.state {
                return reason.message.contains("捕获位图尺寸发生变化")
            }
            return false
        }, "窗口点尺寸不变时独立报告输出位图变化")
    bitmapCapture.closeFrames()
    await bitmapTask.value

    let failureCapture = FakeCapture()
    let failureSession = StitchSession(appName: "Test", windowTitle: "Failure", capture: failureCapture)
    let failureTask = Task { await failureSession.start() }
    failureCapture.closeFrames()
    await failureTask.value
    check(!failureSession.isAwaitingSetup, "终态失败时退出待设置界面")
    check({ if case .failed(.streamEnded) = failureSession.state { true } else { false } }(), "首帧缺失失败态保留实际原因")
    check(!failureSession.canExport, "首帧缺失失败不显示导出入口")
    check(failureSession.presentationPhase == .failed, "首帧缺失终态派生为失败恢复")

    let noFramesCapture = FakeCapture()
    noFramesCapture.suspendsStop = true
    let noFramesSession = StitchSession(appName: "Test", windowTitle: "No frames", capture: noFramesCapture)
    noFramesSession.skipSetup()
    let noFramesTask = Task { await noFramesSession.start() }
    check(await waitUntil { noFramesSession.state == .capturing }, "快速结束夹具已启动采集流")
    let finishWithoutFrames = Task { await noFramesSession.finish() }
    let reachedStop = await waitUntil { noFramesCapture.stopCount == 1 }
    check(reachedStop, "无帧快速结束进入唯一的 stop")
    if !reachedStop {
        noFramesCapture.suspendsStop = false
        noFramesCapture.closeFrames()
    }
    check(
        noFramesSession.state == .finishing && noFramesSession.presentationPhase == .finishing
            && noFramesSession.preview == nil && !noFramesSession.canExport,
        "无预览快速结束保持收尾忙态且没有导出入口"
    )
    noFramesCapture.resumeStop()
    await finishWithoutFrames.value
    await noFramesTask.value
    check(
        noFramesSession.state == .failed(.noFrames)
            && noFramesSession.presentationPhase == .failed && !noFramesSession.canExport,
        "快速结束没有收到帧时进入无帧失败恢复"
    )
}

await runCaptureSessionTests()
await runFixedRegionHeightTests()

if failures == 0 {
    print("ALL CAPTURE LIFECYCLE TESTS PASSED")
    exit(0)
} else {
    print("\(failures) 项失败")
    exit(1)
}
