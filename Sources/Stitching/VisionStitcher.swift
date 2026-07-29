import CoreGraphics
import Vision

/// 相邻帧平移测量结果
public struct ShiftMeasurement: Sendable {
    /// 垂直位移（像素）。正值 = 用户向下滚动，current 底部露出新内容
    public let dy: Double
    /// 水平位移（像素），正常滚动应接近 0
    public let dx: Double
    /// Vision 配准置信度（0~1）
    public let confidence: Float
}

public enum StitchError: Error {
    /// Vision 配准未产生结果（极端情况：全黑/全白帧等）
    case registrationFailed
}

/// 无状态平移测量器：VNTranslationalImageRegistrationRequest 封装
///
/// 已知特性（合成序列单测实测）：水平等距周期结构（如等宽分栏线）可能使 dx 锁定到
/// 相邻周期（误差恰为间距倍数），dy 不受影响；拼接只消费 dy，天然免疫此类歧义。
public enum TranslationMeasurer {
    /// 测量 previous → current 的平移量。
    /// 约定：handler 载 previous（浮动图），request 靶向 current（目标图），
    /// alignmentTransform 将浮动图对齐到目标图；实测 ty 取负才是新增内容高度。
    public static func measure(previous: CGImage, current: CGImage) throws -> ShiftMeasurement {
        let request = VNTranslationalImageRegistrationRequest(targetedCGImage: current)
        let handler = VNImageRequestHandler(cgImage: previous, options: [:])
        try handler.perform([request])
        guard let observation = request.results?.first as? VNImageTranslationAlignmentObservation else {
            throw StitchError.registrationFailed
        }
        let t = observation.alignmentTransform
        return ShiftMeasurement(dy: -Double(t.ty), dx: Double(t.tx), confidence: observation.confidence)
    }

    /// 重叠区像素校验：位移 dy 时两帧的重叠区为 previous[dy..<H] 与 current[0..<H-dy]，
    /// 从中取 s = min(dy, H-dy) 行逐像素比对（previous[dy..<dy+s] vs current[0..<s]）。
    /// 周期性内容（列表行、段落）可能使配准锁错位移倍数且置信度仍为 1.0；
    /// 错位一个周期时内容只是「相似」而非「一致」，逐像素比对可识别。
    /// 抽样中间 80% 列（避开滚动条/边缘），容忍亚像素抗锯齿噪声。
    /// 注意：CGImage 裁剪共享原始缓冲，裸索引 dataProvider 数据不可靠，须先绘制到紧凑缓冲。
    public static func verifyOverlap(previous: CGImage, current: CGImage, dy: Int, tolerance: Double = 20) -> Bool {
        guard dy > 0, dy < previous.height, dy < current.height,
              previous.width == current.width else { return false }
        let width = previous.width
        let sampleHeight = min(dy, previous.height - dy, current.height - dy)
        guard sampleHeight > 0,
              let prevStrip = previous.cropping(to: CGRect(x: 0, y: dy, width: width, height: sampleHeight)),
              let currStrip = current.cropping(to: CGRect(x: 0, y: 0, width: width, height: sampleHeight)),
              let prevData = tightPixels(prevStrip),
              let currData = tightPixels(currStrip) else { return false }

        let bpr = width * 4
        let xStart = width / 10, xEnd = width * 9 / 10
        guard xEnd > xStart else { return false }

        var total = 0.0
        var count = 0
        // 隔行隔列抽样，控制开销
        for row in stride(from: 0, to: sampleHeight, by: 3) {
            let rowOffset = row * bpr
            for x in stride(from: xStart, to: xEnd, by: 3) {
                let i = rowOffset + x * 4
                for ch in 0..<3 { // 忽略 alpha
                    total += abs(Double(prevData[i + ch]) - Double(currData[i + ch]))
                    count += 1
                }
            }
        }
        guard count > 0 else { return false }
        return total / Double(count) <= tolerance
    }

    /// 实测底部静态边距高度：从帧底向上，统计两帧间逐像素几乎不变的连续行数。
    /// 背景：Arc 系浏览器等窗口的 webview 是内嵌卡片，窗口底部有一圈不随内容滚动的
    /// 静态边距/圆角；若把「帧底部 dy 行」当新内容，静态边距会被反复拼进长图（横纹），
    /// 真正的内容行被切走。拼接应取静态边距之上的 dy 行。
    /// 纯白/纯色的内容行也可能被判为静态，但只要逐对帧测量口径一致，
    /// 接缝位置随之平移，不影响连续性；maxHeight 封顶防极端情况。
    public static func measureStaticBottom(previous: CGImage, current: CGImage, maxHeight: Int, tolerance: Double = 8) -> Int {
        guard previous.width == current.width, previous.height == current.height,
              let prevData = tightPixels(previous),
              let currData = tightPixels(current) else { return 0 }
        let width = previous.width, height = previous.height
        let bpr = width * 4
        var margin = 0
        for row in stride(from: height - 1, to: height - 1 - min(maxHeight, height), by: -1) {
            var total = 0.0
            var count = 0
            for x in stride(from: 0, to: width, by: 8) {
                let i = row * bpr + x * 4
                for ch in 0..<3 {
                    total += abs(Double(prevData[i + ch]) - Double(currData[i + ch]))
                    count += 1
                }
            }
            guard count > 0, total / Double(count) <= tolerance else { break }
            margin += 1
        }
        return margin
    }

    /// 把图像绘制到紧凑 RGBA 缓冲（消除裁剪共享缓冲/颜色布局差异）
    public static func tightPixels(_ image: CGImage) -> Data? {
        let bpr = image.width * 4
        var data = Data(count: bpr * image.height)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: image.width,
                      height: image.height,
                      bitsPerComponent: 8,
                      bytesPerRow: bpr,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        return drawn ? data : nil
    }
}

/// 一次 appendFrame 的结果
public enum StitchEvent: Sendable, Equatable {
    /// 首帧，直接作为长图起点
    case firstFrame(height: Int)
    /// 有效滚动，已把 current 底部 newPixels 像素追加到长图
    case appended(newPixels: Int, confidence: Float)
    /// 未追加：dy 不足（静止、向上滚动或疑似到底）、超出重叠范围或触及高度上限
    case discarded(dy: Double)
    /// 未追加：配准置信度低于阈值，不静默产出错图（等下一帧重试）
    case lowConfidence(dy: Double, confidence: Float)
    /// 未追加：重叠区像素校验失败（疑似周期内容锁错位移），不静默产出错图
    case verificationFailed(dy: Double)
    /// 已达长图高度上限，应结束捕获
    case limitReached(totalHeight: Int)
}

/// M4 主引擎：逐帧接收画面，Vision 配准测量位移，追加新区域拼出长图。
/// 画布增量绘制（容量倍增，追加摊销 O(1)），长图不会随长度变慢；
/// 另维护一张小尺寸预览画布，供 UI 廉价刷新。
public final class VisionStitcher {
    /// 低于此置信度不追加（PLAN：confidence 低时标记警告，不静默产出错图）
    public var confidenceThreshold: Float = 0.5
    /// 位移低于此像素数视为未滚动/到底
    public var minShift: Double = 1.0
    /// 长图高度上限（像素），防内存失控
    public var maxTotalHeight = 40000
    /// 预览画布宽度（像素）
    public var previewWidth = 480

    private var lastFrame: CGImage?
    private var width = 0

    // 全分辨率画布：内容顶对齐（CG 坐标原点在左下，顶部 = 高 y 处）
    private var canvas: CGContext?
    private var capacity = 0
    public private(set) var usedHeight = 0

    // 预览画布（同布局，缩放绘制）
    private var previewCanvas: CGContext?
    private var previewCapacity = 0
    private var previewUsed = 0
    private var previewScale = 1.0

    /// 累计亚像素位移：逐缝取整会随机游走漂移，累计后取整则总长始终贴近真实位移
    private var cumulativeShift = 0.0

    public private(set) var segmentCount = 0
    public var frameCount: Int { segmentCount }

    public init() {}

    /// 送入一帧；返回本次处理结果
    public func appendFrame(_ frame: CGImage) throws -> StitchEvent {
        guard let previous = lastFrame, previous.width == frame.width else {
            startSession(with: frame)
            return .firstFrame(height: frame.height)
        }

        let m = try TranslationMeasurer.measure(previous: previous, current: frame)

        guard m.dy >= minShift else {
            return .discarded(dy: m.dy)
        }
        // 位移接近/超过帧高 = 两帧无重叠，无法可靠配准
        guard m.dy < Double(frame.height) * 0.95 else {
            return .discarded(dy: m.dy)
        }
        guard m.confidence >= confidenceThreshold else {
            // 不更新 lastFrame：下一帧与同一基准重测，位移更大更容易过阈值
            return .lowConfidence(dy: m.dy, confidence: m.confidence)
        }

        // 亚像素累计：总长 = 首帧高 + round(累计位移)，每缝误差 ≤0.5px 且不漂移
        let proposedCumulative = cumulativeShift + m.dy
        let newPixels = Int((Double(frame.height) + proposedCumulative).rounded()) - usedHeight
        guard newPixels >= 1 else {
            return .discarded(dy: m.dy)
        }
        guard usedHeight + newPixels <= maxTotalHeight else {
            return .limitReached(totalHeight: usedHeight)
        }
        guard TranslationMeasurer.verifyOverlap(previous: previous, current: frame, dy: newPixels) else {
            return .verificationFailed(dy: m.dy)
        }

        // 新内容 = 底部静态边距之上的 newPixels 行（边距不随内容滚动，取帧底会重复拼入）
        let staticBottom = TranslationMeasurer.measureStaticBottom(
            previous: previous, current: frame, maxHeight: frame.height / 4
        )
        let stripTop = frame.height - staticBottom - newPixels
        guard stripTop >= 0 else {
            return .discarded(dy: m.dy)
        }
        let stripRect = CGRect(x: 0, y: stripTop, width: frame.width, height: newPixels)
        guard let strip = frame.cropping(to: stripRect) else {
            throw StitchError.registrationFailed
        }
        growIfNeeded(additionalHeight: newPixels)
        appendStrip(strip)
        usedHeight += newPixels
        previewUsed += previewHeight(for: newPixels)

        cumulativeShift = proposedCumulative
        lastFrame = frame
        segmentCount += 1
        return .appended(newPixels: newPixels, confidence: m.confidence)
    }

    /// 当前拼出的长图（无任何帧时为 nil）。一次性拷贝，长图时开销大，仅结束时调用
    public func stitchedImage() -> CGImage? {
        cropUsed(from: canvas, capacity: capacity, used: usedHeight)
    }

    /// 小尺寸预览图（廉价，可随帧刷新）
    public func previewImage() -> CGImage? {
        cropUsed(from: previewCanvas, capacity: previewCapacity, used: previewUsed)
    }

    public func reset() {
        lastFrame = nil
        canvas = nil
        previewCanvas = nil
        capacity = 0
        previewCapacity = 0
        usedHeight = 0
        previewUsed = 0
        cumulativeShift = 0
        segmentCount = 0
    }

    // MARK: - 画布管理

    private func startSession(with frame: CGImage) {
        width = frame.width
        capacity = max(frame.height * 2, 4096)
        canvas = Self.makeCanvas(width: width, capacity: capacity, like: frame)

        previewScale = min(1.0, Double(previewWidth) / Double(width))
        let pWidth = max(1, Int((Double(width) * previewScale).rounded()))
        previewCapacity = Int((Double(capacity) * previewScale).rounded()) + 1
        previewCanvas = Self.makeCanvas(width: pWidth, capacity: previewCapacity, like: frame)

        appendStrip(frame)
        usedHeight = frame.height
        previewUsed = previewHeight(for: frame.height)
        lastFrame = frame
        segmentCount = 1
    }

    private func appendStrip(_ strip: CGImage) {
        // 绘制坐标规则（探针实测，勿凭直觉改动）：
        // 1. draw(_:in:) 把图像第 0 行画在 rect.maxY 侧（CG 左下原点系里图像是正的）
        // 2. makeImage 的数据行序与缓冲相反（上下翻转）
        // 叠加效果：strip 从 capacity 顶部（高 y）向下堆放 + 裁剪 (0,0,w,used) = 正立长图
        if let canvas {
            canvas.draw(strip, in: CGRect(x: 0, y: capacity - usedHeight - strip.height,
                                          width: strip.width, height: strip.height))
        }
        if let previewCanvas {
            let pHeight = previewHeight(for: strip.height)
            previewCanvas.draw(strip, in: CGRect(x: 0, y: previewCapacity - previewUsed - pHeight,
                                                 width: previewCanvas.width, height: pHeight))
        }
    }

    /// 容量不足时倍增画布，旧内容保持顶对齐拷贝进新画布（摊销 O(n)）
    private func growIfNeeded(additionalHeight: Int) {
        if usedHeight + additionalHeight > capacity, let canvas {
            let newCapacity = max(capacity * 2, usedHeight + additionalHeight)
            let newCanvas = Self.makeCanvas(width: width, capacity: newCapacity, like: lastFrame!)
            if let old = canvas.makeImage(), let newCanvas {
                newCanvas.draw(old, in: CGRect(x: 0, y: newCapacity - capacity, width: width, height: capacity))
            }
            self.canvas = newCanvas
            capacity = newCapacity
        }
        let pAdditional = previewHeight(for: additionalHeight)
        if previewUsed + pAdditional > previewCapacity, let previewCanvas {
            let newPCapacity = max(previewCapacity * 2, previewUsed + pAdditional)
            let pWidth = previewCanvas.width
            let newPCanvas = Self.makeCanvas(width: pWidth, capacity: newPCapacity, like: lastFrame!)
            if let old = previewCanvas.makeImage(), let newPCanvas {
                newPCanvas.draw(old, in: CGRect(x: 0, y: newPCapacity - previewCapacity,
                                                width: pWidth, height: previewCapacity))
            }
            self.previewCanvas = newPCanvas
            previewCapacity = newPCapacity
        }
    }

    private func previewHeight(for pixelHeight: Int) -> Int {
        max(1, Int((Double(pixelHeight) * previewScale).rounded()))
    }

    private static func makeCanvas(width: Int, capacity: Int, like frame: CGImage) -> CGContext? {
        CGContext(
            data: nil,
            width: width,
            height: capacity,
            bitsPerComponent: frame.bitsPerComponent,
            bytesPerRow: 0,
            space: frame.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: frame.bitmapInfo.rawValue
        )
    }

    private func cropUsed(from context: CGContext?, capacity: Int, used: Int) -> CGImage? {
        guard let context, used > 0, let full = context.makeImage() else { return nil }
        return full.cropping(to: CGRect(x: 0, y: 0, width: context.width, height: used))
    }
}
