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

    /// 公开初始化器：Vision 测量之外的路径（验收通道单测、外部注入测量值）也可构造
    public init(dy: Double, dx: Double, confidence: Float) {
        self.dy = dy
        self.dx = dx
        self.confidence = confidence
    }
}

public enum StitchError: Error {
    /// Vision 配准未产生结果（极端情况：全黑/全白帧等）
    case registrationFailed
    /// 画布或拷贝旧画布所需的图像无法创建。
    case canvasAllocationFailed
    case firstFrameExceedsHeightLimit(limit: Int)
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

    /// 固定工具栏、侧栏或页面背景压过滚动内容时，只保留同坐标发生变化的像素再配准。
    /// 两帧中同一运动元素会分别在旧、新位置留下差异，因此仍保有平移特征；完全静止的
    /// 窗口装饰则替换为两组弱且不相关的纹理，不再把 Vision 锁在 dy=0。
    public static func measureMovingContent(
        previous: CGImage,
        current: CGImage,
        staticTolerance: Int = 0,
        maximumProbeWidth: Int = 128
    ) throws -> ShiftMeasurement {
        try measureMovingContent(
            previous: previous,
            current: current,
            staticTolerance: staticTolerance,
            maximumProbeWidth: maximumProbeWidth,
            preservesSourceRows: false
        )
    }

    fileprivate static func measureMovingContent(
        previous: CGImage,
        current: CGImage,
        staticTolerance: Int = 0,
        maximumProbeWidth: Int,
        preservesSourceRows: Bool
    ) throws -> ShiftMeasurement {
        guard previous.width == current.width,
            previous.height == current.height,
            staticTolerance >= 0,
            maximumProbeWidth > 0
        else {
            throw StitchError.registrationFailed
        }
        let probeWidth = min(previous.width, maximumProbeWidth)
        // 精测保留源行，避免纵向缩放量化误差累积到接缝。
        let probeHeight =
            preservesSourceRows
            ? previous.height
            : max(
                1,
                Int(
                    (Double(previous.height) * Double(probeWidth) / Double(previous.width))
                        .rounded()
                )
            )
        guard let probePrevious = resized(previous, width: probeWidth, height: probeHeight),
            let probeCurrent = resized(current, width: probeWidth, height: probeHeight),
            let previousData = tightPixels(probePrevious),
            let currentData = tightPixels(probeCurrent)
        else {
            throw StitchError.registrationFailed
        }

        var maskedPrevious = Array(previousData)
        var maskedCurrent = Array(currentData)
        var minX = probeWidth
        var minY = probeHeight
        var maxX = -1
        var maxY = -1
        for index in stride(from: 0, to: maskedPrevious.count, by: 4) {
            var difference = 0
            for channel in 0..<3 {
                difference += abs(
                    Int(maskedPrevious[index + channel])
                        - Int(maskedCurrent[index + channel])
                )
            }
            if difference <= staticTolerance * 3 {
                let pixel = index / 4
                let previousNoise = UInt8((pixel * 31 + 17) % 7)
                let currentNoise = UInt8((pixel * 47 + 29) % 7)
                for channel in 0..<3 {
                    maskedPrevious[index + channel] = previousNoise
                    maskedCurrent[index + channel] = currentNoise
                }
            } else {
                let pixel = index / 4
                let x = pixel % probeWidth
                let y = pixel / probeWidth
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
            maskedPrevious[index + 3] = 255
            maskedCurrent[index + 3] = 255
        }

        guard maxX >= minX, maxY >= minY else {
            throw StitchError.registrationFailed
        }
        guard
            let previousImage = image(
                fromTightPixels: maskedPrevious,
                width: probeWidth,
                height: probeHeight
            ),
            let currentImage = image(
                fromTightPixels: maskedCurrent,
                width: probeWidth,
                height: probeHeight
            )
        else {
            throw StitchError.registrationFailed
        }
        let motionRect = CGRect(
            x: minX,
            y: minY,
            width: maxX - minX + 1,
            height: maxY - minY + 1
        )
        guard motionRect.width >= 8,
            motionRect.height >= 8,
            let croppedPrevious = previousImage.cropping(to: motionRect),
            let croppedCurrent = currentImage.cropping(to: motionRect)
        else {
            throw StitchError.registrationFailed
        }
        let measurement = try measure(previous: croppedPrevious, current: croppedCurrent)
        return ShiftMeasurement(
            dy: measurement.dy * Double(previous.height) / Double(probeHeight),
            dx: measurement.dx * Double(previous.width) / Double(probeWidth),
            confidence: measurement.confidence
        )
    }

    /// 重叠区像素校验：位移 dy 时两帧的重叠区为 previous[dy..<H] 与 current[0..<H-dy]，
    /// 从中取 s = min(dy, H-dy) 行逐像素比对（previous[dy..<dy+s] vs current[0..<s]）。
    /// 周期性内容（列表行、段落）可能使配准锁错位移倍数且置信度仍为 1.0；
    /// 错位一个周期时内容只是「相似」而非「一致」，逐像素比对可识别。
    /// 抽样中间 80% 列（避开滚动条/边缘），容忍亚像素抗锯齿噪声。
    /// excluding 提供当前帧的持续动态图块（视频/GIF），抽样时按当前帧坐标跳过。
    /// 若整片采样区都被冻结，则没有稳定内容可校验，安全失败——
    /// 纯噪声帧上 Vision 也会给出高置信度假位移（实测 confidence 1.0、dy 随意），
    /// 不能放行；极端动态占比由 VisionStitcher 的 maxDynamicFraction 守卫处理。
    /// 注意：CGImage 裁剪共享原始缓冲，裸索引 dataProvider 数据不可靠，须先绘制到紧凑缓冲。
    public static func verifyOverlap(
        previous: CGImage,
        current: CGImage,
        dy: Int,
        tolerance: Double = 20,
        excluding currentTracker: DynamicRegionTracker? = nil
    ) -> Bool {
        guard dy > 0, dy < previous.height, dy < current.height,
            previous.width == current.width
        else { return false }
        let width = previous.width
        let sampleHeight = min(dy, previous.height - dy, current.height - dy)
        guard sampleHeight > 0,
            let prevStrip = previous.cropping(to: CGRect(x: 0, y: dy, width: width, height: sampleHeight)),
            let currStrip = current.cropping(to: CGRect(x: 0, y: 0, width: width, height: sampleHeight)),
            let prevData = tightPixels(prevStrip),
            let currData = tightPixels(currStrip)
        else { return false }

        let bpr = width * 4
        let xStart = width / 10
        let xEnd = width * 9 / 10
        guard xEnd > xStart else { return false }

        var total = 0.0
        var count = 0
        // 隔行隔列抽样，控制开销
        for row in stride(from: 0, to: sampleHeight, by: 3) {
            let rowOffset = row * bpr
            for x in stride(from: xStart, to: xEnd, by: 3) {
                if let currentTracker, currentTracker.isFrozen(x: x, y: row) {
                    continue
                }
                let i = rowOffset + x * 4
                for ch in 0..<3 {  // 忽略 alpha
                    total += abs(Double(prevData[i + ch]) - Double(currData[i + ch]))
                    count += 1
                }
            }
        }
        guard count > 0 else { return false }
        return total / Double(count) <= tolerance
    }

    /// 对齐误差统计：整体平均误差与横向分段最大平均误差。
    /// 重采样流（iPhone 镜像等插值+压缩内容）的对齐误差均匀分布（regionMax/mean ≈ 1）；
    /// 周期内容误匹配的误差集中在纹理带（regionMax 显著大于 mean），借此区分。
    public struct AlignedErrorStats: Sendable {
        public let mean: Double
        public let regionMax: Double
    }

    /// 与 verifyOverlap 相同的抽样口径（中间 80% 列、隔行隔列），但覆盖整个重叠区
    /// （previous[dy..<H] vs current[0..<H-dy]）而非仅 dy 行——小 dy 时 dy 行样本
    /// 只落在帧顶局部内容。dy 为 0 时统计同坐标误差，作为静止基线。
    public static func alignedErrorStats(
        previous: CGImage,
        current: CGImage,
        dy: Int,
        regions: Int = 3
    ) -> AlignedErrorStats? {
        guard dy >= 0, dy < previous.height, dy < current.height,
            previous.width == current.width, regions > 0
        else { return nil }
        let width = previous.width
        let sampleHeight = min(previous.height - dy, current.height)
        guard sampleHeight > 0,
            let prevStrip = previous.cropping(to: CGRect(x: 0, y: dy, width: width, height: sampleHeight)),
            let currStrip = current.cropping(to: CGRect(x: 0, y: 0, width: width, height: sampleHeight)),
            let prevData = tightPixels(prevStrip),
            let currData = tightPixels(currStrip)
        else { return nil }

        let bpr = width * 4
        let xStart = width / 10
        let xEnd = width * 9 / 10
        guard xEnd > xStart else { return nil }

        let regionHeight = max(1, sampleHeight / regions)
        var totals = [Double](repeating: 0, count: regions)
        var counts = [Int](repeating: 0, count: regions)
        for row in stride(from: 0, to: sampleHeight, by: 3) {
            let region = min(row / regionHeight, regions - 1)
            let rowOffset = row * bpr
            for x in stride(from: xStart, to: xEnd, by: 3) {
                let i = rowOffset + x * 4
                for ch in 0..<3 {
                    totals[region] += abs(Double(prevData[i + ch]) - Double(currData[i + ch]))
                    counts[region] += 1
                }
            }
        }
        var total = 0.0
        var count = 0
        var regionMax = 0.0
        for region in 0..<regions where counts[region] > 0 {
            let mean = totals[region] / Double(counts[region])
            regionMax = max(regionMax, mean)
            total += totals[region]
            count += counts[region]
        }
        guard count > 0 else { return nil }
        return AlignedErrorStats(mean: total / Double(count), regionMax: regionMax)
    }

    /// 周期锁定探针结果：基准位移与 [1, dy) 内最优候选位移的对齐误差
    public struct PeriodLockProbe: Sendable {
        /// measured dy 处的对齐误差
        public let baseError: Double
        /// [1, dy) 内误差最小的候选位移
        public let bestDY: Int
        /// 最优候选的对齐误差
        public let bestError: Double
    }

    /// 周期锁定探针：在 [1, dy) 内扫描候选位移的对齐误差。
    /// 页面内容以固定周期自相似（门店卡片列表等）时，Vision 可能越过真实小位移
    /// 锁到周期倍数；此时真实小位移处的对齐误差显著低于周期倍数处
    /// （真机 083213：err(15~19)≈16~18 vs err(391~470)≈51~53，比值 ~0.3）。
    /// 真实快速滚动则相反：更小的候选位移上误差都很高，扫描找不到更优点。
    /// 抽样口径与 alignedErrorStats 相同（中间 80% 列、行/列步长 3、全重叠区）；
    /// 各候选的重叠高度不同，但比较的是平均误差（与样本数无关），无总量偏差。
    /// 扫描分三段：小区间密扫（真实 dy 通常 <33，触发的离群 dy 恒 >96）+
    /// 大区间粗扫（步长 ~dy/16）+ 最优点附近逐像素细化（±粗扫步长）。
    public static func periodLockProbe(
        previous: CGImage,
        current: CGImage,
        dy: Int
    ) -> PeriodLockProbe? {
        guard dy > 1, dy < previous.height, dy < current.height,
            previous.width == current.width,
            previous.height == current.height,
            let prevData = tightPixels(previous),
            let currData = tightPixels(current)
        else { return nil }
        let width = previous.width
        let height = previous.height
        let bpr = width * 4
        let xStart = width / 10
        let xEnd = width * 9 / 10
        guard xEnd > xStart else { return nil }

        // 与 alignedErrorStats 同口径的全重叠平均绝对误差（不分段）
        func meanError(_ candidate: Int) -> Double? {
            let overlap = height - candidate
            guard overlap > 0 else { return nil }
            var total = 0.0
            var count = 0
            for row in stride(from: 0, to: overlap, by: 3) {
                let prevOffset = (row + candidate) * bpr
                let currOffset = row * bpr
                for x in stride(from: xStart, to: xEnd, by: 3) {
                    let i = x * 4
                    for ch in 0..<3 {
                        total += abs(
                            Double(prevData[prevOffset + i + ch])
                                - Double(currData[currOffset + i + ch])
                        )
                        count += 1
                    }
                }
            }
            guard count > 0 else { return nil }
            return total / Double(count)
        }

        guard let base = meanError(dy) else { return nil }
        var bestDY = -1
        var bestError = Double.greatestFiniteMagnitude
        // 小区间密扫：真实位移通常落在这里（触发阈值 96 远大于近期滚动速度）
        for candidate in 1...min(32, dy - 1) {
            if let error = meanError(candidate), error < bestError {
                bestError = error
                bestDY = candidate
            }
        }
        // 大区间粗扫
        let coarseStep = max(8, dy / 16)
        for candidate in stride(from: 33, to: dy, by: coarseStep) {
            if let error = meanError(candidate), error < bestError {
                bestError = error
                bestDY = candidate
            }
        }
        // 逐像素复核，避免相同奇偶性的候选跳过最佳对齐行。
        guard bestDY > 0 else { return nil }
        let refineLow = max(1, bestDY - coarseStep)
        let refineHigh = min(dy - 1, bestDY + coarseStep)
        for candidate in refineLow...refineHigh where candidate != bestDY {
            if let error = meanError(candidate), error < bestError {
                bestError = error
                bestDY = candidate
            }
        }
        return PeriodLockProbe(baseError: base, bestDY: bestDY, bestError: bestError)
    }

    /// 实测底部静态边距高度：从帧底向上，统计两帧间逐像素几乎不变的连续行数。
    /// 背景：Arc 系浏览器等窗口的 webview 是内嵌卡片，窗口底部有一圈不随内容滚动的
    /// 静态边距/圆角；若把「帧底部 dy 行」当新内容，静态边距会被反复拼进长图（横纹），
    /// 真正的内容行被切走。拼接应取静态边距之上的 dy 行。
    /// 注意：返回值恒 ≥ 真实边距——边距上方的均匀内容行（白色段落间距等）若在两帧
    /// 同坐标上恰好相近，也会被计入（真机实测单对值 8~53 波动）。调用方若用于接缝
    /// 定位，须自行做跨对稳定化（VisionStitcher 取历史最小值）；maxHeight 封顶防极端。
    public static func measureStaticBottom(previous: CGImage, current: CGImage, maxHeight: Int, tolerance: Double = 8)
        -> Int
    {
        measuredStaticBottom(previous: previous, current: current, maxHeight: maxHeight, tolerance: tolerance) ?? 0
    }

    private static func measuredStaticBottom(
        previous: CGImage, current: CGImage, maxHeight: Int, tolerance: Double
    ) -> Int? {
        guard previous.width == current.width, previous.height == current.height,
            let prevData = tightPixels(previous),
            let currData = tightPixels(current)
        else { return nil }
        let width = previous.width
        let height = previous.height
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

    /// 实测左/右静态列宽：比较「同屏坐标误差」与「按 dy 对齐后的滚动误差」。
    /// 固定侧栏/窗口边框在同屏坐标更稳定；滚动内容在 previous[y+dy] 与 current[y]
    /// 更一致。只从两侧向内取连续静态列，避免把页面内部固定元素误当作窗口边框。
    public static func measureStaticSides(
        previous: CGImage,
        current: CGImage,
        dy: Int,
        maxWidth: Int,
        motionAdvantage: Double = 1
    ) -> (left: Int, right: Int) {
        guard dy > 0, dy < previous.height,
            previous.width == current.width, previous.height == current.height,
            let prevData = tightPixels(previous),
            let currData = tightPixels(current)
        else { return (0, 0) }
        let width = previous.width
        let height = previous.height
        let bpr = width * 4
        func columnStatic(_ x: Int) -> Bool {
            var staticError = 0.0
            var motionError = 0.0
            var count = 0
            for y in stride(from: 0, to: height - dy, by: 8) {
                let currentIndex = y * bpr + x * 4
                let staticIndex = y * bpr + x * 4
                let motionIndex = (y + dy) * bpr + x * 4
                for ch in 0..<3 {
                    staticError += abs(Double(prevData[staticIndex + ch]) - Double(currData[currentIndex + ch]))
                    motionError += abs(Double(prevData[motionIndex + ch]) - Double(currData[currentIndex + ch]))
                    count += 1
                }
            }
            guard count > 0 else { return false }
            // 只有滚动对齐明显更好时才认定为内容列；空白/低纹理列宁可随固定栏裁掉。
            return motionError / Double(count) + motionAdvantage >= staticError / Double(count)
        }
        var left = 0
        while left < min(maxWidth, width), columnStatic(left) { left += 1 }
        var right = 0
        while right < min(maxWidth, width - left), columnStatic(width - 1 - right) { right += 1 }
        return (left, right)
    }

    /// 当页面自身带固定背景时，按列统计同坐标实际变化率来寻找左右固定区。
    /// 运动内容配准已确认存在垂直滚动，此时从边缘向内遇到第一列运动像素即可停止，
    /// 避免固定顶部/背景让传统“静止误差 vs 滚动误差”把正文也判成侧栏。
    public static func measureStaticSidesFromMotion(
        previous: CGImage,
        current: CGImage,
        maxWidth: Int,
        staticTolerance: Int = 0,
        minimumMovingFraction: Double = 0.01
    ) -> (left: Int, right: Int) {
        guard previous.width == current.width,
            previous.height == current.height,
            let previousData = tightPixels(previous),
            let currentData = tightPixels(current)
        else { return (0, 0) }
        let width = previous.width
        let height = previous.height
        let bytesPerRow = width * 4

        func columnMoves(_ x: Int) -> Bool {
            var moving = 0
            var sampled = 0
            for y in stride(from: 0, to: height, by: 4) {
                let index = y * bytesPerRow + x * 4
                var difference = 0
                for channel in 0..<3 {
                    difference += abs(
                        Int(previousData[index + channel])
                            - Int(currentData[index + channel])
                    )
                }
                if difference > staticTolerance * 3 {
                    moving += 1
                }
                sampled += 1
            }
            return sampled > 0 && Double(moving) / Double(sampled) >= minimumMovingFraction
        }

        var left = 0
        while left < min(maxWidth, width), !columnMoves(left) { left += 1 }
        var right = 0
        while right < min(maxWidth, width - left), !columnMoves(width - 1 - right) {
            right += 1
        }
        return (left, right)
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
                )
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        return drawn ? data : nil
    }

    private static func image(fromTightPixels bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    private static func resized(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard image.width != width || image.height != height else { return image }
        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

/// 一次 appendFrame 的结果
public enum StitchEvent: Sendable, Equatable {
    /// 首帧，直接作为长图起点
    case firstFrame(height: Int)
    /// 有效滚动，已把 current 底部 newPixels 像素追加到长图
    case appended(newPixels: Int, confidence: Float)
    /// 未追加：dy 接近 0（静止或疑似到底）、几何校准不足或没有新增像素
    case discarded(dy: Double)
    /// 未追加：出现明显反向位移；可能是向上滚动、快速滚动误匹配或动态内容干扰
    case unexpectedMotion(dy: Double)
    /// 未追加：滚动位移接近整帧，两帧缺少足够重叠区域
    case insufficientOverlap(dy: Double)
    /// 未追加：配准置信度低于阈值，不静默产出错图（等下一帧重试）
    case lowConfidence(dy: Double, confidence: Float)
    /// 未追加：重叠区像素校验失败（疑似周期内容锁错位移），不静默产出错图
    case verificationFailed(dy: Double)
    /// 未追加：持续动态区域（视频/GIF/大面积动画）占比过高，剩余稳定内容不足以
    /// 可靠配准；不产出错图，等画面稳定后自动恢复
    case unstableContent(dy: Double)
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
    /// 在实测静态底栏之上额外裁掉的安全区。浏览器链接预览、悬浮按钮和渐变层不一定
    /// 横跨整行，无法由连续静态行测量可靠识别；核心算法默认 0，保持纯图像序列完整。
    public var bottomSafetyInset = 0
    /// 是否自动裁掉不随页面滚动的左右固定栏（浏览器侧栏/窗口边框）。
    public var cropsStaticSides = false
    /// 最终长图是否恢复原窗口宽度，并把首帧左右固定栏各保留一次。
    /// 中间滚动区域仍单独配准，避免固定栏随每个 strip 重复出现。
    public var preservesStaticSides = false
    /// 用户手动指定固定区域时，最终长图是否包含这些区域。
    /// false（默认）：只输出活动区域；true：固定区域取首帧各拼一次
    /// （顶栏贴顶端、底栏贴底端、侧栏沿活动区两侧），后续滚动帧不再重复拼入。
    public var includeFixedRegions = false
    /// 静态栏检测边界向外回退的像素数，给滚动内容保留少量横向余量。
    public var staticSideContentPadding = 0
    /// 小于该宽度的静态边缘保留，避免把 1~4px 的普通内容边线误裁掉。
    public var minimumStaticSideWidth = 8
    /// 首次滚动达到该位移后再锁定裁剪几何；过小位移不足以区分静态栏与滚动内容。
    public var geometryCalibrationMinShift = 8.0
    /// 持续动态区域（视频/GIF/大面积动画）冻结占比超过该值时，认为剩余稳定内容
    /// 不足以可靠配准，返回 .unstableContent 等待画面稳定，不产出错图。
    public var maxDynamicFraction = 0.7
    /// 重采样流（iPhone 镜像等）验收通道：插值重建 + 压缩噪声使逐像素校验对该类
    /// 内容本质不可用（真机：confidence 1.0、dy 稳定、对齐误差 ~32 且空间均匀）。
    /// 满足以下全部条件时信任 Vision dy 追加：高置信度、几乎无水平漂移、
    /// 对齐误差有界且空间均匀（周期误匹配的误差是结构化集中的，借此区分）。
    public var acceptsResampledStream = true
    public var resampledStreamMinConfidence: Float = 0.9
    public var resampledStreamMaxMeanError = 60.0
    public var resampledStreamUniformity = 1.5
    /// 周期锁定探针（真机 083213 根因）：页面内容以固定周期自相似（门店卡片
    /// 列表等）时，Vision 可能越过真实小位移锁到周期倍数（真实 dy≈5~17 报
    /// 391~470，confidence 1.0），且周期内容在错误对齐下误差同样有界且均匀，
    /// 上述统计口径无法区分。仅对「离群大步长」触发：dy 超过绝对阈值与近期
    /// 追加速度中位数倍数中的较大者；扫描 [1, dy) 候选位移，最优候选误差
    /// ≤ periodLockErrorRatio × dy 处误差时判为周期锁定并拒绝追加。
    /// 真实快速滚动在更小候选上误差都高，探针找不到更优点，照常放行。
    public var rejectsPeriodLock = true
    public var periodLockMinStep = 96
    public var periodLockSpeedFactor = 4.0
    public var periodLockErrorRatio = 0.7
    /// 锁定记忆的重测容差：判锁定后，同一配准基准、dy 漂移在该值以内的重测
    /// 直接维持拒绝（真机 083213：Vision 对同一基准连续重测报 470/414，漂移 ≤1）
    public var periodLockRetestTolerance = 24

    /// 用户手动指定的固定栏边界（像素），优先级高于自动检测。
    /// nil 表示未指定，回退到 measureStaticSides / measureStaticBottom。
    public struct UserInsets: Sendable {
        public var top: Int = 0
        public var bottom: Int = 0
        public var left: Int = 0
        public var right: Int = 0
        public init(top: Int = 0, bottom: Int = 0, left: Int = 0, right: Int = 0) {
            self.top = top
            self.bottom = bottom
            self.left = left
            self.right = right
        }
        public var hasAny: Bool { top > 0 || bottom > 0 || left > 0 || right > 0 }
    }
    public var userDefinedInsets: UserInsets?

    /// 持续动态区域检测器；帧尺寸变化（几何锁定裁边等）时按新尺寸重建
    private var dynamicTracker: DynamicRegionTracker?
    private var trackerWidth = 0
    private var trackerHeight = 0

    /// 近期成功提交的位移（最多保留 8 次），供周期锁探针估计近期滚动速度
    private var recentShifts: [Int] = []
    /// 最近一次周期锁定记录（配准基准帧引用 + 锁定 dy）。拒绝后基准不变，
    /// Vision 对同一基准往往再次锁定同一周期倍数（083213：157/158 帧重测仍报
    /// 470），而重测帧对的误差分辨力随累计位移退化（错位趋近相邻周期，159 帧
    /// 探针放行）；记录后对同基准相近 dy 的重测直接维持拒绝。
    /// 追加成功或 reset 时清除。
    private var lastPeriodLock: (reference: ObjectIdentifier, dy: Int)?

    /// 两条配准路径共用的基准：首帧或最后一次成功追加的帧。
    private var committedFrame: CGImage?
    /// 上一次成功配准所用的前帧和整数位移，供结束时核对同一源行。
    private var tailReference: (frame: CGImage, dy: Int)?
    public private(set) var sourceWidth = 0
    private var cropLeft = 0
    private var cropRight = 0
    private var tailMotionColumns = 0..<0
    private var geometryLocked = false
    private var initialHeight = 0
    private var fullInitialFrame: CGImage?
    /// 用户手动指定模式下的未裁剪首帧原件，供 includeFixedRegions 合成固定区域
    private var uncroppedInitialFrame: CGImage?

    // 全分辨率画布：内容顶对齐（CG 坐标原点在左下，顶部 = 高 y 处）
    private var canvas: CGContext?
    /// 正文从首帧活动区顶端的源行 0 开始，画布高度即下一条待验证的源行。
    public private(set) var usedHeight = 0

    private var bodyHeightLimit: Int {
        guard includeFixedRegions, let insets = userDefinedInsets, insets.hasAny else { return maxTotalHeight }
        return maxTotalHeight - insets.top - insets.bottom
    }
    package var isAtHeightLimit: Bool { usedHeight == bodyHeightLimit }

    // 预览画布（同布局，缩放绘制）
    private var previewCanvas: CGContext?
    private var previewUsed = 0
    private var previewScale = 1.0

    /// 累计亚像素位移：逐缝取整会随机游走漂移，累计后取整则总长始终贴近真实位移
    private var cumulativeShift = 0.0

    /// 会话级稳定边距（历史最小值）。单对实测值恒 ≥ 真实边距——边距行像素严格静止
    /// 必然被计入，而上方均匀内容行（白色段落间距等）可能被 coincidentally 判为静态
    /// 造成高估（真机实测单对值在 8~53 间波动）；取最小值即收敛到真实边距。
    /// 只用来确定本帧正文末端，接缝起点始终锚定在已验证正文末端。
    private var stableMargin: Int?

    public private(set) var segmentCount = 0
    public var frameCount: Int { segmentCount }

    private let allocateCanvas: (Int, Int, CGImage) -> CGContext?

    public convenience init() {
        self.init(canvasAllocator: Self.makeCanvas)
    }

    package init(canvasAllocator: @escaping (Int, Int, CGImage) -> CGContext?) {
        allocateCanvas = canvasAllocator
    }

    /// 送入一帧；返回本次处理结果
    public func appendFrame(_ frame: CGImage) throws -> StitchEvent {
        // 用户手动指定固定区域：帧在进入配准前即裁到活动区域，
        // 避免静态顶/底栏把整帧配准锁零
        let uncroppedFrame = frame
        guard let frame = cropUserRegion(frame) else {
            throw StitchError.registrationFailed
        }
        guard let storedPrevious = committedFrame, frame.width == sourceWidth else {
            guard frame.height <= bodyHeightLimit else {
                throw StitchError.firstFrameExceedsHeightLimit(limit: maxTotalHeight)
            }
            if committedFrame != nil {
                let insets = userDefinedInsets
                reset()
                userDefinedInsets = insets
            }
            guard startSession(with: frame) else { throw StitchError.canvasAllocationFailed }
            committedFrame = frame
            sourceWidth = frame.width
            fullInitialFrame = frame
            if userDefinedInsets?.hasAny == true {
                uncroppedInitialFrame = uncroppedFrame
            }
            return .firstFrame(height: frame.height)
        }
        var current = frame
        var previous = storedPrevious
        if geometryLocked {
            guard let cropped = cropSides(frame, left: cropLeft, right: cropRight) else {
                throw StitchError.registrationFailed
            }
            current = cropped
        }
        var registration = try measureWithMovingContentFallback(
            previous: previous,
            current: current
        )
        var m = registration.measurement
        guard m.dy >= minShift else {
            if m.dy <= -geometryCalibrationMinShift {
                return .unexpectedMotion(dy: m.dy)
            }
            return .discarded(dy: m.dy)
        }
        // 位移接近/超过帧高 = 两帧无重叠，无法可靠配准
        guard
            StitchQualityRules.hasSufficientOverlap(
                dy: m.dy,
                frameHeight: frame.height
            )
        else {
            return .insufficientOverlap(dy: m.dy)
        }
        guard m.confidence >= confidenceThreshold else {
            // 下一帧仍与同一提交基准重测。
            return .lowConfidence(dy: m.dy, confidence: m.confidence)
        }

        if !geometryLocked {
            // 小位移时保留首帧为锚，等累计滚动足够后一次性确定真实内容宽度。
            guard m.dy >= geometryCalibrationMinShift else {
                return .discarded(dy: m.dy)
            }
            let sides: (left: Int, right: Int)
            if let userInsets = userDefinedInsets, userInsets.left > 0 || userInsets.right > 0 {
                // 用户手动指定的左右固定栏已在入口裁剪，无需再裁
                sides = (0, 0)
            } else if !cropsStaticSides {
                sides = (0, 0)
            } else if registration.method == .moving {
                sides = TranslationMeasurer.measureStaticSidesFromMotion(
                    previous: previous,
                    current: current,
                    maxWidth: frame.width / 2
                )
            } else {
                sides = TranslationMeasurer.measureStaticSides(
                    previous: previous,
                    current: current,
                    dy: Int(m.dy.rounded()),
                    // 多栏阅读器的固定导航区可能超过窗口 1/3；允许检测到半屏，
                    // 实际边界仍由“滚动对齐优于同坐标”首次成立的位置决定。
                    maxWidth: frame.width / 2
                )
            }
            let detectedLeft = sides.left >= minimumStaticSideWidth ? sides.left : 0
            let detectedRight = sides.right >= minimumStaticSideWidth ? sides.right : 0
            let left = max(0, detectedLeft - staticSideContentPadding)
            let right = max(0, detectedRight - staticSideContentPadding)
            guard left + right < frame.width,
                let fullInitialFrame,
                let initialFrame = cropSides(fullInitialFrame, left: left, right: right),
                let croppedPrevious = cropSides(previous, left: left, right: right),
                let croppedCurrent = cropSides(current, left: left, right: right)
            else {
                throw StitchError.registrationFailed
            }

            let measured: Int
            let initialBottom: Int
            if let userInsets = userDefinedInsets, userInsets.bottom > 0 {
                // 用户手动指定的底栏已在入口裁剪：首帧不再额外扣除，
                // 也不再叠加底部安全区（手动指定优先）
                measured = 0
                initialBottom = 0
            } else {
                measured = TranslationMeasurer.measureStaticBottom(
                    previous: croppedPrevious,
                    current: croppedCurrent,
                    maxHeight: croppedCurrent.height / 4
                )
                initialBottom = effectiveBottomInset(measured: measured, frameHeight: croppedPrevious.height)
            }
            guard
                let initial = initialFrame.cropping(
                    to: CGRect(
                        x: 0,
                        y: 0,
                        width: initialFrame.width,
                        height: initialFrame.height - initialBottom
                    )
                )
            else {
                throw StitchError.registrationFailed
            }

            // 首帧之前已作为临时预览绘制；几何锁定后用同一裁剪口径重建，
            // 避免首屏末尾残留浏览器底框，而后续 strip 已裁边造成第一道断层。
            // 预留首次条带的空间，几何重建和首次追加之间不会需要再分配画布。
            guard startSession(with: initial, reserving: croppedCurrent.height) else {
                throw StitchError.canvasAllocationFailed
            }
            cropLeft = left
            cropRight = right
            tailMotionColumns = (detectedLeft - left)..<(croppedCurrent.width - (detectedRight - right))
            stableMargin = measured
            geometryLocked = true
            previous = croppedPrevious
            current = croppedCurrent
            committedFrame = croppedPrevious
            registration = try measureWithMovingContentFallback(
                previous: previous,
                current: current
            )
            m = registration.measurement
            guard m.dy >= minShift else {
                if m.dy <= -geometryCalibrationMinShift {
                    return .unexpectedMotion(dy: m.dy)
                }
                return .discarded(dy: m.dy)
            }
            guard
                StitchQualityRules.hasSufficientOverlap(
                    dy: m.dy,
                    frameHeight: current.height
                )
            else {
                return .insufficientOverlap(dy: m.dy)
            }
            guard m.confidence >= confidenceThreshold else {
                return .lowConfidence(dy: m.dy, confidence: m.confidence)
            }
        }

        // 亚像素位移在同一源图坐标累计。配准位移与条带高度会因裁边变化而相差数行。
        let proposedCumulative = cumulativeShift + m.dy
        let sourceTop = Int(proposedCumulative.rounded())
        let dy = sourceTop - Int(cumulativeShift.rounded())
        guard dy >= 1 else {
            return .discarded(dy: m.dy)
        }

        let staticBottom: Int
        var proposedMargin = stableMargin
        if let userInsets = userDefinedInsets, userInsets.bottom > 0 {
            // 底栏已在入口裁剪，不再从条带中扣除
            staticBottom = 0
        } else {
            let measured = TranslationMeasurer.measureStaticBottom(
                previous: previous, current: current, maxHeight: current.height / 4
            )
            let stableMeasured = min(stableMargin ?? measured, measured)
            proposedMargin = stableMeasured
            staticBottom = effectiveBottomInset(measured: stableMeasured, frameHeight: current.height)
        }
        let stripTop = usedHeight - sourceTop
        let newPixels = current.height - staticBottom - stripTop
        guard stripTop >= 0, newPixels > 0 else {
            return .discarded(dy: m.dy)
        }
        // 持续动态区域学习：只要本轮位移可信，无论校验是否通过都按对齐结果观测，
        // 校验失败对往往正是动态内容导致的，恰好是检测器最需要学习的样本。
        var tracker = ensureDynamicTracker(width: current.width, height: current.height)
        tracker?.recordAlignedOverlap(previous: previous, current: current, dy: dy)
        // 周期锁定守卫（083213）：页面内容以固定周期自相似时，Vision 可能越过真实
        // 小位移锁到周期倍数。拒绝后下一帧与同一提交基准重测——
        // 周期内容使 Vision 往往再次锁定同一倍数，且此时逐像素校验可能恰好通过
        // （真机 157/168 帧），故守卫必须独立于校验/重采样通道先行拦截所有追加路径。
        if isPeriodLocked(previous: previous, current: current, dy: dy) {
            return .verificationFailed(dy: m.dy)
        }
        if let tracker {
            dynamicTracker = tracker
            let unstable = tracker.frozenFraction > maxDynamicFraction
            if unstable && !isResampledStream(previous: previous, current: current, dy: dy, m: m) {
                // 整帧几乎都在动（如镜像视频流）：不产出错图，等画面稳定后自动恢复
                return .unstableContent(dy: m.dy)
            }
        }
        // 中区兜底已校验分段对齐误差，运动兜底已确认两级位移一致且横移受限。
        // 普通配准仍需通过重叠校验，或满足重采样流验收条件。
        // 冻结的动态图块从校验抽样中排除，避免视频/GIF 反复触发误判丢帧。
        // 像素校验失败时，重采样流（镜像窗口等插值+压缩内容）走高置信度均匀误差通道。
        let overlapVerified =
            registration.method != .full
            || TranslationMeasurer.verifyOverlap(
                previous: previous,
                current: current,
                dy: dy,
                excluding: tracker
            )
            || isResampledStream(previous: previous, current: current, dy: dy, m: m)
        guard overlapVerified else {
            return .verificationFailed(dy: m.dy)
        }

        guard newPixels <= bodyHeightLimit - usedHeight else {
            return .limitReached(totalHeight: usedHeight)
        }
        let stripRect = CGRect(x: 0, y: stripTop, width: current.width, height: newPixels)
        guard let strip = current.cropping(to: stripRect) else {
            throw StitchError.registrationFailed
        }
        guard growIfNeeded(additionalHeight: newPixels) else {
            throw StitchError.canvasAllocationFailed
        }
        appendStrip(strip)
        usedHeight += newPixels
        previewUsed += previewHeight(for: newPixels)

        stableMargin = proposedMargin
        cumulativeShift = proposedCumulative
        if bottomSafetyInset > 0, (userDefinedInsets?.bottom ?? 0) == 0 {
            tailReference = (previous, dy)
        }
        committedFrame = current
        // 记录近期追加速度（周期锁探针的离群判定基准），只保留最近 8 次
        recentShifts.append(dy)
        if recentShifts.count > 8 {
            recentShifts.removeFirst()
        }
        // 追加成功 = 基准前进、画面恢复可信，清除周期锁定记忆
        lastPeriodLock = nil
        segmentCount += 1
        return .appended(newPixels: newPixels, confidence: m.confidence)
    }

    /// 生成当前长图（无任何帧时为 nil）。采集画布保持不变。
    public func stitchedImage() -> CGImage? {
        stitchedResult()?.image
    }

    package func stitchedResult() -> (image: CGImage, tailIncomplete: Bool)? {
        guard let verified = cropUsed(from: canvas, used: usedHeight) else { return nil }
        let (stitched, tailIncomplete) = recoverBottomContent(from: verified)
        if let composed = composeFixedRegions(around: stitched) {
            return (composed, tailIncomplete)
        }
        // 全自动模式仍可在恢复窗口宽度失败时导出已验证正文。
        guard !includeFixedRegions || userDefinedInsets?.hasAny != true else { return nil }
        return (stitched, tailIncomplete)
    }

    /// 从同一源行的独立观测中补回连续正文；相同屏幕位置的静止帧无法提供该证据。
    private func recoverBottomContent(from verified: CGImage) -> (image: CGImage, tailIncomplete: Bool) {
        guard bottomSafetyInset > 0, geometryLocked,
            (userDefinedInsets?.bottom ?? 0) == 0,
            let current = committedFrame, let stableMargin
        else { return (verified, false) }

        let start = usedHeight - Int(cumulativeShift.rounded())
        let bottom = current.height - stableMargin
        guard start < bottom else { return (verified, false) }
        let incomplete = (verified, true)
        guard start >= 0, let (reference, dy) = tailReference,
            !tailMotionColumns.isEmpty,
            current.width == verified.width, reference.width == current.width,
            reference.height == current.height
        else { return incomplete }

        // 前帧只能证明它也看到的正文。逐行比对整个活动区，遇到浮层或不确定行即停止。
        let candidateHeight = min(bottom - dy - start, bodyHeightLimit - verified.height)
        guard candidateHeight > 0 else { return incomplete }
        let width = current.width
        let candidateRect = CGRect(x: 0, y: start, width: width, height: candidateHeight)
        guard let candidate = current.cropping(to: candidateRect),
            let referenceStrip = reference.cropping(
                to: CGRect(
                    x: 0, y: start, width: width, height: candidateHeight + dy
                )),
            let currentPixels = TranslationMeasurer.tightPixels(candidate),
            let referencePixels = TranslationMeasurer.tightPixels(referenceStrip)
        else { return incomplete }

        let bytesPerRow = width * 4
        var provenRows = 0
        for row in 0..<candidateHeight {
            let screenIndex = row * bytesPerRow
            let alignedIndex = (row + dy) * bytesPerRow
            let currentRow = currentPixels[screenIndex..<(screenIndex + bytesPerRow)]
            guard currentRow == referencePixels[alignedIndex..<(alignedIndex + bytesPerRow)],
                hasTailMotion(
                    currentRow: currentRow,
                    referenceRow: referencePixels[screenIndex..<(screenIndex + bytesPerRow)]
                )
            else { break }
            provenRows += 1
        }
        guard provenRows > 0,
            let recoveryStrip = candidate.cropping(to: CGRect(x: 0, y: 0, width: width, height: provenRows)),
            let result = Self.makeCanvas(width: width, capacity: verified.height + provenRows, like: verified)
        else { return incomplete }

        result.draw(verified, in: CGRect(x: 0, y: provenRows, width: width, height: verified.height))
        result.draw(recoveryStrip, in: CGRect(x: 0, y: 0, width: width, height: provenRows))
        guard let image = result.makeImage() else { return incomplete }
        return (image, start + provenRows < bottom)
    }

    private func hasTailMotion(currentRow: Data, referenceRow: Data) -> Bool {
        // 已知的静态侧栏余量只参与全宽对齐。正文中的局部区域要有自己的同屏变化证据，
        // 避免固定浮层与背景同色时，借用周围滚动像素通过校验。
        let maxStillRun = min(16, tailMotionColumns.count)
        return currentRow.withUnsafeBytes { currentPixels in
            referenceRow.withUnsafeBytes { referencePixels in
                var stillRun = 0
                for x in tailMotionColumns {
                    let index = x * 4
                    let current = currentPixels.loadUnaligned(fromByteOffset: index, as: UInt32.self)
                    let reference = referencePixels.loadUnaligned(fromByteOffset: index, as: UInt32.self)
                    stillRun = current == reference ? stillRun + 1 : 0
                    if stillRun >= maxStillRun { return false }
                }
                return true
            }
        }
    }

    /// 小尺寸预览图（廉价，可随帧刷新）
    public func previewImage() -> CGImage? {
        cropUsed(from: previewCanvas, used: previewUsed)
    }

    public func reset() {
        committedFrame = nil
        tailReference = nil
        canvas = nil
        previewCanvas = nil
        usedHeight = 0
        previewUsed = 0
        cumulativeShift = 0
        stableMargin = nil
        sourceWidth = 0
        cropLeft = 0
        cropRight = 0
        tailMotionColumns = 0..<0
        geometryLocked = false
        initialHeight = 0
        fullInitialFrame = nil
        uncroppedInitialFrame = nil
        userDefinedInsets = nil
        segmentCount = 0
        dynamicTracker = nil
        trackerWidth = 0
        trackerHeight = 0
        recentShifts = []
        lastPeriodLock = nil
    }

    private func measureWithBottomCompensation(previous: CGImage, current: CGImage) throws -> ShiftMeasurement {
        var measurement = try TranslationMeasurer.measure(previous: previous, current: current)
        // 底部静态边距（窗口圆角/卡片外边距）可能让整帧相位相关锁到 dy≈0。
        if measurement.dy < minShift {
            let staticBottom = TranslationMeasurer.measureStaticBottom(
                previous: previous,
                current: current,
                maxHeight: current.height / 4
            )
            if staticBottom > 0 {
                let contentRect = CGRect(
                    x: 0,
                    y: 0,
                    width: current.width,
                    height: current.height - staticBottom
                )
                if let p = previous.cropping(to: contentRect),
                    let c = current.cropping(to: contentRect)
                {
                    measurement = try TranslationMeasurer.measure(previous: p, current: c)
                }
            }
        }
        return measurement
    }

    private struct Registration {
        enum Method { case full, moving, centered }

        let measurement: ShiftMeasurement
        let method: Method
    }

    /// 帧尺寸变化（首帧、几何锁定裁边）时按新尺寸重建检测器。
    private func ensureDynamicTracker(width: Int, height: Int) -> DynamicRegionTracker? {
        guard width > 0, height > 0 else { return nil }
        if dynamicTracker == nil || trackerWidth != width || trackerHeight != height {
            dynamicTracker = DynamicRegionTracker(width: width, height: height)
            trackerWidth = width
            trackerHeight = height
        }
        return dynamicTracker
    }

    /// 重采样流判定：高置信度 + 小水平漂移 + 对齐误差有界且空间分布均匀。
    /// 周期内容误匹配的误差集中在纹理带（regionMax/mean 显著大于 1），会被拒绝；
    /// 真动画/视频流缺少稳定一致的 dy，会在置信度或均匀性上失败。
    /// 公开以供验收通道单测（合成帧对直接注入测量值，不依赖 Vision 复现锁定）。
    public func isResampledStream(
        previous: CGImage,
        current: CGImage,
        dy: Int,
        m: ShiftMeasurement
    ) -> Bool {
        guard acceptsResampledStream,
            m.confidence >= resampledStreamMinConfidence,
            abs(m.dx) <= max(2, Double(current.width) * 0.01),
            let stats = TranslationMeasurer.alignedErrorStats(
                previous: previous, current: current, dy: dy
            ),
            stats.mean <= resampledStreamMaxMeanError,
            stats.regionMax <= stats.mean * resampledStreamUniformity,
            let stationary = TranslationMeasurer.alignedErrorStats(
                previous: previous, current: current, dy: 0
            ),
            stats.mean < stationary.mean
        else {
            return false
        }
        // 周期锁定探测（083213）：上述统计放行后才触发，且仅针对离群大步长。
        // 锁定帧在更小候选位移上误差显著更低（真机比值 ~0.3 ≤ 0.7）；
        // 真实快速滚动在更小候选上误差都高，探针找不到更优点，不拦截。
        if isPeriodLocked(previous: previous, current: current, dy: dy) {
            return false
        }
        return true
    }

    /// 周期锁定判定：离群大步长 + [1, dy) 内存在误差显著更低（≤0.7×）的候选位移。
    /// 供 appendFrame 守卫（拦截所有追加路径）与重采样通道（判定完整性）共用。
    /// 已记录的锁定对同基准相近 dy 的重测直接维持拒绝（重测帧对误差分辨力退化）。
    private func isPeriodLocked(previous: CGImage, current: CGImage, dy: Int) -> Bool {
        guard rejectsPeriodLock, isPeriodLockSuspect(dy: dy) else { return false }
        if let lock = lastPeriodLock,
            lock.reference == ObjectIdentifier(previous),
            abs(lock.dy - dy) <= periodLockRetestTolerance
        {
            return true
        }
        guard
            let probe = TranslationMeasurer.periodLockProbe(
                previous: previous, current: current, dy: dy
            ), probe.bestError <= probe.baseError * periodLockErrorRatio
        else {
            return false
        }
        lastPeriodLock = (ObjectIdentifier(previous), dy)
        return true
    }

    /// 离群大步长判定：dy 超过绝对阈值与近期追加速度中位数倍数中的较大者。
    /// 会话初期样本不足（<4 次追加）时只用绝对阈值，避免早期中位数失真。
    private func isPeriodLockSuspect(dy: Int) -> Bool {
        let recent = recentShifts.suffix(8)
        guard recent.count >= 4 else {
            return dy > periodLockMinStep
        }
        let sorted = recent.sorted()
        let median = Double(sorted[sorted.count / 2])
        return Double(dy) > max(Double(periodLockMinStep), periodLockSpeedFactor * median)
    }

    private func measureWithMovingContentFallback(
        previous: CGImage,
        current: CGImage
    ) throws -> Registration {
        let measurement = try measureWithBottomCompensation(
            previous: previous,
            current: current
        )
        guard measurement.dy < minShift else {
            return Registration(measurement: measurement, method: .full)
        }

        if let centered = measureCenteredContent(previous: previous, current: current) {
            return Registration(measurement: centered, method: .centered)
        }

        let maxHorizontalShift = max(8, Double(current.width) * 0.01)
        if let quick = try? TranslationMeasurer.measureMovingContent(previous: previous, current: current),
            quick.dy >= minShift, abs(quick.dx) <= maxHorizontalShift,
            let precise = try? TranslationMeasurer.measureMovingContent(
                previous: previous, current: current, maximumProbeWidth: 320, preservesSourceRows: true
            ),
            precise.dy >= minShift, abs(precise.dx) <= maxHorizontalShift,
            abs(quick.dy - precise.dy) <= max(4, abs(precise.dy) * 0.08),
            hasInteriorMotion(previous: previous, current: current)
        {
            return Registration(measurement: precise, method: .moving)
        }

        return Registration(measurement: measurement, method: .full)
    }

    /// 窗口激活时边缘控件也会移动。仅边缘变化不足以确认正文滚动。
    private func hasInteriorMotion(previous: CGImage, current: CGImage) -> Bool {
        let rect = CGRect(x: 0, y: current.height / 4, width: current.width, height: current.height / 2)
        guard let before = previous.cropping(to: rect), let after = current.cropping(to: rect),
            let stationary = TranslationMeasurer.alignedErrorStats(previous: before, current: after, dy: 0)
        else { return false }
        return stationary.mean > 1
    }

    /// 全窗配准未得到向下位移时，用远离固定栏的原始像素校验重叠区各段。
    private func measureCenteredContent(previous: CGImage, current: CGImage) -> ShiftMeasurement? {
        let insetX = current.width / 5
        let rect = CGRect(
            x: insetX, y: current.height / 4,
            width: current.width - 2 * insetX, height: current.height / 2
        )
        guard let before = previous.cropping(to: rect), let after = current.cropping(to: rect),
            let stationary = TranslationMeasurer.alignedErrorStats(previous: before, current: after, dy: 0),
            stationary.mean > 1,
            let measurement = try? TranslationMeasurer.measure(previous: before, current: after),
            measurement.dy >= minShift, measurement.dy <= Double(after.height / 2),
            measurement.confidence >= confidenceThreshold,
            abs(measurement.dx) <= 2,
            let aligned = TranslationMeasurer.alignedErrorStats(
                previous: before, current: after, dy: Int(measurement.dy.rounded())
            ),
            aligned.regionMax <= min(16, stationary.mean * 0.6)
        else { return nil }
        return measurement
    }

    private func cropSides(_ frame: CGImage, left: Int, right: Int) -> CGImage? {
        frame.cropping(
            to: CGRect(
                x: left,
                y: 0,
                width: frame.width - left - right,
                height: frame.height
            )
        )
    }

    /// 用户手动指定固定区域时，把帧裁到活动区域（四边）。
    /// 未指定时原样返回；区域非法（裁空）返回 nil。
    /// CGImage 裁剪坐标原点在左上：去掉顶部 top 行后，余下区域从 y = top 开始。
    private func cropUserRegion(_ frame: CGImage) -> CGImage? {
        guard let insets = userDefinedInsets, insets.hasAny else { return frame }
        let width = frame.width - insets.left - insets.right
        let height = frame.height - insets.top - insets.bottom
        guard width > 0, height > 0 else { return nil }
        return frame.cropping(
            to: CGRect(x: insets.left, y: insets.top, width: width, height: height)
        )
    }

    private func effectiveBottomInset(measured: Int, frameHeight: Int) -> Int {
        min(measured + bottomSafetyInset, frameHeight / 4)
    }

    /// 在未裁剪首帧的坐标中放回固定区域。侧栏只保留首屏一次，余下高度延展背景。
    private func composeFixedRegions(around stitched: CGImage) -> CGImage? {
        let insets: UserInsets
        let source: CGImage?
        if let manual = userDefinedInsets, manual.hasAny {
            guard includeFixedRegions else { return stitched }
            insets = manual
            source = uncroppedInitialFrame
        } else {
            guard preservesStaticSides else { return stitched }
            insets = UserInsets()
            source = fullInitialFrame
        }
        let left = insets.left + cropLeft
        let right = insets.right + cropRight
        guard left + right + insets.top + insets.bottom > 0 else { return stitched }
        let outputHeight = stitched.height + insets.top + insets.bottom
        guard let source,
            left + stitched.width + right == source.width,
            let context = Self.makeCanvas(width: source.width, capacity: outputHeight, like: source)
        else { return nil }

        let activeHeight = source.height - insets.top - insets.bottom
        if left + right > 0 {
            // 背景取自活动区的侧边，避免把顶栏或底栏的颜色延展到正文。
            guard
                let sideSource = source.cropping(
                    to: CGRect(
                        x: 0, y: insets.top, width: source.width, height: activeHeight
                    ))
            else { return nil }

            // 自动侧栏与裁过安全区的首屏等高，避免圆角或底框出现在接缝处。
            let manualSides = insets.left > 0 || insets.right > 0
            let sideHeight = min(manualSides ? activeHeight : initialHeight, stitched.height)
            for (x, width) in [(0, left), (source.width - right, right)] where width > 0 {
                drawSideBackdrop(from: sideSource, x: x, width: width, outputHeight: outputHeight, in: context)
                guard let side = sideSource.cropping(to: CGRect(x: x, y: 0, width: width, height: sideHeight))
                else { return nil }
                context.draw(
                    side,
                    in: CGRect(
                        x: x, y: outputHeight - insets.top - sideHeight, width: width, height: sideHeight
                    ))
            }
        }
        // 顶底栏从同一首帧取全宽，覆盖两侧背景的对应位置。
        if insets.top > 0 {
            guard let top = source.cropping(to: CGRect(x: 0, y: 0, width: source.width, height: insets.top))
            else { return nil }
            context.draw(
                top,
                in: CGRect(
                    x: 0, y: outputHeight - insets.top, width: source.width, height: insets.top
                ))
        }
        if insets.bottom > 0 {
            guard
                let bottom = source.cropping(
                    to: CGRect(
                        x: 0, y: source.height - insets.bottom, width: source.width, height: insets.bottom
                    ))
            else { return nil }
            context.draw(bottom, in: CGRect(x: 0, y: 0, width: source.width, height: insets.bottom))
        }
        context.draw(stitched, in: CGRect(x: left, y: insets.bottom, width: stitched.width, height: stitched.height))
        return context.makeImage()
    }

    private func drawSideBackdrop(
        from frame: CGImage,
        x: Int,
        width: Int,
        outputHeight: Int,
        in context: CGContext
    ) {
        guard width > 0,
            let pixels = TranslationMeasurer.tightPixels(frame)
        else { return }
        let row = quietestRow(
            in: pixels,
            frameWidth: frame.width,
            frameHeight: frame.height,
            x: x,
            width: width
        )
        guard
            let strip = frame.cropping(
                to: CGRect(x: x, y: row, width: width, height: 1)
            )
        else {
            return
        }
        context.draw(
            strip,
            in: CGRect(x: x, y: 0, width: width, height: outputHeight)
        )
    }

    private func quietestRow(
        in pixels: Data,
        frameWidth: Int,
        frameHeight: Int,
        x: Int,
        width: Int
    ) -> Int {
        let bytesPerRow = frameWidth * 4
        let startY = frameHeight / 10
        let endY = max(startY + 1, frameHeight * 9 / 10)
        var bestRow = startY
        var bestScore = Int.max

        pixels.withUnsafeBytes { buffer in
            guard let bytes = buffer.bindMemory(to: UInt8.self).baseAddress else { return }
            for y in startY..<endY {
                var score = 0
                let rowOffset = y * bytesPerRow
                for column in stride(from: x + 4, to: x + width, by: 4) {
                    let current = rowOffset + column * 4
                    let previous = current - 16
                    for channel in 0..<3 {
                        score += abs(Int(bytes[current + channel]) - Int(bytes[previous + channel]))
                    }
                }
                if score < bestScore {
                    bestScore = score
                    bestRow = y
                }
            }
        }
        return bestRow
    }

    // MARK: - 画布管理

    private func startSession(with frame: CGImage, reserving additionalHeight: Int = 0) -> Bool {
        let capacity = max(frame.height * 2, 4096, frame.height + additionalHeight)
        let scale = min(1.0, Double(previewWidth) / Double(frame.width))
        let pWidth = max(1, Int((Double(frame.width) * scale).rounded()))
        let previewCapacity = max(2, Int((Double(capacity) * scale).rounded()) + 1)
        guard let newCanvas = allocateCanvas(frame.width, capacity, frame),
            let newPreviewCanvas = allocateCanvas(pWidth, previewCapacity, frame)
        else {
            return false
        }
        canvas = newCanvas
        previewCanvas = newPreviewCanvas
        initialHeight = frame.height
        previewScale = scale

        // 几何锁定时会用裁过边的首帧重建临时画布；必须先清零旧画布高度，
        // 否则 appendStrip 会把新首帧向下错放一个旧帧高度。
        usedHeight = 0
        previewUsed = 0
        cumulativeShift = 0
        appendStrip(frame)
        usedHeight = frame.height
        previewUsed = previewHeight(for: frame.height)
        segmentCount = 1
        return true
    }

    private func appendStrip(_ strip: CGImage) {
        // 绘制坐标规则（探针实测，勿凭直觉改动）：
        // 1. draw(_:in:) 把图像第 0 行画在 rect.maxY 侧（CG 左下原点系里图像是正的）
        // 2. makeImage 的数据行序与缓冲相反（上下翻转）
        // 叠加效果：strip 从 capacity 顶部（高 y）向下堆放 + 裁剪 (0,0,w,used) = 正立长图
        if let canvas {
            canvas.draw(
                strip,
                in: CGRect(
                    x: 0, y: canvas.height - usedHeight - strip.height,
                    width: strip.width, height: strip.height))
        }
        if let previewCanvas {
            let pHeight = previewHeight(for: strip.height)
            previewCanvas.draw(
                strip,
                in: CGRect(
                    x: 0, y: previewCanvas.height - previewUsed - pHeight,
                    width: previewCanvas.width, height: pHeight))
        }
    }

    private func growIfNeeded(additionalHeight: Int) -> Bool {
        // 两块画布都准备好后才替换。预览分配失败时也保留旧长图画布。
        guard let newCanvas = resizedCanvas(canvas, requiredHeight: usedHeight + additionalHeight),
            let newPreviewCanvas = resizedCanvas(
                previewCanvas, requiredHeight: previewUsed + previewHeight(for: additionalHeight)
            )
        else { return false }
        canvas = newCanvas
        previewCanvas = newPreviewCanvas
        return true
    }

    /// 容量不足时倍增画布，旧内容保持顶对齐拷贝进新画布（摊销 O(n)）。
    private func resizedCanvas(_ context: CGContext?, requiredHeight: Int) -> CGContext? {
        guard let context else { return nil }
        guard requiredHeight > context.height else { return context }
        let capacity = max(context.height * 2, requiredHeight)
        guard let old = context.makeImage(),
            let resized = allocateCanvas(context.width, capacity, old)
        else { return nil }
        resized.draw(old, in: CGRect(x: 0, y: capacity - old.height, width: old.width, height: old.height))
        return resized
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

    private func cropUsed(from context: CGContext?, used: Int) -> CGImage? {
        guard let context, used > 0, let full = context.makeImage() else { return nil }
        return full.cropping(to: CGRect(x: 0, y: 0, width: context.width, height: used))
    }
}
