import CoreGraphics
import Foundation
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
    if let stitched {
        let tallData = tall.dataProvider!.data! as Data
        let stitchedData = stitched.dataProvider!.data! as Data
        let bytesPerRowTall = tall.bytesPerRow, bytesPerRowS = stitched.bytesPerRow
        func row(_ data: Data, _ bpr: Int, _ y: Int) -> [UInt8] {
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
                let sRow = row(stitchedData, bytesPerRowS, y)
                let matched = (-1...1).contains { row(tallData, bytesPerRowTall, y + $0) == sRow }
                if !matched { mismatched += 1 }
            }
            y += 97
        }
        check(sampled > 0 && mismatched == 0, "采样 \(sampled) 行，不一致 \(mismatched) 行")
    }

    // 4) 静止帧：dy≈0 应丢弃不追加
    print("--- 静止帧丢弃 ---")
    let idle = VisionStitcher()
    _ = try idle.appendFrame(frames[0])
    let event = try idle.appendFrame(frames[0])
    if case .discarded = event {
        check(idle.frameCount == 1, "静止帧未追加（\(event)）")
    } else {
        check(false, "静止帧应 discarded", "实际 \(event)")
    }
} catch {
    failures += 1
    print("ERROR 测试执行异常：\(error)")
}

print("---")
if failures == 0 {
    print("ALL TESTS PASSED")
    exit(0)
} else {
    print("\(failures) 项失败")
    exit(1)
}
