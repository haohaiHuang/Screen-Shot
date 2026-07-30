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
        state = state &* 6364136223846793005 &+ 1442695040888963407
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
        let r = rng.nextDouble(), g = rng.nextDouble(), b = rng.nextDouble()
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

// MARK: - 测试

do {
    let width = 400, tallHeight = 3000, frameHeight = 600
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
        check(err < 2.0,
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
        check(abs(m.dx - actual) < 2.0,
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
    check(heightErr <= frames.count / 2 + 1,
          "长图高度 \(stitched?.height ?? -1) ≈ \(expectedHeight)",
          "偏差 \(heightErr)px")

    // 3) 内容一致性：远离接缝采样若干行，与源图对应行（容忍 ±1px 舍入）逐像素一致
    print("--- 内容一致性抽样 ---")
    if let stitched,
       let stitchedData = TranslationMeasurer.tightPixels(stitched),
       let tallData = TranslationMeasurer.tightPixels(tall) {
        let bpr = width * 4
        func row(_ data: Data, _ y: Int) -> [UInt8] {
            Array(data[(y * bpr)..<(y * bpr + width * 4)])
        }
        var mismatched = 0, sampled = 0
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
    check(TranslationMeasurer.verifyOverlap(previous: pair.0, current: pair.1, dy: correctDY),
          "正确 dy=\(correctDY) 通过校验")
    check(!TranslationMeasurer.verifyOverlap(previous: pair.0, current: pair.1, dy: correctDY + 30),
          "错位 dy=\(correctDY + 30) 被拒绝")
    check(!TranslationMeasurer.verifyOverlap(previous: pair.0, current: pair.1, dy: correctDY - 25),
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

    // 7) 底部静态边距（Arc 式窗口底边距）：不应被当作新内容重复拼入
    print("--- 底部静态边距 ---")
    let margin = 16
    let contentH = frameHeight - margin

    // tightPixels 行序 = 图像行序（探针实测，不翻转）
    func topDownRows(_ image: CGImage) -> [UInt8] {
        Array(TranslationMeasurer.tightPixels(image)!)
    }
    func imageFromBytes(_ bytes: [UInt8], width w: Int, height h: Int) -> CGImage {
        CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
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
            let noise = ((r &* 2654435761) ^ (x &* 40503) ^ (seed &* 97)) % 13 - 6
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
    check(TranslationMeasurer.measureStaticBottom(previous: mFrames[1], current: mFrames[2], maxHeight: 100) == margin,
          "measureStaticBottom 实测边距 = \(margin)")

    // 现象留档：整帧直接测量会被静态边距锁到 dy≈0——这是生产代码补偿路径
    // （measureStaticBottom 实测边距→裁剪内容区重测）存在的前提，若未来 macOS
    // Vision 行为变化使此断言失败，应重新评估补偿路径的必要性
    let raw = try TranslationMeasurer.measure(previous: mFrames[0], current: mFrames[1])
    check(abs(raw.dy) < 1.0, "整帧测量被静态边距锁到 dy≈0（补偿路径前提）",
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
        var mMismatched = 0, mSampled = 0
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
    check(TranslationMeasurer.measureStaticBottom(previous: wFrames[1], current: wFrames[2], maxHeight: 100) > wMargin,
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
        var wMismatched = 0, wSampled = 0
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

    // 9) 固定左右栏：浏览器侧栏/窗口边框不随页面滚动，不应进入每个追加 strip。
    // 真机缺陷表现为左下链接预览地址和两侧圆角在每道接缝重复。
    print("--- 固定左右栏裁剪 ---")
    let sideLeft = 40, sideRight = 20
    let sideFrameWidth = width + sideLeft + sideRight
    let sideBPR = sideFrameWidth * 4
    func sideFrame(_ offset: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(sideBPR * frameHeight)
        for y in offset..<(offset + frameHeight) {
            for x in 0..<sideLeft {
                let v = UInt8(80 + x % 7)
                bytes.append(contentsOf: [v, v, v, 255])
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
    let sideStitcher = VisionStitcher()
    sideStitcher.cropsStaticSides = true
    for frame in sideFrames {
        _ = try sideStitcher.appendFrame(frame)
    }
    if let sideImage = sideStitcher.stitchedImage() {
        check(sideImage.width == width,
              "固定左右栏被裁掉：输出宽 \(sideImage.width) = 内容宽 \(width)")
    } else {
        check(false, "固定左右栏拼接未产出图像")
    }
} catch {
    failures += 1
    print("ERROR 测试执行异常：\(error)")
}

// 可选真机帧重放：STITCH_REPLAY_DIR 指向 SCREENSHOT_DEBUG_DUMP 目录。
// 示例：STITCH_REPLAY_DIR=~/Desktop/ScreenShot-Debug-131847 swift run StitchingTests
if let replayPath = ProcessInfo.processInfo.environment["STITCH_REPLAY_DIR"] {
    print("--- 真机帧重放 ---")
    do {
        let directory = URL(fileURLWithPath: replayPath)
        let frameURLs = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        .filter { $0.lastPathComponent.hasPrefix("frame-") && $0.pathExtension == "png" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }

        let replay = VisionStitcher()
        replay.cropsStaticSides = true
        replay.bottomSafetyInset = 32
        var sourceWidth: Int?
        for url in frameURLs {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            sourceWidth = sourceWidth ?? image.width
            _ = try replay.appendFrame(image)
        }

        guard let output = replay.stitchedImage(), let sourceWidth else {
            throw StitchError.registrationFailed
        }
        let outputURL = URL(fileURLWithPath:
            ProcessInfo.processInfo.environment["STITCH_REPLAY_OUTPUT"]
                ?? "/tmp/ScreenShot-Replay.png"
        )
        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            "public.png" as CFString,
            1,
            nil
        ) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, output, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
        check(frameURLs.count > 1, "重放读取 \(frameURLs.count) 帧")
        check(output.width < sourceWidth,
              "真机固定侧栏已裁剪：\(sourceWidth)px → \(output.width)px")
        check(output.height > 880, "真机重放产出长图：\(output.width)×\(output.height)px")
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
