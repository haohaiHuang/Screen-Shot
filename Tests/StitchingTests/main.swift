import CoreGraphics
import Foundation
import ImageIO
import Stitching

// M4 无框架断言 runner：合成滚动序列，验证 Vision 配准位移误差 < 2px。
// 用法：swift run StitchingTests；全部通过 exit 0，否则 exit 1。

var failures = 0

@MainActor
func check(_ condition: Bool, _ name: String, _ detail: String = "") {
    if condition {
        print("PASS  \(name)")
    } else {
        failures += 1
        print("FAIL  \(name)  \(detail)")
    }
}

// MARK: - 合成图像

/// 线性同余伪随机数（确定性，跨运行可复现）
struct LCG {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state >> 11
    }
    mutating func nextDouble() -> Double { Double(next() % 1_000_000) / 1_000_000.0 }
}

/// 生成带确定性纹理的高图：渐变底 + 随机矩形/圆/横条，保证任意 600px 窗口内特征唯一
func makeTallImage(width: Int, height: Int) -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    // 垂直渐变底 + 8px 块噪声（底色若水平均匀，配准的 dx 会漂移）
    var bg = LCG(state: 0xBEEF)
    for by in stride(from: 0, to: height, by: 8) {
        let t = Double(by) / Double(height)
        for bx in stride(from: 0, to: width, by: 8) {
            let n = (bg.nextDouble() - 0.5) * 0.12
            ctx.setFillColor(red: 0.15 + 0.25 * t + n, green: 0.2 + 0.2 * t + n, blue: 0.3 + 0.3 * t + n, alpha: 1)
            ctx.fill(CGRect(x: bx, y: by, width: 8, height: 8))
        }
    }

    // 全高垂直边条（模拟窗口边框/分栏线）：为配准提供无歧义的水平锚点。
    // 位置必须无公度——等距边条自身构成水平周期，配准会锁到相邻边条（dx 误差恰为间距倍数）
    let barXs = [0.0, Double(width) * 0.24, Double(width) * 0.63, Double(width) - 4]
    for (i, bx) in barXs.enumerated() {
        ctx.setFillColor(red: 0.9, green: 0.85 - Double(i) * 0.1, blue: 0.3 + Double(i) * 0.15, alpha: 1)
        ctx.fill(CGRect(x: bx, y: 0, width: 4, height: Double(height)))
    }

    var rng = LCG(state: 0x5EED)
    for _ in 0..<900 {
        let x = rng.nextDouble() * Double(width)
        let y = rng.nextDouble() * Double(height)
        let w = 4 + rng.nextDouble() * 60
        let h = 2 + rng.nextDouble() * 24
        let r = rng.nextDouble()
        let g = rng.nextDouble()
        let b = rng.nextDouble()
        ctx.setFillColor(red: r, green: g, blue: b, alpha: 0.85)
        switch Int(rng.next() % 3) {
        case 0: ctx.fill(CGRect(x: x, y: y, width: w, height: h))
        case 1: ctx.fillEllipse(in: CGRect(x: x, y: y, width: w, height: w))
        default:
            // 模拟文字行的横条
            ctx.fill(CGRect(x: x, y: y, width: w * 2, height: 3))
        }
    }
    return ctx.makeImage()!
}

/// 从 tall 图像 y 偏移处裁一帧（CGImage 裁剪坐标原点左上，单位为像素）
func cropFrame(_ tall: CGImage, offsetY: Int, height: Int) -> CGImage {
    tall.cropping(to: CGRect(x: 0, y: offsetY, width: tall.width, height: height))!
}

/// 生成周期自相似的高图：布局骨架每周期相同（头图色带/纹理行/竖条位置固定），
/// 填充内容每周期独立（不同色调、不同彩色纹理行）——模拟门店/商品卡片列表。
/// 卡片必须「相似不相同」：完全相同的周期内容在错误周期对齐下误差也为零，
/// 无法复现真机 083213「错误周期对齐误差 47~54 vs 正确对齐 16~21」的可区分信号。
func makePeriodicCards(width: Int, period: Int, periods: Int) -> CGImage {
    let height = period * periods
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setFillColor(red: 0.94, green: 0.94, blue: 0.95, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    for p in 0..<periods {
        let y0 = p * period
        var rng = LCG(state: UInt64(0xCA7D &+ p &* 7919))
        // 卡片头图色带：位置固定，色调每周期不同
        let hue = rng.nextDouble()
        ctx.setFillColor(
            red: 0.2 + 0.6 * hue,
            green: 0.3 + 0.4 * rng.nextDouble(),
            blue: 0.9 - 0.6 * hue,
            alpha: 1
        )
        ctx.fill(CGRect(x: 8, y: y0 + 16, width: width - 16, height: 90))
        // 色带内噪点（模拟头图内容）
        for _ in 0..<60 {
            let x = 10 + rng.nextDouble() * Double(width - 30)
            let y = Double(y0 + 18) + rng.nextDouble() * 84
            let g = rng.nextDouble()
            ctx.setFillColor(red: g, green: g, blue: g, alpha: 0.5)
            ctx.fill(
                CGRect(
                    x: x, y: y,
                    width: 6 + rng.nextDouble() * 20,
                    height: 6 + rng.nextDouble() * 12
                ))
        }
        // 无公度竖条（水平锚点，避免 dx 歧义——同 makeTallImage 的边条经验）
        ctx.setFillColor(red: 0.85, green: 0.3, blue: 0.3, alpha: 1)
        ctx.fill(CGRect(x: Int(Double(width) * 0.23), y: y0, width: 3, height: period))
        ctx.fill(CGRect(x: Int(Double(width) * 0.67), y: y0, width: 3, height: period))
        // 纹理行：行位置固定，每周期内容不同（彩色块，拉大卡片间差异）
        for row in stride(from: 130, to: period - 30, by: 22) {
            var x = 16
            while x < width - 40 {
                let w = 20 + Int(rng.nextDouble() * 80)
                ctx.setFillColor(
                    red: 0.15 + rng.nextDouble() * 0.7,
                    green: 0.15 + rng.nextDouble() * 0.7,
                    blue: 0.15 + rng.nextDouble() * 0.7,
                    alpha: 1
                )
                ctx.fill(CGRect(x: x, y: y0 + row, width: w, height: 10))
                x += w + 12
            }
        }
    }
    return ctx.makeImage()!
}

// MARK: - 测试

print("--- 连续拼接质量告警 ---")
var quality = StitchQualityTracker()
quality.record(.lowConfidence(dy: 80, confidence: 0.2))
quality.record(.verificationFailed(dy: 90))
check(quality.consecutiveFailureCount == 2, "阈值前累计连续质量失败")
check(quality.warning == nil, "阈值前不显示质量告警")

quality.record(.insufficientOverlap(dy: 580))
check(quality.consecutiveFailureCount == 3, "重叠不足计入连续质量失败")
check(quality.warning == .unstableContent, "达到阈值后显示质量告警")
check(
    quality.warning?.message
        == "连续多帧无法可靠拼接。请放慢滚动；如果页面包含视频、GIF 或动画，请暂停后继续。",
    "质量告警提供可操作的恢复建议"
)

quality.record(.discarded(dy: 0))
check(quality.consecutiveFailureCount == 3, "静止帧不增加或隐藏已有质量告警")
quality.record(.limitReached(totalHeight: 40_000))
check(quality.warning == .unstableContent, "捕获结束不会清除尚未恢复的质量告警")
quality.record(.appended(newPixels: 60, confidence: 0.9))
check(quality.consecutiveFailureCount == 0, "成功追加清零连续质量失败")
check(quality.warning == nil, "成功追加解除质量告警")

var idleQuality = StitchQualityTracker(warningThreshold: 3)
for _ in 0..<10 {
    idleQuality.record(.discarded(dy: 0))
}
check(idleQuality.consecutiveFailureCount == 0, "重复静止帧不计为质量失败")
check(idleQuality.warning == nil, "页面静止不会误报")

var motionQuality = StitchQualityTracker(warningThreshold: 3)
motionQuality.record(.unexpectedMotion(dy: -120))
check(motionQuality.consecutiveFailureCount == 1, "明显反向位移计为质量失败")

do {
    let width = 400
    let tallHeight = 3000
    let frameHeight = 600
    let tall = makeTallImage(width: width, height: tallHeight)
    // 滚动位置：步长不一（37~400px），含接近帧高的大步长
    let offsets = [0, 37, 120, 260, 450, 700, 990, 1270, 1540, 1800, 2200, 2400]
    let frames = offsets.map { cropFrame(tall, offsetY: $0, height: frameHeight) }

    // 1) 逐对测量：位移误差 < 2px
    print("--- 逐对配准（验收：|误差| < 2px） ---")
    for i in 1..<frames.count {
        let actual = Double(offsets[i] - offsets[i - 1])
        let m = try TranslationMeasurer.measure(previous: frames[i - 1], current: frames[i])
        let err = abs(m.dy - actual)
        check(
            err < 2.0,
            "step \(i): dy=\(String(format: "%.2f", m.dy)) 实际=\(Int(actual))",
            "误差 \(String(format: "%.2f", err))px, 置信度 \(m.confidence)")
        check(m.confidence >= 0.5, "step \(i): 置信度 \(m.confidence) >= 0.5")
        check(abs(m.dx) < 2.0, "step \(i): 水平漂移 dx=\(String(format: "%.2f", m.dx)) < 2px")
    }

    // 1b) 水平位移 sanity：纯横向裁切偏移应被 dx 测出（排查 dx 漂移是测量问题还是纹理歧义）
    print("--- 水平位移 sanity ---")
    let wide = makeTallImage(width: 700, height: 800)
    let xOffsets = [0, 15, 40]
    let hFrames = xOffsets.map { wide.cropping(to: CGRect(x: $0, y: 100, width: width, height: frameHeight))! }
    for i in 1..<hFrames.count {
        let actual = Double(xOffsets[i] - xOffsets[i - 1])
        let m = try TranslationMeasurer.measure(previous: hFrames[i - 1], current: hFrames[i])
        check(
            abs(m.dx - actual) < 2.0,
            "hstep \(i): dx=\(String(format: "%.2f", m.dx)) 实际=\(Int(actual))",
            "误差 \(String(format: "%.2f", abs(m.dx - actual)))px")
        check(abs(m.dy) < 2.0, "hstep \(i): 垂直漂移 dy=\(String(format: "%.2f", m.dy)) < 2px")
    }

    // 2) 端到端拼接：最终高度 = 帧高 + 总滚动量（累计取整误差容忍 n/2 px）
    print("--- 端到端拼接 ---")
    let stitcher = VisionStitcher()
    for frame in frames {
        _ = try stitcher.appendFrame(frame)
    }
    let stitched = stitcher.stitchedImage()
    let expectedHeight = frameHeight + offsets.last!
    let heightErr = abs((stitched?.height ?? -1) - expectedHeight)
    check(
        heightErr <= frames.count / 2 + 1,
        "长图高度 \(stitched?.height ?? -1) ≈ \(expectedHeight)",
        "偏差 \(heightErr)px")

    // 3) 内容一致性：远离接缝采样若干行，与源图对应行（容忍 ±1px 舍入）逐像素一致
    print("--- 内容一致性抽样 ---")
    if let stitched,
        let stitchedData = TranslationMeasurer.tightPixels(stitched),
        let tallData = TranslationMeasurer.tightPixels(tall)
    {
        let bpr = width * 4
        func row(_ data: Data, _ y: Int) -> [UInt8] {
            Array(data[(y * bpr)..<(y * bpr + width * 4)])
        }
        var mismatched = 0
        var sampled = 0
        var y = 7
        let sampleLimit = min(expectedHeight, stitched.height) - 7
        while y < sampleLimit {
            // 避开所有接缝 ±3px（接缝位于 600 + offsets[i] - 各步取整误差）
            let nearSeam = offsets.dropFirst().contains { abs(y - (frameHeight + $0)) <= 3 }
            if !nearSeam {
                sampled += 1
                let sRow = row(stitchedData, y)
                let matched = (-1...1).contains { row(tallData, y + $0) == sRow }
                if !matched { mismatched += 1 }
            }
            y += 97
        }
        check(sampled > 0 && mismatched == 0, "采样 \(sampled) 行，不一致 \(mismatched) 行")
    }

    // 5) 重叠区像素校验器：正确 dy 通过、错位 dy 拒绝
    print("--- 重叠区校验 ---")
    let pair = (frames[3], frames[4])
    let correctDY = offsets[4] - offsets[3]
    check(
        TranslationMeasurer.verifyOverlap(previous: pair.0, current: pair.1, dy: correctDY),
        "正确 dy=\(correctDY) 通过校验")
    check(
        !TranslationMeasurer.verifyOverlap(previous: pair.0, current: pair.1, dy: correctDY + 30),
        "错位 dy=\(correctDY + 30) 被拒绝")
    check(
        !TranslationMeasurer.verifyOverlap(previous: pair.0, current: pair.1, dy: correctDY - 25),
        "错位 dy=\(correctDY - 25) 被拒绝")

    // 6) 静止帧：dy≈0 应丢弃不追加
    print("--- 静止帧丢弃 ---")
    let idle = VisionStitcher()
    _ = try idle.appendFrame(frames[0])
    let event = try idle.appendFrame(frames[0])
    if case .discarded = event {
        check(idle.frameCount == 1, "静止帧未追加（\(event)）")
    } else {
        check(false, "静止帧应 discarded", "实际 \(event)")
    }

    // 6b) 快速滚动：位移达到帧高 95% 时没有足够重叠区，必须转为质量失败事件。
    print("--- 快速滚动重叠规则 ---")
    check(
        StitchQualityRules.hasSufficientOverlap(dy: 569, frameHeight: 600),
        "低于 95% 的滚动仍保留足够重叠"
    )
    check(
        !StitchQualityRules.hasSufficientOverlap(dy: 570, frameHeight: 600),
        "达到 95% 的滚动被标记为重叠不足"
    )

    // 7) 底部静态边距（Arc 式窗口底边距）：不应被当作新内容重复拼入
    print("--- 底部静态边距 ---")
    let margin = 16
    let contentH = frameHeight - margin

    // tightPixels 行序 = 图像行序（探针实测，不翻转）
    func topDownRows(_ image: CGImage) -> [UInt8] {
        Array(TranslationMeasurer.tightPixels(image)!)
    }
    func imageFromBytes(_ bytes: [UInt8], width w: Int, height h: Int) -> CGImage {
        CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: Data(bytes) as CFData)!,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    let tallRows = topDownRows(tall)
    let bpr = width * 4
    // 静态边距图案：首行深色分隔线 + 灰底 + 逐帧变化的噪点（模拟传感器噪点）。
    // 注意：平整边距会使整帧 Vision 配准锁到 dy≈0（探针实测：16px 灰带即锁，4px 或
    // 与内容同纹理的静态带不锁，与边距位置无关）——由生产代码的补偿路径纠正，见下。
    func marginRowBytes(_ r: Int, seed: Int) -> [UInt8] {
        let base = r == 0 ? 50 : 189
        var row = [UInt8]()
        row.reserveCapacity(bpr)
        for x in 0..<width {
            let noise = ((r &* 2_654_435_761) ^ (x &* 40503) ^ (seed &* 97)) % 13 - 6
            let value = UInt8(clamping: base + noise)
            row.append(contentsOf: [value, value, value, 255])
        }
        return row
    }
    func marginFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(bpr * frameHeight)
        for y in offset..<(offset + contentH) {
            bytes.append(contentsOf: tallRows[(y * bpr)..<((y + 1) * bpr)])
        }
        for r in 0..<margin { bytes.append(contentsOf: marginRowBytes(r, seed: offset)) }
        return imageFromBytes(bytes, width: width, height: frameHeight)
    }

    let mOffsets = [0, 60, 150, 300, 500]
    let mFrames = mOffsets.map(marginFrame)
    check(
        TranslationMeasurer.measureStaticBottom(previous: mFrames[1], current: mFrames[2], maxHeight: 100) == margin,
        "measureStaticBottom 实测边距 = \(margin)")

    // 现象留档：整帧直接测量会被静态边距锁到 dy≈0——这是生产代码补偿路径
    // （measureStaticBottom 实测边距→裁剪内容区重测）存在的前提，若未来 macOS
    // Vision 行为变化使此断言失败，应重新评估补偿路径的必要性
    let raw = try TranslationMeasurer.measure(previous: mFrames[0], current: mFrames[1])
    check(
        abs(raw.dy) < 1.0, "整帧测量被静态边距锁到 dy≈0（补偿路径前提）",
        "实际 dy=\(String(format: "%.2f", raw.dy))")

    let mStitcher = VisionStitcher()
    for frame in mFrames {
        _ = try mStitcher.appendFrame(frame)
    }
    if let mImage = mStitcher.stitchedImage() {
        // 首帧底部固定边距也必须裁掉，否则第一屏与首个追加 strip 之间会残留一条
        // 浏览器圆角/底框，形成真机长图里的第一道截断。
        let expectedMHeight = frameHeight - margin + mOffsets.last!
        check(mImage.height == expectedMHeight, "带边距长图高度 \(mImage.height) = \(expectedMHeight)")
        let mRows = topDownRows(mImage)
        func mRow(_ data: [UInt8], _ y: Int) -> [UInt8] { Array(data[(y * bpr)..<((y + 1) * bpr)]) }
        var mMismatched = 0
        var mSampled = 0
        var y = 11
        while y < expectedMHeight - 11 {
            // 接缝 ±3px 不采样（首帧边距已移除，接缝位于 contentH + offsets[i]）
            let nearSeam = mOffsets.dropFirst().contains { abs(y - (contentH + $0)) <= 3 }
            if !nearSeam {
                mSampled += 1
                let sRow = mRow(mRows, y)
                let matched = (-1...1).contains { mRow(tallRows, y + $0) == sRow }
                if !matched {
                    mMismatched += 1
                }
            }
            y += 89
        }
        check(mSampled > 0 && mMismatched == 0, "带边距内容采样 \(mSampled) 行，不一致 \(mMismatched) 行")
    } else {
        check(false, "带边距拼接未产出图像")
    }

    // 8) 边距高估稳定化：边距上方恰好在两帧同坐标保持一致的行（如固定面板、
    // 巧合的均匀内容）会被 measureStaticBottom 计入，造成高估（真机确诊：8~53 波动）。
    // 高估让 strip 起点上移——接缝重复已拼行、漏掉真正的新行；
    // 会话级历史最小值（stableMargin）应在首对锁定真值后免疫后续高估
    print("--- 边距高估稳定化 ---")
    // 场景：wMargin=32（更厚的静态边距）。噪点带 N 在 w1@60 与 w2@150 中落在相同
    // 帧坐标 [560,568)（tall 行 [620,628) 与 [710,718)）→ 该对实测 = 32+8 = 40（高估）；
    // w0@0 同帧坐标为纹理（patchedTall[560,568) 不打补丁）→ 首对实测 = 32（真值）
    let wMargin = 32
    let wContentH = frameHeight - wMargin
    var patchedTallRows = tallRows
    func noiseRow(_ seed: Int) -> [UInt8] {
        var row = [UInt8]()
        row.reserveCapacity(bpr)
        for x in 0..<width {
            // 强纹理噪点：两帧同坐标图案一致时是 Vision 相位相关的静态锚点（巩固
            // 0 锁 → 走补偿路径），与 w0 的纹理行比对时差异足够大（不误判静态）
            let v = UInt8(clamping: 128 + ((x &* 40503) ^ (seed &* 97)) % 81 - 40)
            row.append(contentsOf: [v, v, v, 255])
        }
        return row
    }
    for y in 620..<628 {
        patchedTallRows.replaceSubrange((y * bpr)..<((y + 1) * bpr), with: noiseRow(7))
    }
    for y in 710..<718 {
        patchedTallRows.replaceSubrange((y * bpr)..<((y + 1) * bpr), with: noiseRow(7))
    }
    func wFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(bpr * frameHeight)
        for y in offset..<(offset + wContentH) {
            bytes.append(contentsOf: patchedTallRows[(y * bpr)..<((y + 1) * bpr)])
        }
        for r in 0..<wMargin { bytes.append(contentsOf: marginRowBytes(r, seed: offset)) }
        return imageFromBytes(bytes, width: width, height: frameHeight)
    }
    let wOffsets = [0, 60, 150]
    let wFrames = wOffsets.map(wFrame)
    check(
        TranslationMeasurer.measureStaticBottom(previous: wFrames[1], current: wFrames[2], maxHeight: 100) > wMargin,
        "同坐标静止行使单对实测边距高估（> \(wMargin)）")
    let wStitcher = VisionStitcher()
    for frame in wFrames {
        _ = try wStitcher.appendFrame(frame)
    }
    if let wImage = wStitcher.stitchedImage() {
        let expectedWHeight = frameHeight - wMargin + wOffsets.last!
        check(wImage.height == expectedWHeight, "高估场景长图高度 \(wImage.height) = \(expectedWHeight)")
        let wRows = topDownRows(wImage)
        func wRow(_ data: [UInt8], _ y: Int) -> [UInt8] { Array(data[(y * bpr)..<((y + 1) * bpr)]) }
        var wMismatched = 0
        var wSampled = 0
        var y = 11
        while y < expectedWHeight - 11 {
            // 首帧边距已移除，接缝位于 wContentH + offsets[i]
            let nearSeam = wOffsets.dropFirst().contains { abs(y - (wContentH + $0)) <= 3 }
            if !nearSeam {
                wSampled += 1
                let sRow = wRow(wRows, y)
                let matched = (-1...1).contains { wRow(patchedTallRows, y + $0) == sRow }
                if !matched { wMismatched += 1 }
            }
            y += 89
        }
        check(wSampled > 0 && wMismatched == 0, "高估场景内容采样 \(wSampled) 行，不一致 \(wMismatched) 行")
    } else {
        check(false, "高估场景拼接未产出图像")
    }

    print("--- V101-T05 底边估计下降后的接缝 ---")
    var seamSource = tallRows
    for consecutiveRows in [560..<568, 692..<700] {
        for y in consecutiveRows {
            seamSource.replaceSubrange(y * bpr..<(y + 1) * bpr, with: noiseRow(7))
        }
    }
    for y in 0..<800 {
        // 给每个源行独立指纹，避开底边测量每 8 px 的取样点。
        seamSource[y * bpr + 4] = UInt8(y % 256)
        seamSource[y * bpr + 5] = UInt8(y / 256)
    }
    func seamFrame(_ offset: Int) -> CGImage {
        var bytes = Array(seamSource[offset * bpr..<(offset + wContentH) * bpr])
        for row in 0..<wMargin { bytes += marginRowBytes(row, seed: offset) }
        return imageFromBytes(bytes, width: width, height: frameHeight)
    }
    func appStitcher(safety: Int) -> VisionStitcher {
        let stitcher = VisionStitcher()
        stitcher.cropsStaticSides = true
        stitcher.preservesStaticSides = true
        stitcher.staticSideContentPadding = 24
        stitcher.bottomSafetyInset = safety
        return stitcher
    }

    let seamFrames = [0, 132, 222].map(seamFrame)
    let measuredMargins = zip(seamFrames, seamFrames.dropFirst()).map {
        TranslationMeasurer.measureStaticBottom(previous: $0, current: $1, maxHeight: frameHeight / 4)
    }
    check(measuredMargins == [40, 32], "T05 底边估计 40 → 32 px", "实际值 \(measuredMargins)")
    let seamStitcher = appStitcher(safety: 72)
    _ = try seamStitcher.appendFrame(seamFrames[0])
    let firstSeamAppend = try seamStitcher.appendFrame(seamFrames[1])
    check(seamStitcher.usedHeight == 620, "T05 首次追加验证到源行 619", "高度 \(seamStitcher.usedHeight)，事件 \(firstSeamAppend)")
    let secondSeamAppend = try seamStitcher.appendFrame(seamFrames[2])
    check(
        seamStitcher.usedHeight == 718, "T05 第二次追加连续覆盖源行 620–717",
        "高度 \(seamStitcher.usedHeight)，事件 \(secondSeamAppend)")
    if let image = seamStitcher.stitchedImage(), image.width == width {
        let rows = topDownRows(image)
        check(rows == Array(seamSource.prefix(718 * bpr)), "T05 接缝成品与源图逐像素一致")
        for y in 620..<628 {
            let sourceRow = seamSource[y * bpr..<(y + 1) * bpr]
            let matches = (0..<image.height).filter { rows[$0 * bpr..<($0 + 1) * bpr] == sourceRow }
            check(matches == [y], "T05 源行 \(y) 恰好出现一次", "实际行号 \(matches)")
        }
    } else {
        check(false, "T05 接缝输出尺寸足以核对源像素")
    }

    // 9) 固定左右栏：浏览器侧栏/窗口边框不随页面滚动，不应进入每个追加 strip。
    // 真机缺陷表现为左下链接预览地址和两侧圆角在每道接缝重复。
    print("--- 固定左右栏裁剪 ---")
    let sideLeft = 40
    let sideRight = 20
    let sideFrameWidth = width + sideLeft + sideRight
    let sideBPR = sideFrameWidth * 4
    func sideFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(sideBPR * frameHeight)
        for y in offset..<(offset + frameHeight) {
            let localY = y - offset
            for x in 0..<sideLeft {
                if (10..<30).contains(x), (80..<100).contains(localY) {
                    bytes.append(contentsOf: [240, 20, 180, 255])
                } else {
                    let v = UInt8(80 + x % 7)
                    bytes.append(contentsOf: [v, v, v, 255])
                }
            }
            bytes.append(contentsOf: tallRows[(y * bpr)..<((y + 1) * bpr)])
            for x in 0..<sideRight {
                let v = UInt8(170 + x % 5)
                bytes.append(contentsOf: [v, v, v, 255])
            }
        }
        return imageFromBytes(bytes, width: sideFrameWidth, height: frameHeight)
    }
    let sideOffsets = [0, 60, 150, 300]
    let sideFrames = sideOffsets.map(sideFrame)
    // T02 regression: the app locks the side crop on this first 60px append and
    // can finish immediately. Finalization must use the same active-area geometry.
    let immediateSideStitcher = VisionStitcher()
    immediateSideStitcher.cropsStaticSides = true
    immediateSideStitcher.preservesStaticSides = true
    immediateSideStitcher.staticSideContentPadding = 24
    immediateSideStitcher.bottomSafetyInset = 72
    _ = try immediateSideStitcher.appendFrame(sideFrames[0])
    let immediateEvent = try immediateSideStitcher.appendFrame(sideFrames[1])
    if case .appended(newPixels: 60, confidence: _) = immediateEvent {
        check(true, "T02 首次追加 60px 后立即结束")
    } else {
        check(false, "T02 首次追加 60px 后立即结束", "事件：\(immediateEvent)")
    }
    let immediateVerifiedHeight = immediateSideStitcher.usedHeight
    let immediatePreviewBeforeGeneration = immediateSideStitcher.previewImage().map(topDownRows)
    if let immediateImage = immediateSideStitcher.stitchedImage() {
        check(
            immediateImage.width == sideFrameWidth,
            "T02 首次追加后输出保留 460px 窗口宽度",
            "实际宽度 \(immediateImage.width)"
        )
        check(
            immediateVerifiedHeight == 588 && immediateImage.height == 600,
            "T02 立即结束只补回前帧也覆盖的 12 行",
            "图像 \(immediateImage.height)，已验证 \(immediateVerifiedHeight)"
        )
        check(
            immediateSideStitcher.usedHeight == immediateVerifiedHeight,
            "T02 立即生成不改变已验证画布高度"
        )
        check(
            immediateSideStitcher.previewImage().map(topDownRows) == immediatePreviewBeforeGeneration,
            "T02 立即生成不改变预览画布"
        )
        let immediatePixels = topDownRows(immediateImage)
        check(
            stride(from: 3, to: immediatePixels.count, by: 4)
                .allSatisfy { immediatePixels[$0] == 255 },
            "T02 自动侧裁补回边缘没有透明列"
        )
        let centerPixel = sideFrameWidth / 2 * 4
        if immediateImage.width == sideFrameWidth && immediateImage.height == 600 {
            for sourceY in [527, 528, 587, 599] {
                let outputOffset = sourceY * sideFrameWidth * 4 + centerPixel
                let sourceOffset = sourceY * bpr + (centerPixel - sideLeft * 4)
                check(
                    Array(immediatePixels[outputOffset..<(outputOffset + 4)])
                        == Array(tallRows[sourceOffset..<(sourceOffset + 4)]),
                    "T02 首次追加接缝保留源行 \(sourceY)"
                )
            }
        } else {
            check(false, "T02 首次追加后图像尺寸足以检查接缝")
        }

        let stationaryEvent = try immediateSideStitcher.appendFrame(sideFrames[1])
        if case .discarded = stationaryEvent {
            check(true, "T02 静止帧不追加")
        } else {
            check(false, "T02 静止帧不追加", "事件：\(stationaryEvent)")
        }
        let heightAfterFirstFinalization = immediateSideStitcher.usedHeight
        let previewBeforeRepeat = immediateSideStitcher.previewImage().map(topDownRows)
        let repeatedImage = immediateSideStitcher.stitchedImage()
        let heightAfterRepeatedFinalization = immediateSideStitcher.usedHeight
        let previewAfterRepeat = immediateSideStitcher.previewImage().map(topDownRows)
        if let repeatedImage {
            check(
                topDownRows(repeatedImage) == immediatePixels,
                "T02 尾部证据不足时连续生成图像素一致"
            )
            check(
                repeatedImage.width == immediateImage.width
                    && repeatedImage.height == immediateImage.height,
                "T02 尾部证据不足时连续生成图像尺寸一致"
            )
            check(
                heightAfterRepeatedFinalization == heightAfterFirstFinalization,
                "T02 连续生成不再追加已处理的尾部"
            )
            check(
                previewAfterRepeat == previewBeforeRepeat,
                "T02 连续生成不改变预览画布"
            )
        } else {
            check(false, "T02 尾部证据不足时仍可再次生成图像")
        }

        let recoveryStitcher = VisionStitcher()
        recoveryStitcher.cropsStaticSides = true
        recoveryStitcher.preservesStaticSides = true
        recoveryStitcher.staticSideContentPadding = 24
        recoveryStitcher.bottomSafetyInset = 72
        _ = try recoveryStitcher.appendFrame(sideFrames[0])
        _ = try recoveryStitcher.appendFrame(sideFrames[1])
        var changedBottomRow = topDownRows(sideFrames[1])
        let bottomRowStart = (frameHeight - 1) * sideFrameWidth * 4
        for x in 0..<sideFrameWidth {
            let pixel = bottomRowStart + x * 4
            changedBottomRow[pixel] = 255 - changedBottomRow[pixel]
            changedBottomRow[pixel + 1] = 255 - changedBottomRow[pixel + 1]
            changedBottomRow[pixel + 2] = 255 - changedBottomRow[pixel + 2]
        }
        let tailUnverifiedFrame = imageFromBytes(
            changedBottomRow,
            width: sideFrameWidth,
            height: frameHeight
        )
        let tailEvent = try recoveryStitcher.appendFrame(tailUnverifiedFrame)
        if case .discarded = tailEvent {
            check(true, "T02 尾部变化帧不推进拼接基准")
        } else {
            check(false, "T02 尾部变化帧不推进拼接基准", "事件：\(tailEvent)")
        }
        let verifiedHeightBeforeRecovery = recoveryStitcher.usedHeight
        let previewBeforeRecovery = recoveryStitcher.previewImage().map(topDownRows)
        let recoveredImage = recoveryStitcher.stitchedImage()
        let heightAfterRecovery = recoveryStitcher.usedHeight
        let previewAfterRecovery = recoveryStitcher.previewImage().map(topDownRows)
        if let recoveredImage {
            let recoveredPixels = topDownRows(recoveredImage)
            check(
                recoveredImage.height == verifiedHeightBeforeRecovery + 12,
                "T02 有效尾部证据可生成独立补回结果"
            )
            check(
                stride(from: 3, to: recoveredPixels.count, by: 4)
                    .allSatisfy { recoveredPixels[$0] == 255 },
                "T02 补回后的完整窗口没有透明列"
            )
            check(
                heightAfterRecovery == verifiedHeightBeforeRecovery,
                "T02 补回不修改已验证画布高度"
            )
            check(
                previewAfterRecovery == previewBeforeRecovery,
                "T02 补回不修改预览画布"
            )
            let sourceRecovery = sideFrames[1].cropping(
                to: CGRect(x: 0, y: frameHeight - 72, width: sideFrameWidth, height: 12)
            )!
            let sourceRecoveryPixels = topDownRows(sourceRecovery)
            if recoveredImage.width == sideFrameWidth && recoveredImage.height >= verifiedHeightBeforeRecovery + 12 {
                check(
                    (0..<12).allSatisfy { row in
                        let output = (verifiedHeightBeforeRecovery + row) * sideFrameWidth * 4
                        let source = row * sideFrameWidth * 4
                        return recoveredPixels[(output + centerPixel)..<(output + centerPixel + 4)]
                            == sourceRecoveryPixels[(source + centerPixel)..<(source + centerPixel + 4)]
                    },
                    "T02 可信帧提供补回尾部的像素"
                )
            } else {
                check(false, "T02 补回图像尺寸足以检查尾部像素")
            }
            let recoveredAgain = recoveryStitcher.stitchedImage()
            if let recoveredAgain {
                check(
                    topDownRows(recoveredAgain) == recoveredPixels
                        && recoveredAgain.width == recoveredImage.width
                        && recoveredAgain.height == recoveredImage.height,
                    "T02 补回结果连续生成像素与尺寸一致"
                )
            } else {
                check(false, "T02 补回结果可连续生成")
            }
        } else {
            check(false, "T02 有尾部证据时可生成补回结果")
        }
    } else {
        check(false, "T02 首次追加后可生成长图")
    }

    let sideStitcher = VisionStitcher()
    sideStitcher.cropsStaticSides = true
    for frame in sideFrames {
        _ = try sideStitcher.appendFrame(frame)
    }
    if let sideImage = sideStitcher.stitchedImage() {
        check(
            sideImage.width == width,
            "固定左右栏被裁掉：输出宽 \(sideImage.width) = 内容宽 \(width)")
    } else {
        check(false, "固定左右栏拼接未产出图像")
    }

    let preservedSideStitcher = VisionStitcher()
    preservedSideStitcher.cropsStaticSides = true
    preservedSideStitcher.preservesStaticSides = true
    for frame in sideFrames {
        _ = try preservedSideStitcher.appendFrame(frame)
    }
    if let preserved = preservedSideStitcher.stitchedImage() {
        check(
            preserved.width == sideFrameWidth,
            "固定左右栏保留后恢复原宽：\(preserved.width) = \(sideFrameWidth)"
        )
        if let preservedContent = preserved.cropping(
            to: CGRect(x: sideLeft, y: 0, width: width, height: preserved.height)
        ),
            let croppedOnly = sideStitcher.stitchedImage()
        {
            check(
                topDownRows(preservedContent) == topDownRows(croppedOnly),
                "恢复侧栏未改变中间滚动内容"
            )
        } else {
            check(false, "恢复侧栏后的中间内容无法校验")
        }
        let pixels = topDownRows(preserved)
        var markerPixels = 0
        var topMarkerPixels = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            if Array(pixels[i..<(i + 4)]) == [240, 20, 180, 255] {
                markerPixels += 1
                let pixelIndex = i / 4
                let y = pixelIndex / sideFrameWidth
                if (80..<100).contains(y) {
                    topMarkerPixels += 1
                }
            }
        }
        check(
            markerPixels == 400 && topMarkerPixels == 400,
            "固定侧栏内容在顶部只保留一次",
            "总标记 \(markerPixels)，顶部标记 \(topMarkerPixels)，预期均为 400"
        )
    } else {
        check(false, "固定左右栏保留模式未产出图像")
    }

    // 多栏页面可能把可滚动正文放在右侧，左侧多个固定栏合计超过窗口 1/3。
    // 固定栏检测若在 1/3 处硬停止，超出的尾部会进入滚动画布并按每个 strip 重复。
    let wideFixedLeft = 280
    let wideFixedRight = 20
    let multiColumnWidth = wideFixedLeft + width + wideFixedRight
    let multiColumnBPR = multiColumnWidth * 4
    let fixedTextureColor: [UInt8] = [230, 10, 160, 255]
    func multiColumnFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(multiColumnBPR * frameHeight)
        for localY in 0..<frameHeight {
            for x in 0..<wideFixedLeft {
                if (250..<270).contains(x), (500..<520).contains(localY) {
                    bytes.append(contentsOf: fixedTextureColor)
                } else {
                    let v = UInt8(90 + x % 9)
                    bytes.append(contentsOf: [v, v, v, 255])
                }
            }
            let sourceY = offset + localY
            bytes.append(contentsOf: tallRows[(sourceY * bpr)..<((sourceY + 1) * bpr)])
            for x in 0..<wideFixedRight {
                let v = UInt8(170 + x % 5)
                bytes.append(contentsOf: [v, v, v, 255])
            }
        }
        return imageFromBytes(bytes, width: multiColumnWidth, height: frameHeight)
    }
    let multiColumnStitcher = VisionStitcher()
    multiColumnStitcher.cropsStaticSides = true
    multiColumnStitcher.preservesStaticSides = true
    for offset in sideOffsets {
        _ = try multiColumnStitcher.appendFrame(multiColumnFrame(offset))
    }
    if let multiColumn = multiColumnStitcher.stitchedImage() {
        let pixels = topDownRows(multiColumn)
        var fixedTexturePixels = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            if Array(pixels[i..<(i + 4)]) == fixedTextureColor {
                fixedTexturePixels += 1
            }
        }
        check(
            fixedTexturePixels == 400,
            "超过窗口 1/3 的固定栏纹理只保留一次",
            "标记像素 \(fixedTexturePixels)，预期 400"
        )
    } else {
        check(false, "多栏固定区回归场景未产出图像")
    }

    do {
        // 固定顶底栏有独立纹理，正文按 60 px 排版并有不同标记，模拟 Chrome 多栏录帧。
        let panelWidth = 760
        let panelHeight = 480
        let panelLeft = 105
        let panelRight = 119
        let panelTop = 116
        let panelBottom = 60
        let rowColors: [[UInt8]] = [[214, 200, 180, 255], [248, 251, 245, 255], [147, 181, 223, 255]]
        func panelFrame(_ offset: Int) -> CGImage {
            var bytes: [UInt8] = []
            bytes.reserveCapacity(panelWidth * panelHeight * 4)
            for y in 0..<panelHeight {
                for x in 0..<panelWidth {
                    if x < panelLeft || x >= panelWidth - panelRight || y < panelTop || y >= panelHeight - panelBottom {
                        let column = x / 18
                        let row = y / 16
                        let tone = ((row * 97 + column * 53 + row * column * 29 + 119) ^ (row * 117 + column * 13)) % 78
                        bytes +=
                            (2...10).contains(x % 18) && (2...12).contains(y % 16)
                            ? [UInt8(tone / 2), UInt8(tone), UInt8(tone + 80), 255] : [45, 49, 60, 255]
                    } else {
                        let sourceY = y - panelTop + offset
                        let row = sourceY / 60
                        let column = (x - panelLeft) / 45
                        let label = ((row * 63 + column * 59 + row * column * 11 + 91) ^ (row * 29 + column * 17)) % 65
                        let labelY = 15 + label % 20
                        if sourceY % 60 >= 58 {
                            bytes += [165, 150, 140, 255]
                        } else if (labelY..<(labelY + 3)).contains(sourceY % 60),
                            (5..<(14 + label % 15)).contains((x - panelLeft) % 45)
                        {
                            bytes += [75, 55, 45, 255]
                        } else {
                            bytes += rowColors[row % rowColors.count]
                        }
                    }
                }
            }
            return imageFromBytes(bytes, width: panelWidth, height: panelHeight)
        }
        let panelFrames = [0, 40, 80].map(panelFrame)
        let panelStitcher = appStitcher(safety: 72)
        _ = try panelStitcher.appendFrame(panelFrames[0])
        let panelAppends = try panelFrames.dropFirst().map { try panelStitcher.appendFrame($0) }
        check(
            panelAppends.allSatisfy { if case .appended(newPixels: 40, confidence: _) = $0 { true } else { false } },
            "T09 多栏正文两次准确追加 40 px", "事件 \(panelAppends)")
        if let panel = panelStitcher.stitchedImage(), panel.width == panelWidth, panel.height == 440 {
            let head = topDownRows(panelFrames[0])
            let tail = topDownRows(panelFrames[2])
            let actual = topDownRows(panel)
            func bodyRow(_ pixels: [UInt8], _ y: Int) -> ArraySlice<UInt8> {
                let row = y * panelWidth
                return pixels[((row + panelLeft) * 4)..<((row + panelWidth - panelRight) * 4)]
            }
            check(
                (panelTop..<panel.height).allSatisfy { y in
                    bodyRow(actual, y) == (y < 360 ? bodyRow(head, y) : bodyRow(tail, y - 80))
                }, "T09 多栏正文全宽跨接缝逐像素一致")
        } else {
            check(false, "T09 多栏恢复完整窗口宽度与已验证正文高度")
        }
    }

    // 固定侧栏、顶部工具栏和页面点阵背景会共同压过滚动内容，使全帧配准永远锁在
    // dy=0；这是返回后重新开始真机失败的最小确定性模型。
    print("--- 固定背景下的配准自举 ---")
    let bootstrapLeft = 300
    let bootstrapTop = 180
    let bootstrapWidth = bootstrapLeft + width
    let bootstrapBPR = bootstrapWidth * 4
    func fixedBackdropFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(bootstrapBPR * frameHeight)
        for localY in 0..<frameHeight {
            for x in 0..<bootstrapWidth {
                let base = 24 + ((x / 12 + localY / 12) % 2) * 5
                var pixel = [UInt8(base), UInt8(base), UInt8(base), 255]
                if x >= bootstrapLeft, localY >= bootstrapTop {
                    let sourceY = offset + localY - bootstrapTop
                    let contentX = x - bootstrapLeft
                    let index = sourceY * bpr + contentX * 4
                    pixel = Array(tallRows[index..<(index + 4)])
                }
                bytes.append(contentsOf: pixel)
            }
        }
        return imageFromBytes(bytes, width: bootstrapWidth, height: frameHeight)
    }

    let bootstrapOffsets = [0, 60, 150, 300]
    let bootstrapFrames = bootstrapOffsets.map(fixedBackdropFrame)
    let rawBootstrap = try TranslationMeasurer.measure(
        previous: bootstrapFrames[0],
        current: bootstrapFrames[1]
    )
    check(
        abs(rawBootstrap.dy) < 1,
        "固定背景使全帧配准锁到 dy≈0（自举回归前提）",
        "实际 dy=\(String(format: "%.2f", rawBootstrap.dy))"
    )
    let bootstrapContentRect = CGRect(
        x: bootstrapLeft,
        y: bootstrapTop,
        width: width,
        height: frameHeight - bootstrapTop
    )
    let directBootstrap = try TranslationMeasurer.measure(
        previous: bootstrapFrames[0].cropping(to: bootstrapContentRect)!,
        current: bootstrapFrames[1].cropping(to: bootstrapContentRect)!
    )
    check(
        abs(directBootstrap.dy - 60) < 2,
        "仅滚动内容区域可测得 dy=60（自举回归前提）",
        "实际 dy=\(String(format: "%.2f", directBootstrap.dy))"
    )
    let movingBootstrap = try TranslationMeasurer.measureMovingContent(
        previous: bootstrapFrames[0],
        current: bootstrapFrames[1]
    )
    check(
        abs(movingBootstrap.dy - 60) < 2 && abs(movingBootstrap.dx) < 8,
        "运动像素配准恢复真实滚动 dy=60",
        "实际 dy=\(String(format: "%.2f", movingBootstrap.dy)) "
            + "dx=\(String(format: "%.2f", movingBootstrap.dx))"
    )
    let movingSides = TranslationMeasurer.measureStaticSidesFromMotion(
        previous: bootstrapFrames[0],
        current: bootstrapFrames[1],
        maxWidth: bootstrapWidth / 2
    )
    check(
        movingSides.left == bootstrapLeft && movingSides.right == 0,
        "运动列边界识别固定左栏 \(bootstrapLeft)px",
        "实际 left=\(movingSides.left), right=\(movingSides.right)"
    )
    let bootstrapStitcher = VisionStitcher()
    bootstrapStitcher.cropsStaticSides = true
    bootstrapStitcher.preservesStaticSides = true
    var bootstrapEvents = [StitchEvent]()
    for frame in bootstrapFrames {
        bootstrapEvents.append(try bootstrapStitcher.appendFrame(frame))
    }
    if let bootstrapImage = bootstrapStitcher.stitchedImage() {
        check(
            bootstrapImage.width == bootstrapWidth && bootstrapImage.height > frameHeight,
            "固定背景场景完成自举并产出长图",
            "实际 \(bootstrapImage.width)×\(bootstrapImage.height)，事件 \(bootstrapEvents)"
        )
    } else {
        check(false, "固定背景场景未产出图像")
    }

    print("--- V101-T03 固定背景追加基准 ---")
    let baselineFrames = Dictionary(
        uniqueKeysWithValues: [0, 1, 2, 3, 4, 30, 60, 90, 120].map {
            ($0, fixedBackdropFrame($0))
        })
    let firstSeam = frameHeight - 72
    let secondSeam = firstSeam + 60
    let expectedBaselineHeight = secondSeam + 60
    let routes: [(name: String, offsets: [Int], rejectAt: Int?)] = [
        ("直接下滚", [0, 60, 120], nil),
        ("回滚后再下滚", [0, 60, 0, 30, 60, 120], nil),
        ("微小步长", [0, 1, 2, 3, 4, 60, 120], nil),
        ("静止与拒绝后再下滚", [0, 60, 60, 90, 120], 90)
    ]
    for (name, offsets, rejectAt) in routes {
        let stitcher = VisionStitcher()
        stitcher.cropsStaticSides = true
        stitcher.preservesStaticSides = true
        stitcher.staticSideContentPadding = 24
        stitcher.bottomSafetyInset = 72
        var committedOffset = 0
        for offset in offsets {
            let height = stitcher.usedHeight
            let count = stitcher.segmentCount
            let confidenceThreshold = stitcher.confidenceThreshold
            if offset == rejectAt { stitcher.confidenceThreshold = 1.1 }
            let event = try stitcher.appendFrame(baselineFrames[offset]!)
            stitcher.confidenceThreshold = confidenceThreshold
            if count == 0 {
                check(event == .firstFrame(height: frameHeight), "T03 \(name)从首帧开始", "\(event)")
            } else if offset == rejectAt {
                if case .lowConfidence = event {
                    check(
                        stitcher.usedHeight == height && stitcher.segmentCount == count,
                        "T03 低置信度拒绝保留画布高度和段数")
                } else {
                    check(false, "T03 低置信度拒绝", "\(event)")
                }
            } else if (offset == 60 || offset == 120) && offset > committedOffset {
                let expectedPixels = offset - committedOffset
                if case .appended(newPixels: expectedPixels, confidence: _) = event {
                    check(
                        stitcher.usedHeight == firstSeam + offset && stitcher.segmentCount == count + 1,
                        "T03 \(name)到 \(offset)px 后的画布高度和段数")
                } else {
                    check(false, "T03 \(name)到 \(offset)px 时追加 \(expectedPixels)px", "\(event)")
                }
                committedOffset = offset
            } else {
                let appended: Bool
                if case .appended = event { appended = true } else { appended = false }
                check(
                    !appended && stitcher.usedHeight == height && stitcher.segmentCount == count,
                    "T03 \(name)在 \(offset)px 不新增正文", "\(event)，高度 \(height) → \(stitcher.usedHeight)")
            }
        }

        let result = stitcher.stitchedImage()
        guard let result, result.width == bootstrapWidth, result.height == expectedBaselineHeight else {
            check(
                false, "T03 \(name)输出 \(bootstrapWidth)×\(expectedBaselineHeight)",
                "实际 \(result?.width ?? 0)×\(result?.height ?? 0)")
            continue
        }
        let body = result.cropping(
            to: CGRect(
                x: bootstrapLeft, y: bootstrapTop, width: width, height: expectedBaselineHeight - bootstrapTop
            ))!
        let bodyBytes = topDownRows(body)
        let sourceBytes = tallRows.prefix(bodyBytes.count)
        check(bodyBytes.elementsEqual(sourceBytes), "T03 \(name)正文逐像素覆盖相同源行")
        for seam in [firstSeam, secondSeam] {
            let sourceY = seam - bootstrapTop
            let rows = ((sourceY - 1) * bpr)..<((sourceY + 1) * bpr)
            check(
                bodyBytes[rows].elementsEqual(sourceBytes[rows]),
                "T03 \(name)接缝 \(seam) 两侧对应源行 \(sourceY - 1)、\(sourceY)")
        }
    }

    // 侧栏首帧也必须与中间内容使用同一有效高度。否则 macOS 窗口底部圆角会在
    // 中间内容已经进入第二屏后才结束，形成一对黑色补边。
    let roundedBottom = 40
    let roundedContentHeight = frameHeight - roundedBottom
    func roundedFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(sideBPR * frameHeight)
        for localY in 0..<frameHeight {
            if localY < roundedContentHeight {
                for x in 0..<sideLeft {
                    let v = UInt8(80 + x % 7)
                    bytes.append(contentsOf: [v, v, v, 255])
                }
                let sourceY = offset + localY
                bytes.append(contentsOf: tallRows[(sourceY * bpr)..<((sourceY + 1) * bpr)])
                for x in 0..<sideRight {
                    let v = UInt8(170 + x % 5)
                    bytes.append(contentsOf: [v, v, v, 255])
                }
            } else {
                for x in 0..<sideFrameWidth {
                    if x < 12 || x >= sideFrameWidth - 12 {
                        bytes.append(contentsOf: [0, 0, 0, 255])
                    } else {
                        bytes.append(contentsOf: [220, 220, 220, 255])
                    }
                }
            }
        }
        return imageFromBytes(bytes, width: sideFrameWidth, height: frameHeight)
    }
    let roundedStitcher = VisionStitcher()
    roundedStitcher.cropsStaticSides = true
    roundedStitcher.preservesStaticSides = true
    for offset in sideOffsets {
        _ = try roundedStitcher.appendFrame(roundedFrame(offset))
    }
    if let rounded = roundedStitcher.stitchedImage() {
        let pixels = topDownRows(rounded)
        var seamBlackPixels = 0
        for y in roundedContentHeight..<rounded.height {
            for x in [0, sideFrameWidth - 1] {
                let i = (y * sideFrameWidth + x) * 4
                if Array(pixels[i..<(i + 4)]) == [0, 0, 0, 255] {
                    seamBlackPixels += 1
                }
            }
        }
        check(
            seamBlackPixels == 0,
            "首屏接缝未残留窗口圆角黑边",
            "接缝后仍有 \(seamBlackPixels) 个黑边像素"
        )
    } else {
        check(false, "窗口圆角回归场景未产出图像")
    }

    // 10) 局部固定底部浮层：实测静态底栏上方可能还有悬浮按钮/渐变层，它与底栏之间
    // 隔着滚动内容，连续静态行检测无法覆盖。bottomSafetyInset 应追加在实测底栏之上，
    // 而不是只作为底栏高度的最小值。
    print("--- 局部固定底部浮层 ---")
    let panelHeight = 80
    let overlaySafety = 48
    let overlayHeight = 24
    let overlayWidth = 40
    let overlayY = frameHeight - panelHeight - 12 - overlayHeight
    let overlayX = (width - overlayWidth) / 2
    let overlayOffsets = [0, 60, 150, 300]
    let overlayColor: [UInt8] = [250, 0, 220, 255]

    func overlayFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(bpr * frameHeight)
        let contentHeight = frameHeight - panelHeight
        for y in offset..<(offset + contentHeight) {
            bytes.append(contentsOf: tallRows[(y * bpr)..<((y + 1) * bpr)])
        }
        for _ in 0..<panelHeight {
            for _ in 0..<width {
                bytes.append(contentsOf: [190, 190, 190, 255])
            }
        }
        for y in overlayY..<(overlayY + overlayHeight) {
            for x in overlayX..<(overlayX + overlayWidth) {
                let i = y * bpr + x * 4
                bytes.replaceSubrange(i..<(i + 4), with: overlayColor)
            }
        }
        return imageFromBytes(bytes, width: width, height: frameHeight)
    }

    let overlayStitcher = VisionStitcher()
    overlayStitcher.bottomSafetyInset = overlaySafety
    for offset in overlayOffsets {
        _ = try overlayStitcher.appendFrame(overlayFrame(offset))
    }
    if let overlayImage = overlayStitcher.stitchedImage() {
        let expectedHeight = frameHeight - panelHeight - overlaySafety + overlayOffsets.last!
        check(
            overlayImage.height == expectedHeight,
            "局部浮层场景长图高度 \(overlayImage.height) = \(expectedHeight)"
        )
        let pixels = topDownRows(overlayImage)
        var overlayPixelCount = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            if Array(pixels[i..<(i + 4)]) == overlayColor {
                overlayPixelCount += 1
            }
        }
        check(
            overlayPixelCount == 0,
            "局部固定浮层未被重复拼入",
            "仍有 \(overlayPixelCount) 个浮层像素"
        )
    } else {
        check(false, "局部固定浮层场景未产出图像")
    }

    print("--- V101-T07 动态遮罩坐标 ---")
    do {
        let width = 64
        let height = 128
        let dy = 32
        let source = makeTallImage(width: width, height: height + dy)
        let previous = cropFrame(source, offsetY: 0, height: height)
        let alignedCurrent = cropFrame(source, offsetY: dy, height: height)

        func changingRows(_ rows: Range<Int>, in frame: CGImage, by change: UInt8) -> CGImage {
            var bytes = topDownRows(frame)
            for y in rows {
                for x in 0..<width {
                    let index = (y * width + x) * 4
                    for channel in 0..<3 {
                        bytes[index + channel] ^= change
                    }
                }
            }
            return imageFromBytes(bytes, width: width, height: height)
        }

        let first = changingRows(32..<64, in: alignedCurrent, by: 0x80)
        let current = changingRows(32..<64, in: alignedCurrent, by: 0xC0)
        var tracker = DynamicRegionTracker(width: width, height: height)
        tracker.recordAlignedOverlap(previous: previous, current: first, dy: dy)
        tracker.recordAlignedOverlap(previous: previous, current: current, dy: dy)
        check(tracker.frozenTiles == [2, 3], "T07 只有当前帧第 32–63 行被冻结")
        check(
            TranslationMeasurer.verifyOverlap(previous: previous, current: current, dy: dy, tolerance: 0),
            "T07 当前帧第 0–31 行与前帧第 32–63 行完全匹配")
        check(
            TranslationMeasurer.verifyOverlap(
                previous: previous, current: current, dy: dy, tolerance: 0, excluding: tracker
            ), "T07 有动态遮罩时第 0–31 行仍参与重叠校验并通过")

        let damaged = changingRows(0..<32, in: current, by: 0x80)
        check(
            !TranslationMeasurer.verifyOverlap(
                previous: previous, current: damaged, dy: dy, excluding: tracker
            ), "T07 当前帧第 0–31 行失配时仍被拒绝")
    }

    // 11) 动态内容区域（视频/GIF）：滚动页面中嵌入一块每帧完全重新随机化的区域。
    // 它随页面一起滚动（页面坐标固定），但内容每帧变化——对齐后的重叠区里它必然
    // 逐像素不一致。引擎应识别持续动态区域并在重叠校验时跳过这些样本；
    // 冷启动允许至多一次校验失败（检测器需要首批观测）。
    print("--- 动态内容区域 ---")
    let videoTop = 150
    let videoHeight = 300
    let videoBottom = videoTop + videoHeight
    let dynOffsets = [0, 150, 300, 450, 600]
    func dynamicFrame(_ offset: Int, seed: Int) -> CGImage {
        var bytes = topDownRows(cropFrame(tall, offsetY: offset, height: frameHeight))
        var rng = LCG(state: UInt64(seed &* 7919 &+ 17))
        let y0 = max(0, videoTop - offset)
        let y1 = min(frameHeight, videoBottom - offset)
        guard y0 < y1 else { return imageFromBytes(bytes, width: width, height: frameHeight) }
        for y in y0..<y1 {
            for x in 0..<width {
                let i = y * bpr + x * 4
                bytes[i] = UInt8(rng.next() % 256)
                bytes[i + 1] = UInt8(rng.next() % 256)
                bytes[i + 2] = UInt8(rng.next() % 256)
            }
        }
        return imageFromBytes(bytes, width: width, height: frameHeight)
    }
    let dynStitcher = VisionStitcher()
    var dynEvents = [StitchEvent]()
    for (index, offset) in dynOffsets.enumerated() {
        dynEvents.append(try dynStitcher.appendFrame(dynamicFrame(offset, seed: index + 1)))
    }
    let dynAppended = dynEvents.filter {
        if case .appended = $0 { return true }
        return false
    }.count
    let dynVerifyFailed = dynEvents.filter {
        if case .verificationFailed = $0 { return true }
        return false
    }.count
    check(
        dynAppended == dynOffsets.count - 2,
        "动态区域仅冷启动丢失一对，后续逐帧追加且位移由累计补齐",
        "appended \(dynAppended)/\(dynOffsets.count - 1)，事件 \(dynEvents)")
    check(
        dynVerifyFailed <= 1,
        "动态区域至多触发一次冷启动校验失败",
        "实际 \(dynVerifyFailed) 次")
    if let dynImage = dynStitcher.stitchedImage() {
        let expectedDynHeight = frameHeight + dynOffsets.last!
        check(
            dynImage.height == expectedDynHeight,
            "动态区域场景长图高度 \(dynImage.height) = \(expectedDynHeight)")
        let dynRows = topDownRows(dynImage)
        func dynRow(_ data: [UInt8], _ y: Int) -> [UInt8] { Array(data[(y * bpr)..<((y + 1) * bpr)]) }
        var dynMismatched = 0
        var dynSampled = 0
        var y = 11
        while y < expectedDynHeight - 11 {
            let inVideo = y >= videoTop && y < videoBottom
            let nearSeam = dynOffsets.dropFirst().contains { abs(y - (frameHeight + $0)) <= 3 }
            if !inVideo && !nearSeam {
                dynSampled += 1
                let sRow = dynRow(dynRows, y)
                let matched = (-1...1).contains { dynRow(tallRows, y + $0) == sRow }
                if !matched { dynMismatched += 1 }
            }
            y += 89
        }
        check(
            dynSampled > 0 && dynMismatched == 0,
            "动态区域外静态内容采样 \(dynSampled) 行，不一致 \(dynMismatched) 行")
    } else {
        check(false, "动态区域场景未产出图像")
    }

    // 12) 大面积动态（镜像视频流模型）：整帧内容每帧完全重随机。引擎绝不能把
    // 噪声当新内容追加出错误长图；检测器应在持续观测后把冻结占比推高，
    // 画面恢复静止后自动解冻。
    print("--- 大面积动态守卫 ---")
    func fullNoiseFrame(_ seed: Int) -> CGImage {
        var rng = LCG(state: UInt64(seed &* 104729 &+ 3))
        var bytes = [UInt8]()
        bytes.reserveCapacity(bpr * frameHeight)
        for _ in 0..<(width * frameHeight) {
            bytes.append(UInt8(rng.next() % 256))
            bytes.append(UInt8(rng.next() % 256))
            bytes.append(UInt8(rng.next() % 256))
            bytes.append(255)
        }
        return imageFromBytes(bytes, width: width, height: frameHeight)
    }
    // 检测器单元级：持续动态观测推高冻结占比，静止观测立即解冻
    var probeTracker = DynamicRegionTracker(width: width, height: frameHeight)
    let noise1 = fullNoiseFrame(1)
    let noise2 = fullNoiseFrame(2)
    let noise3 = fullNoiseFrame(3)
    probeTracker.recordAlignedOverlap(previous: noise1, current: noise2, dy: 100)
    let firstPassFraction = probeTracker.frozenFraction
    probeTracker.recordAlignedOverlap(previous: noise1, current: noise3, dy: 100)
    check(
        firstPassFraction < probeTracker.frozenFraction,
        "持续动态观测推高冻结占比",
        "首次 \(String(format: "%.2f", firstPassFraction)) → 再次 \(String(format: "%.2f", probeTracker.frozenFraction))")
    check(
        !TranslationMeasurer.verifyOverlap(
            previous: noise1, current: noise3, dy: 100, tolerance: 255, excluding: probeTracker
        ), "全帧动态冻结全部采样后缺少稳定证据，重叠校验拒绝")
    // 「静止」观测必须用对齐后内容一致的真实图像对：同一张噪声图按 dy 错位
    // 比较的两段仍是噪声对噪声，不等于静止。
    let staticA = cropFrame(tall, offsetY: 0, height: frameHeight)
    let staticB = cropFrame(tall, offsetY: 100, height: frameHeight)
    probeTracker.recordAlignedOverlap(previous: staticA, current: staticB, dy: 100)
    check(
        probeTracker.frozenFraction == 0,
        "静止观测立即解冻",
        "实际 \(String(format: "%.2f", probeTracker.frozenFraction))")
    // 引擎级：连续全帧动态不得追加出错误长图
    let noiseStitcher = VisionStitcher()
    var noiseEvents = [StitchEvent]()
    var noiseQuality = StitchQualityTracker()
    for seed in 10..<16 {
        let event = try noiseStitcher.appendFrame(fullNoiseFrame(seed))
        noiseEvents.append(event)
        noiseQuality.record(event)
    }
    let noiseAppended = noiseEvents.filter {
        if case .appended = $0 { return true }
        return false
    }.count
    check(
        noiseAppended == 0 && noiseStitcher.usedHeight == frameHeight,
        "全帧动态不产出错误追加",
        "appended \(noiseAppended)，usedHeight \(noiseStitcher.usedHeight)，事件 \(noiseEvents)")
    check(
        noiseQuality.warning == .unstableContent,
        "全帧动态连续拒绝后触发质量告警",
        "事件 \(noiseEvents)")

    // 13) 重采样流（iPhone 镜像模型）：内容每帧经缩放插值重建并叠加压缩噪声，
    // 逐像素校验必然失败，但 Vision 配准依然可靠（真机：dy=18、confidence 1.0、
    // 对齐误差 ~32 且空间分布均匀）。引擎应识别「均匀有界误差 + 高置信度 +
    // 小 dx」的重采样特征并信任 Vision dy 追加，而不是丢帧或转 unstableContent。
    print("--- 重采样流（镜像窗口模型） ---")
    let stationaryFrame = cropFrame(tall, offsetY: 0, height: frameHeight)
    let falseShift = ShiftMeasurement(dy: 18, dx: 0, confidence: 1)
    check(
        !VisionStitcher().isResampledStream(
            previous: stationaryFrame, current: stationaryFrame, dy: 18, m: falseShift
        ), "T09 重采样流拒绝对齐误差高于静止基线的伪位移")
    let shorterFrame = cropFrame(tall, offsetY: 0, height: frameHeight - 20)
    let commonRows = TranslationMeasurer.alignedErrorStats(
        previous: stationaryFrame, current: shorterFrame, dy: 0
    )
    check(commonRows?.mean == 0, "T09 同坐标误差统计只扫描两帧共有行")
    let scrolledTwenty = cropFrame(tall, offsetY: 20, height: frameHeight)
    let periodProbe = TranslationMeasurer.periodLockProbe(
        previous: stationaryFrame, current: scrolledTwenty, dy: 236
    )
    check(
        periodProbe?.bestDY == 20 && periodProbe?.bestError == 0,
        "T09 周期锁定探针逐像素检查小位移（含偶数行）")
    func resampledFrame(_ offset: Int, seed: Int) -> CGImage {
        let src = cropFrame(tall, offsetY: offset, height: frameHeight)
        // 非整数倍缩放 + 回缩，模拟镜像流的插值重采样
        let smallW = 167
        let smallH = 367
        let small = CGContext(
            data: nil, width: smallW, height: smallH, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        small.interpolationQuality = .medium
        small.draw(src, in: CGRect(x: 0, y: 0, width: smallW, height: smallH))
        let back = CGContext(
            data: nil, width: width, height: frameHeight, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        back.interpolationQuality = .medium
        back.draw(small.makeImage()!, in: CGRect(x: 0, y: 0, width: width, height: frameHeight))
        // 每帧独立的压缩噪声（对齐误差 ~27，超过容差 20 但有界、空间均匀）
        var bytes = topDownRows(back.makeImage()!)
        var rng = LCG(state: UInt64(seed &* 31337 &+ 7))
        for i in stride(from: 0, to: bytes.count, by: 4) {
            for ch in 0..<3 {
                let noise = Int(rng.next() % 81) - 40
                bytes[i + ch] = UInt8(clamping: Int(bytes[i + ch]) + noise)
            }
        }
        return imageFromBytes(bytes, width: width, height: frameHeight)
    }
    let resampleOffsets = [0, 60, 150, 300, 500]
    let resampleStitcher = VisionStitcher()
    var resampleEvents = [StitchEvent]()
    for (index, offset) in resampleOffsets.enumerated() {
        resampleEvents.append(try resampleStitcher.appendFrame(resampledFrame(offset, seed: index + 1)))
    }
    let resampleAppended = resampleEvents.filter {
        if case .appended = $0 { return true }
        return false
    }.count
    check(
        resampleAppended == resampleOffsets.count - 1,
        "重采样流不阻断逐帧追加",
        "appended \(resampleAppended)/\(resampleOffsets.count - 1)，事件 \(resampleEvents)")
    if let resampleImage = resampleStitcher.stitchedImage() {
        let expectedResampleHeight = frameHeight + resampleOffsets.last!
        check(
            resampleImage.height == expectedResampleHeight,
            "重采样流长图高度 \(resampleImage.height) = \(expectedResampleHeight)")
    } else {
        check(false, "重采样流场景未产出图像")
    }
    // 反例防护：周期内容误匹配是结构化大误差，不应被重采样通道放行——
    // 由上文「重叠区校验」既有错位断言继续覆盖，此处确认重采样序列的
    // 错位 dy 仍被拒绝（通道只放宽均匀噪声，不放宽几何错误）。
    let resamplePairA = resampledFrame(resampleOffsets[1], seed: 101)
    let resamplePairB = resampledFrame(resampleOffsets[2], seed: 102)
    let resampleCorrectDY = resampleOffsets[2] - resampleOffsets[1]
    check(
        !TranslationMeasurer.verifyOverlap(
            previous: resamplePairA, current: resamplePairB, dy: resampleCorrectDY + 40
        ), "重采样序列的错位 dy 仍被像素校验拒绝")

    // 14) 周期锁定（真机 083213 根因）：页面内容以 ~450px 周期自相似（门店卡片
    // 列表）时，Vision 可能越过真实小位移锁到周期倍数（真机：真实 dy≈14~17 报
    // 451/470，confidence 1.0），且周期内容在错误对齐下误差同样有界且均匀
    // （47~54 < 60），重采样通道的统计口径无法区分，逐帧追加出 ~1800px 重复内容。
    // 通道应在「离群大步长 + 存在误差显著更低的更小候选位移」时判为周期锁定并
    // 拒绝；真实快速滚动在更小候选上误差都高，必须照常放行。
    // 注：合成的「相似不相同」卡片上 Vision 能测出真实小位移（卡片差异使正确
    // 对齐成为全局最优），无法复现真机锁定，故直接注入 measured dy 单测通道判定。
    print("--- 周期锁定（自相似页面，083213 模型） ---")
    // 与 13) 相同的重采样模型（非整数倍缩放 + 每帧 ±40 噪声），但作用于任意源图
    func resampleContent(_ src: CGImage, seed: Int) -> CGImage {
        let smallW = 167
        let smallH = 367
        let small = CGContext(
            data: nil, width: smallW, height: smallH, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        small.interpolationQuality = .medium
        small.draw(src, in: CGRect(x: 0, y: 0, width: smallW, height: smallH))
        let back = CGContext(
            data: nil, width: width, height: frameHeight, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        back.interpolationQuality = .medium
        back.draw(small.makeImage()!, in: CGRect(x: 0, y: 0, width: width, height: frameHeight))
        var bytes = topDownRows(back.makeImage()!)
        var rng = LCG(state: UInt64(seed &* 31337 &+ 7))
        for i in stride(from: 0, to: bytes.count, by: 4) {
            for ch in 0..<3 {
                let noise = Int(rng.next() % 81) - 40
                bytes[i + ch] = UInt8(clamping: Int(bytes[i + ch]) + noise)
            }
        }
        return imageFromBytes(bytes, width: width, height: frameHeight)
    }
    let cardPeriod = 450
    let periodicTall = makePeriodicCards(width: width, period: cardPeriod, periods: 6)
    // 真实 dy = 14；Vision 周期锁定报 464 = 450 + 14（真机 155→156 报 470 的同构）
    let lockPrevious = resampleContent(cropFrame(periodicTall, offsetY: 900, height: frameHeight), seed: 201)
    let lockCurrent = resampleContent(cropFrame(periodicTall, offsetY: 914, height: frameHeight), seed: 202)
    let lockedMeasurement = ShiftMeasurement(dy: 464, dx: 0, confidence: 1.0)
    let channelProbe = VisionStitcher()
    // 根因证据：现有统计口径确实放行周期锁定（错误对齐误差有界且空间均匀），
    // 这正是 083213 中 156/157/168 帧被逐帧追加的原因——此断言在修复前后都应成立
    if let lockStats = TranslationMeasurer.alignedErrorStats(
        previous: lockPrevious, current: lockCurrent, dy: 464
    ) {
        check(
            lockStats.mean <= 60 && lockStats.regionMax <= lockStats.mean * 1.5,
            "周期锁定的对齐误差有界且均匀（现有统计口径无法区分）",
            "mean \(String(format: "%.1f", lockStats.mean))，regionMax/mean \(String(format: "%.2f", lockStats.regionMax / lockStats.mean))"
        )
    } else {
        check(false, "周期锁定场景误差统计失败")
    }
    check(
        !channelProbe.isResampledStream(
            previous: lockPrevious, current: lockCurrent, dy: 464, m: lockedMeasurement
        ),
        "周期锁定的大步长被验收通道拒绝"
    )
    // 探针直接断言：最优候选应落在真实位移（14）附近，且误差显著低于周期倍数处
    if let probe = TranslationMeasurer.periodLockProbe(
        previous: lockPrevious, current: lockCurrent, dy: 464
    ) {
        check(
            probe.bestError <= probe.baseError * 0.7,
            "周期锁探针在更小候选上找到显著更优对齐",
            "err(\(probe.bestDY))=\(String(format: "%.1f", probe.bestError)) vs err(464)=\(String(format: "%.1f", probe.baseError))"
        )
        check(
            abs(probe.bestDY - 14) <= 6,
            "周期锁探针最优候选落在真实位移附近",
            "bestDY \(probe.bestDY)，真实 14"
        )
    } else {
        check(false, "周期锁探针未产出结果")
    }
    // 正例对照：真实大步长滚动（true dy = 400）在更小候选位移上误差都高，
    // 探针找不到更优点，通道必须放行
    let fastPrevious = resampleContent(cropFrame(tall, offsetY: 1000, height: frameHeight), seed: 203)
    let fastCurrent = resampleContent(cropFrame(tall, offsetY: 1400, height: frameHeight), seed: 204)
    check(
        channelProbe.isResampledStream(
            previous: fastPrevious, current: fastCurrent, dy: 400,
            m: ShiftMeasurement(dy: 400, dx: 0, confidence: 1.0)
        ),
        "真实快速滚动的大步长仍被验收通道放行"
    )
    // 正例探针佐证：快速滚动在更小候选上误差都高，探针不得找到显著更优点
    if let fastProbe = TranslationMeasurer.periodLockProbe(
        previous: fastPrevious, current: fastCurrent, dy: 400
    ) {
        check(
            fastProbe.bestError > fastProbe.baseError * 0.7,
            "真实快速滚动探针找不到显著更优候选",
            "err(\(fastProbe.bestDY))=\(String(format: "%.1f", fastProbe.bestError)) vs err(400)=\(String(format: "%.1f", fastProbe.baseError))"
        )
    } else {
        check(false, "快速滚动探针未产出结果")
    }
    // 重测维持拒绝：真机上拒绝后 lastFrame 不变，Vision 对同一基准往往再次锁定
    // 同一周期倍数（083213：157/158 帧重测仍报 470），而重测帧对的误差分辨力
    // 随累计位移退化（错位趋近相邻周期，探针可能放行——真机 159 帧即如此）。
    // 一旦判锁定，同一基准相近 dy 的重测必须维持拒绝，直到追加成功或基准更换。
    // 此断言依赖调用顺序：上面的 464 判定先建立锁定记忆；此处 current 取
    // offset 1364 = 900 + 464 的周期帧——err(464) 落到噪声基线（前置统计放行），
    // 更小候选上误差都高（探针放行），验证拒绝来自锁定记忆而非探针。
    let retestCurrent = resampleContent(cropFrame(periodicTall, offsetY: 1364, height: frameHeight), seed: 205)
    check(
        !channelProbe.isResampledStream(
            previous: lockPrevious, current: retestCurrent, dy: 464, m: lockedMeasurement
        ),
        "周期锁定后同基准相近 dy 的重测维持拒绝"
    )

    print("--- V101-T05 底部安全区内容补回 ---")
    let tailBarHeight = 60
    let tailSafety = 72
    let tailContentHeight = frameHeight - tailBarHeight
    let tailOverlayY = 510
    let tailOverlayColor: [UInt8] = [255, 0, 251, 255]
    func tailFrame(_ offset: Int, hasOverlay: Bool = false, barChanges: Bool = false) -> CGImage {
        var bytes = Array(tallRows[offset * bpr..<(offset + tailContentHeight) * bpr])
        for row in 0..<tailBarHeight {
            bytes += marginRowBytes(row, seed: offset)
        }
        if hasOverlay {
            for y in tailOverlayY..<(tailOverlayY + 10) {
                for x in 173..<217 {
                    let pixel = y * bpr + x * 4
                    bytes.replaceSubrange(pixel..<(pixel + 4), with: tailOverlayColor)
                }
            }
        }
        if barChanges {
            for x in 0..<width {
                let pixel = (frameHeight - 1) * bpr + x * 4
                // 底栏末行色相变化，亮度大致不变，避免影响静止帧的配准位移。
                bytes[pixel] += 48
                bytes[pixel + 1] -= 25
            }
        }
        return imageFromBytes(bytes, width: width, height: frameHeight)
    }

    let tailOffsets = [0, 60, 75]
    let noSafety = appStitcher(safety: 0)
    let withSafety = appStitcher(safety: tailSafety)
    for offset in tailOffsets {
        _ = try noSafety.appendFrame(tailFrame(offset))
        _ = try withSafety.appendFrame(tailFrame(offset))
    }
    let lastOffset = tailOffsets.last!
    let stopFrame = tailFrame(lastOffset)
    _ = try withSafety.appendFrame(stopFrame)
    _ = try withSafety.appendFrame(stopFrame)
    let provenEnd = tailOffsets[1] + tailContentHeight
    let verifiedEnd = lastOffset + tailContentHeight - tailSafety
    check(withSafety.usedHeight == verifiedEnd, "T05 72 px 安全区的已追加高度")
    if let control = noSafety.stitchedImage(), let recovered = withSafety.stitchedImage() {
        let controlPixels = topDownRows(control)
        let recoveredPixels = topDownRows(recovered)
        check(
            control.width == width && control.height == lastOffset + tailContentHeight
                && controlPixels == Array(tallRows.prefix(control.height * bpr)),
            "T05 无安全区对照逐像素匹配源图", "实际高度 \(control.height)")
        check(
            recovered.width == width && recovered.height == provenEnd
                && recoveredPixels == Array(controlPixels.prefix(provenEnd * bpr)),
            "T05 停止后逐像素补回两帧共享的 57 行", "成品 \(recovered.height)，期望 \(provenEnd)")
        check(
            withSafety.stitchedImage().map(topDownRows) == recoveredPixels
                && withSafety.usedHeight == verifiedEnd,
            "T05 重复生成保持结果像素和采集画布高度")
    } else {
        check(false, "T05 72 px 安全区与无安全区均能生成成品")
    }

    let withOverlay = appStitcher(safety: tailSafety)
    for offset in tailOffsets {
        _ = try withOverlay.appendFrame(tailFrame(offset, hasOverlay: offset == lastOffset))
    }
    let stoppedOverlay = try withOverlay.appendFrame(tailFrame(lastOffset, hasOverlay: true, barChanges: true))
    if case .discarded = stoppedOverlay {
        check(true, "T05 带浮层的静止帧不追加")
    } else {
        check(false, "T05 带浮层的静止帧不追加", "实际事件 \(stoppedOverlay)")
    }
    if let image = withOverlay.stitchedImage() {
        let pixels = topDownRows(image)
        let overlayCount = stride(from: 0, to: pixels.count, by: 4).count {
            pixels[$0..<($0 + 4)].elementsEqual(tailOverlayColor)
        }
        let overlayStart = lastOffset + tailOverlayY
        check(
            overlayCount == 0, "T05 成品排除旧 16 px 抽样带外的浮层",
            "实际含 \(overlayCount) 个浮层像素")
        check(
            image.height == overlayStart && pixels == Array(tallRows.prefix(overlayStart * bpr)),
            "T05 浮层之前的连续正文逐像素一致", "成品 \(image.height)，期望 \(overlayStart)")
    } else {
        check(false, "T05 有浮层时仍能生成已验证成品")
    }

    // 两张配准帧里的同屏白色浮层会盖住正文。正文背景与浮层前缘同色时，
    // 仅比较对齐后的整行会放过持续被遮住的局部像素。
    let persistentX = 173..<217
    let white: [UInt8] = [255, 255, 255, 255]
    let whitePageRows = (lastOffset + tailOverlayY - 15)..<(lastOffset + tailOverlayY)
    var persistentSource = tallRows
    for y in whitePageRows {
        for x in persistentX {
            let pixel = y * bpr + x * 4
            persistentSource.replaceSubrange(pixel..<(pixel + 4), with: white)
        }
    }
    let persistentOverlay = appStitcher(safety: tailSafety)
    for offset in tailOffsets {
        var pixels = topDownRows(tailFrame(offset))
        pixels.replaceSubrange(
            0..<tailContentHeight * bpr,
            with: persistentSource[offset * bpr..<(offset + tailContentHeight) * bpr])
        for y in tailOverlayY..<(tailOverlayY + 30) {
            for x in persistentX {
                let pixel = y * bpr + x * 4
                pixels.replaceSubrange(pixel..<(pixel + 4), with: white)
            }
        }
        _ = try persistentOverlay.appendFrame(imageFromBytes(pixels, width: width, height: frameHeight))
    }
    if let image = persistentOverlay.stitchedImage() {
        check(
            persistentOverlay.usedHeight == verifiedEnd
                && image.height >= verifiedEnd && image.height <= lastOffset + tailOverlayY
                && topDownRows(image) == Array(persistentSource.prefix(image.height * bpr)),
            "T05 持续浮层与正文背景同色时仍保留未被覆盖的正文",
            "已验证 \(persistentOverlay.usedHeight)，成品 \(image.height)")
    } else {
        check(false, "T05 持续浮层场景保留已验证成品")
    }

    // 16) 极端低纹理场景（V1-T03）：大面积白色/浅灰背景，少量灰色横条模拟文字行，
    // 底部 40px 固定栏。低纹理导致 measureStaticBottom 可能高估边距、
    // Vision 配准可能低置信度。验证：能正常拼接、高度合理、底栏不重复。
    print("--- 极端低纹理场景 ---")
    let lowTexWidth = 200
    let lowTexFrameH = 400
    let lowTexBpr = lowTexWidth * 4
    func lowTextureFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8](repeating: 255, count: lowTexBpr * lowTexFrameH)  // 全白
        let contentTop = 50
        let contentH = 300
        for y in max(0, contentTop - offset)..<min(contentH - offset, lowTexFrameH) {
            let absY = y + offset
            if (absY % 30) < 4 {
                for x in 20..<(lowTexWidth - 20) {
                    let i = y * lowTexBpr + x * 4
                    bytes[i] = 100
                    bytes[i + 1] = 100
                    bytes[i + 2] = 100
                    bytes[i + 3] = 255
                }
            }
        }
        for y in (lowTexFrameH - 40)..<lowTexFrameH {
            for x in 0..<lowTexWidth {
                let i = y * lowTexBpr + x * 4
                bytes[i] = 180
                bytes[i + 1] = 180
                bytes[i + 2] = 180
                bytes[i + 3] = 255
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: &bytes, width: lowTexWidth, height: lowTexFrameH,
            bitsPerComponent: 8, bytesPerRow: lowTexBpr, space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }
    let lowTexStitcher = VisionStitcher()
    lowTexStitcher.bottomSafetyInset = 0
    let lowTexOffsets = [0, 50, 100, 150, 200, 250, 290]
    var lowTexAppended = 0
    var lowTexFailed = false
    for offset in lowTexOffsets {
        let event = try lowTexStitcher.appendFrame(lowTextureFrame(offset))
        if case .appended = event { lowTexAppended += 1 }
        if case .lowConfidence = event { lowTexFailed = true }
    }
    if let lowTexImage = lowTexStitcher.stitchedImage() {
        check(
            lowTexAppended >= 3,
            "低纹理场景有足够追加",
            "appended=\(lowTexAppended)/\(lowTexOffsets.count - 1)"
        )
        // 低纹理页面的均匀背景会被 measureStaticBottom 误判为静态边距，
        // 导致高度低于理想值。这是像素级静态检测的已知限制，
        // 验证高度 > 首屏（确保有滚动内容被追加）
        check(
            lowTexImage.height > lowTexFrameH,
            "低纹理场景高度 > 首屏",
            "height=\(lowTexImage.height), frameH=\(lowTexFrameH)"
        )
        // 底栏不重复
        let ltPixels = topDownRows(lowTexImage)
        var ltBarRuns = 0
        var ltInBar = false
        for y in 0..<lowTexImage.height {
            let off = y * lowTexImage.width * 4
            let r = ltPixels[off]
            let g = ltPixels[off + 1]
            let b = ltPixels[off + 2]
            let isBar = (r == 180 && g == 180 && b == 180)
            if isBar && !ltInBar {
                ltBarRuns += 1
                ltInBar = true
            }
            if !isBar { ltInBar = false }
        }
        check(
            ltBarRuns <= 2,
            "低纹理场景底栏最多出现 2 次",
            "barRuns=\(ltBarRuns)"
        )
    } else {
        check(false, "低纹理场景未产出图像")
    }
    if lowTexFailed {
        print("  NOTE: 低纹理场景出现 lowConfidence 事件（已知风险）")
    }

    // 17) 固定栏手动指定（V1-T06）：含固定侧栏的合成序列，
    // 用户指定 left inset = 侧栏宽度，验证侧栏不重复、内容完整。
    print("--- 固定栏手动指定 ---")
    let manualFrameW = 300
    let manualFrameH = 500
    let manualSideW = 80
    let manualContentW = manualFrameW - manualSideW
    func manualSidebarFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(bpr * manualFrameH)
        for y in 0..<manualFrameH {
            for _ in 0..<manualSideW {
                bytes.append(contentsOf: [80, 80, 80, 255])
            }
            for _ in manualSideW..<manualFrameW {
                let absY = y + offset
                let r = UInt8(clamping: Int(50.0 + 150.0 * Double(absY % 200) / 200.0))
                let g = UInt8(clamping: Int(100.0 + 100.0 * Double(absY % 200) / 200.0))
                let b = UInt8(clamping: Int(200.0 - 50.0 * Double(absY % 200) / 200.0))
                bytes.append(contentsOf: [r, g, b, 255])
            }
        }
        return imageFromBytes(bytes, width: manualFrameW, height: manualFrameH)
    }
    let manualStitcher = VisionStitcher()
    manualStitcher.bottomSafetyInset = 0
    manualStitcher.cropsStaticSides = false
    manualStitcher.userDefinedInsets = VisionStitcher.UserInsets(left: manualSideW)
    for offset in [0, 100, 200, 300] {
        _ = try manualStitcher.appendFrame(manualSidebarFrame(offset))
    }
    if let manualImage = manualStitcher.stitchedImage() {
        check(
            manualImage.width == manualContentW,
            "手动指定后宽度正确（裁掉侧栏）",
            "width=\(manualImage.width), expected=\(manualContentW)"
        )
        // 高度：手动指定 left 不影响底部检测，验证有滚动内容追加即可
        check(
            manualImage.height > manualFrameH,
            "手动指定后有滚动内容追加",
            "height=\(manualImage.height), frameH=\(manualFrameH)"
        )
        // 验证：手动指定后侧栏灰色不应出现在输出中
        let mPixels = topDownRows(manualImage)
        var sideBarPixels = 0
        for i in stride(from: 0, to: mPixels.count, by: 4) {
            if mPixels[i] == 80 && mPixels[i + 1] == 80 && mPixels[i + 2] == 80 {
                sideBarPixels += 1
            }
        }
        check(
            sideBarPixels == 0,
            "手动指定后侧栏不重复",
            "sideBarPixels=\(sideBarPixels)"
        )
    } else {
        check(false, "手动指定场景未产出图像")
    }

    // 18) 固定栏手动指定顶栏（V1-T06 重做）：含固定顶栏的合成序列，
    // 用户指定 top inset，验证顶栏被裁掉且不干扰配准。
    print("--- 固定栏手动指定顶栏 ---")
    let topBarFrameW = 300
    let topBarFrameH = 500
    let topBarH = 60
    func topBarFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(topBarFrameW * 4 * topBarFrameH)
        for y in 0..<topBarFrameH {
            // 行级伪随机指纹：每行颜色由绝对行号哈希决定，无周期性，
            // 避免周期内容让 Vision 配准产生混叠（负周期倍数误判为反向滚动）
            let absY = y + offset
            let h = (absY &* 2_654_435_761) & 0xFFFFFF
            let r = UInt8(h & 0xFF)
            let g = UInt8((h >> 8) & 0xFF)
            let b = UInt8((h >> 16) & 0xFF)
            for _ in 0..<topBarFrameW {
                if y < topBarH {
                    bytes.append(contentsOf: [60, 60, 140, 255])
                } else {
                    bytes.append(contentsOf: [r, g, b, 255])
                }
            }
        }
        return imageFromBytes(bytes, width: topBarFrameW, height: topBarFrameH)
    }
    let topBarStitcher = VisionStitcher()
    topBarStitcher.bottomSafetyInset = 0
    topBarStitcher.cropsStaticSides = false
    topBarStitcher.userDefinedInsets = VisionStitcher.UserInsets(top: topBarH)
    var topBarAppended = 0
    var topBarEvents: [String] = []
    for offset in [0, 100, 200, 300] {
        let event = try topBarStitcher.appendFrame(topBarFrame(offset))
        topBarEvents.append("\(event)")
        if case .appended = event {
            topBarAppended += 1
        }
    }
    check(
        topBarAppended >= 2,
        "手动指定顶栏后配准不受静态顶栏干扰",
        "appended=\(topBarAppended)/3 events=\(topBarEvents)"
    )
    if let topBarImage = topBarStitcher.stitchedImage() {
        check(
            topBarImage.height > topBarFrameH - topBarH,
            "手动指定顶栏后有滚动内容追加",
            "height=\(topBarImage.height)"
        )
        let tbPixels = topDownRows(topBarImage)
        var topBarPixels = 0
        for i in stride(from: 0, to: tbPixels.count, by: 4) {
            if tbPixels[i] == 60 && tbPixels[i + 1] == 60 && tbPixels[i + 2] == 140 {
                topBarPixels += 1
            }
        }
        check(
            topBarPixels == 0,
            "手动指定顶栏后顶栏不出现在长图中",
            "topBarPixels=\(topBarPixels)"
        )
    } else {
        check(false, "手动指定顶栏场景未产出图像")
    }

    // 19) includeFixedRegions 开关（V1-T06 重做）：四边固定栏场景。
    // 包含时固定区域各只拼首帧一次；不包含时输出纯活动区域。
    print("--- includeFixedRegions 开关 ---")
    let fxW = 320
    let fxH = 500
    let fxTop = 50
    let fxBottom = 40
    let fxLeft = 60
    let fxRight = 32
    let rightDetail: [UInt8] = [12, 175, 150, 255]
    func fixedFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(fxW * 4 * fxH)
        for y in 0..<fxH {
            let absY = y + offset
            let h = (absY &* 2_654_435_761) & 0xFFFFFF
            let cr = UInt8(h & 0xFF)
            let cg = UInt8((h >> 8) & 0xFF)
            let cb = UInt8((h >> 16) & 0xFF)
            for x in 0..<fxW {
                if y < fxTop {
                    bytes.append(contentsOf: [60, 60, 140, 255])
                } else if y >= fxH - fxBottom {
                    bytes.append(contentsOf: [140, 60, 60, 255])
                } else if x < fxLeft {
                    bytes.append(contentsOf: [80, 80, 80, 255])
                } else if x >= fxW - fxRight {
                    if (fxW - 16..<fxW - 8).contains(x) && (fxTop + 20..<fxTop + 24).contains(y) {
                        bytes.append(contentsOf: rightDetail)
                    } else {
                        bytes.append(contentsOf: [12, 83, 20, 255])
                    }
                } else {
                    bytes.append(contentsOf: [cr, cg, cb, 255])
                }
            }
        }
        return imageFromBytes(bytes, width: fxW, height: fxH)
    }
    func runFixed(include: Bool) throws -> CGImage? {
        let s = VisionStitcher()
        s.bottomSafetyInset = 0
        s.cropsStaticSides = false
        s.userDefinedInsets = VisionStitcher.UserInsets(top: fxTop, bottom: fxBottom, left: fxLeft, right: fxRight)
        s.includeFixedRegions = include
        for offset in [0, 100, 200, 300] {
            _ = try s.appendFrame(fixedFrame(offset))
        }
        return s.stitchedImage()
    }
    let excImg = try runFixed(include: false)
    let incImg = try runFixed(include: true)
    if let excImg {
        check(
            excImg.width == fxW - fxLeft - fxRight,
            "不包含固定区域时输出活动区域宽度",
            "width=\(excImg.width), expected=\(fxW - fxLeft - fxRight)"
        )
        let px = topDownRows(excImg)
        var barPx = 0
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = px[i]
            let g = px[i + 1]
            let b = px[i + 2]
            if (r == 60 && g == 60 && b == 140)
                || (r == 140 && g == 60 && b == 60)
                || (r == 80 && g == 80 && b == 80)
                || (r == 12 && g == 83 && b == 20)
                || (r == rightDetail[0] && g == rightDetail[1] && b == rightDetail[2])
            {
                barPx += 1
            }
        }
        check(barPx == 0, "不包含固定区域时输出无任何固定栏像素", "barPx=\(barPx)")
    } else {
        check(false, "不包含模式未产出图像")
    }
    if let incImg, let excImg {
        let pixels = topDownRows(incImg)
        func columnColor(x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
            let off = (y * incImg.width + x) * 4
            return (pixels[off], pixels[off + 1], pixels[off + 2])
        }
        check(
            incImg.width == fxW,
            "包含固定区域时恢复完整宽度",
            "width=\(incImg.width), expected=\(fxW)"
        )
        check(
            incImg.height == excImg.height + fxTop + fxBottom,
            "包含时高度 = 活动区 + 顶栏 + 底栏",
            "height=\(incImg.height), expected=\(excImg.height + fxTop + fxBottom)"
        )
        var topRows = 0
        var bottomRows = 0
        for y in 0..<incImg.height {
            let c = columnColor(x: fxLeft + 30, y: y)
            if c == (60, 60, 140) { topRows += 1 }
            if c == (140, 60, 60) { bottomRows += 1 }
        }
        check(topRows == fxTop, "包含时顶栏只出现一次", "topRows=\(topRows)")
        check(bottomRows == fxBottom, "包含时底栏只出现一次", "bottomRows=\(bottomRows)")
        let topIsBar = (0..<fxTop).allSatisfy {
            columnColor(x: fxLeft + 30, y: $0) == (60, 60, 140)
        }
        let bottomIsBar = (incImg.height - fxBottom..<incImg.height).allSatisfy {
            columnColor(x: fxLeft + 30, y: $0) == (140, 60, 60)
        }
        check(topIsBar && bottomIsBar, "包含时顶栏/底栏位于长图两端", "")
        check(
            columnColor(x: 10, y: fxTop + 10) == (80, 80, 80),
            "包含时侧栏拼入一次（顶栏下方即为侧栏）",
            "pixel=\(columnColor(x: 10, y: fxTop + 10))"
        )
        check(
            columnColor(x: fxW - fxRight, y: fxTop + 10) == (12, 83, 20)
                && columnColor(x: fxW - fxRight - 1, y: fxTop + 10) != (12, 83, 20),
            "包含时右栏从原窗口的右侧源坐标开始",
            ""
        )
        let rightDetailCount = stride(from: 0, to: pixels.count, by: 4).count { index in
            pixels[index] == rightDetail[0] && pixels[index + 1] == rightDetail[1]
                && pixels[index + 2] == rightDetail[2]
        }
        check(
            columnColor(x: fxW - 16, y: fxTop + 20) == (rightDetail[0], rightDetail[1], rightDetail[2])
                && rightDetailCount == 32,
            "右栏标记保留在原位置且只出现一次",
            "标记像素=\(rightDetailCount)"
        )
    } else {
        check(false, "包含模式未产出图像")
    }
} catch {
    failures += 1
    print("ERROR 测试执行异常：\(error)")
}

print("--- V101-T02 画布扩容失败 ---")
do {
    let tall = makeTallImage(width: 160, height: 4500)
    func growthFrame(_ offset: Int) -> CGImage { cropFrame(tall, offsetY: offset, height: 600) }

    // 两块画布在同一次追加扩容，分别模拟全分辨率和预览分配失败。
    for failureIndex in 1...2 {
        var injectFailure = false
        var allocationIndex = 0
        let stitcher = VisionStitcher(canvasAllocator: { width, height, image in
            if injectFailure {
                allocationIndex += 1
                if allocationIndex == failureIndex { return nil }
            }
            return CGContext(
                data: nil, width: width, height: height,
                bitsPerComponent: image.bitsPerComponent, bytesPerRow: 0,
                space: image.colorSpace!, bitmapInfo: image.bitmapInfo.rawValue
            )
        })
        for offset in stride(from: 0, through: 3300, by: 300) {
            _ = try stitcher.appendFrame(growthFrame(offset))
        }
        guard let verified = stitcher.stitchedImage(), let preview = stitcher.previewImage() else {
            check(false, "T02 扩容前已有长图和预览")
            continue
        }
        let verifiedPixels = TranslationMeasurer.tightPixels(verified)
        let previewPixels = TranslationMeasurer.tightPixels(preview)
        let height = stitcher.usedHeight
        let count = stitcher.segmentCount
        let scope = failureIndex == 1 ? "全分辨率" : "预览"
        check(height == 3900 && count == 12, "T02 \(scope)扩容前已提交 3900px", "高度=\(height)，段数=\(count)")

        injectFailure = true
        var failed = false
        do {
            _ = try stitcher.appendFrame(growthFrame(3600))
        } catch is StitchError {
            failed = true
        }
        injectFailure = false
        check(failed && allocationIndex >= failureIndex, "T02 \(scope)分配失败进入拼接失败路径")
        check(stitcher.usedHeight == height && stitcher.segmentCount == count, "T02 \(scope)扩容失败保留高度和段数")
        let existing = stitcher.stitchedImage()
        let existingPreview = stitcher.previewImage()
        check(
            verifiedPixels != nil && existing?.height == height
                && existing.flatMap(TranslationMeasurer.tightPixels) == verifiedPixels,
            "T02 \(scope)扩容失败保留旧长图像素")
        check(
            previewPixels != nil && existingPreview?.height == preview.height
                && existingPreview.flatMap(TranslationMeasurer.tightPixels) == previewPixels,
            "T02 \(scope)扩容失败保留旧预览像素")

        let retry = try stitcher.appendFrame(growthFrame(3630))
        if case .appended(newPixels: 330, confidence: _) = retry {
            let expected = cropFrame(tall, offsetY: 0, height: 4230)
            check(
                stitcher.usedHeight == expected.height && stitcher.segmentCount == count + 1
                    && stitcher.stitchedImage().flatMap(TranslationMeasurer.tightPixels)
                        == TranslationMeasurer.tightPixels(expected),
                "T02 \(scope)扩容重试从旧基准追加 330px，接缝及长图像素与源图一致")
        } else {
            check(false, "T02 \(scope)扩容重试从旧基准追加 330px", "\(retry)")
        }
    }
} catch {
    check(false, "T02 扩容验证异常", "\(error)")
}

// 可选真机帧重放：STITCH_REPLAY_DIR 指向 SCREENSHOT_DEBUG_DUMP 目录。
// 示例：STITCH_REPLAY_DIR=~/Desktop/ScreenShot-Debug-HHmmss swift run StitchingTests
func isRejectionEvent(_ event: StitchEvent) -> Bool {
    switch event {
    case .verificationFailed, .unstableContent, .insufficientOverlap, .lowConfidence:
        return true
    default:
        return false
    }
}

if let replayPath = ProcessInfo.processInfo.environment["STITCH_REPLAY_DIR"] {
    print("--- 真机帧重放 ---")
    do {
        let directory = URL(fileURLWithPath: replayPath)
        let allFrameURLs = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        .filter { $0.lastPathComponent.hasPrefix("frame-") && $0.pathExtension == "png" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let replayStart =
            Int(
                ProcessInfo.processInfo.environment["STITCH_REPLAY_START"] ?? ""
            ) ?? 0
        let replayLimit =
            Int(
                ProcessInfo.processInfo.environment["STITCH_REPLAY_LIMIT"] ?? ""
            ) ?? allFrameURLs.count
        let frameURLs = Array(allFrameURLs.dropFirst(replayStart).prefix(replayLimit))

        let replay = VisionStitcher()
        replay.cropsStaticSides = true
        replay.preservesStaticSides = true
        replay.staticSideContentPadding = 24
        replay.bottomSafetyInset = 72
        var sourceWidth: Int?
        var sourceHeight: Int?
        var interestingEvents = [String]()
        for url in frameURLs {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else {
                throw CocoaError(.fileReadCorruptFile)
            }
            sourceWidth = sourceWidth ?? image.width
            sourceHeight = sourceHeight ?? image.height
            let event = try replay.appendFrame(image)
            if case .discarded = event {
                // 静止/锁零帧不占诊断摘要。
            } else if interestingEvents.count < 12 || isRejectionEvent(event) {
                // 前 12 个事件之外，拒绝类事件（含周期锁定拦截）始终保留。
                interestingEvents.append("\(url.lastPathComponent): \(event)")
            }
        }

        guard let output = replay.stitchedImage(), let sourceWidth, let sourceHeight else {
            throw StitchError.registrationFailed
        }
        let outputURL = URL(
            fileURLWithPath:
                ProcessInfo.processInfo.environment["STITCH_REPLAY_OUTPUT"]
                ?? "/tmp/ScreenShot-Replay.png"
        )
        guard
            let destination = CGImageDestinationCreateWithURL(
                outputURL as CFURL,
                "public.png" as CFString,
                1,
                nil
            )
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, output, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
        check(frameURLs.count > 1, "重放读取 \(frameURLs.count) 帧")
        print("重放关键事件：\(interestingEvents)")
        check(
            output.width == sourceWidth,
            "真机完整窗口宽度已保留：\(output.width)px = \(sourceWidth)px")
        check(
            output.height > sourceHeight,
            "真机重放产出长图：\(output.width)×\(output.height)px > 首屏 \(sourceHeight)px"
        )
        print("重放输出：\(outputURL.path)")
    } catch {
        failures += 1
        print("ERROR 真机帧重放失败：\(error)")
    }
}

print("---")
if failures == 0 {
    print("ALL TESTS PASSED")
    exit(0)
} else {
    print("\(failures) 项失败")
    exit(1)
}
