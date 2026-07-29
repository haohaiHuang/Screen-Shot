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
    /// alignmentTransform 将浮动图对齐到目标图；Vision 坐标系 y 向上，
    /// 向下滚动 d 像素时内容上移 d，故 ty = +d 即新增内容高度。
    public static func measure(previous: CGImage, current: CGImage) throws -> ShiftMeasurement {
        let request = VNTranslationalImageRegistrationRequest(targetedCGImage: current)
        let handler = VNImageRequestHandler(cgImage: previous, options: [:])
        try handler.perform([request])
        guard let observation = request.results?.first as? VNImageTranslationAlignmentObservation else {
            throw StitchError.registrationFailed
        }
        let t = observation.alignmentTransform
        // 实测：alignmentTransform 将 previous 对齐到 current，ty 取负才是新增内容高度
        return ShiftMeasurement(dy: -Double(t.ty), dx: Double(t.tx), confidence: observation.confidence)
    }
}

/// 一次 appendFrame 的结果
public enum StitchEvent: Sendable, Equatable {
    /// 首帧，直接作为长图起点
    case firstFrame(height: Int)
    /// 有效滚动，已把 current 底部 newPixels 像素追加到长图
    case appended(newPixels: Int, confidence: Float)
    /// 未追加：dy 不足（静止、向上滚动或疑似到底）
    case discarded(dy: Double)
    /// 未追加：配准置信度低于阈值，不静默产出错图（等下一帧重试）
    case lowConfidence(dy: Double, confidence: Float)
}

/// M4 主引擎：逐帧接收画面，Vision 配准测量位移，追加新区域拼出长图
public final class VisionStitcher {
    /// 低于此置信度不追加（PLAN：confidence 低时标记警告，不静默产出错图）
    public var confidenceThreshold: Float = 0.5
    /// 位移低于此像素数视为未滚动/到底
    public var minShift: Double = 1.0

    private var strips: [CGImage] = []
    private var lastFrame: CGImage?

    public init() {}

    public var frameCount: Int { strips.count }

    /// 送入一帧；返回本次处理结果
    public func appendFrame(_ frame: CGImage) throws -> StitchEvent {
        guard let previous = lastFrame else {
            strips = [frame]
            lastFrame = frame
            return .firstFrame(height: frame.height)
        }

        let m = try TranslationMeasurer.measure(previous: previous, current: frame)

        guard m.dy >= minShift else {
            return .discarded(dy: m.dy)
        }
        guard m.confidence >= confidenceThreshold else {
            // 不更新 lastFrame：下一帧与同一基准重测，位移更大更容易过阈值
            return .lowConfidence(dy: m.dy, confidence: m.confidence)
        }

        let newPixels = min(Int(m.dy.rounded()), frame.height)
        let stripRect = CGRect(x: 0, y: frame.height - newPixels, width: frame.width, height: newPixels)
        guard let strip = frame.cropping(to: stripRect) else {
            throw StitchError.registrationFailed
        }
        strips.append(strip)
        lastFrame = frame
        return .appended(newPixels: newPixels, confidence: m.confidence)
    }

    /// 当前拼出的长图（无任何帧时为 nil）
    public func stitchedImage() -> CGImage? {
        guard let first = strips.first else { return nil }
        let totalHeight = strips.reduce(0) { $0 + $1.height }
        let colorSpace = first.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil,
            width: first.width,
            height: totalHeight,
            bitsPerComponent: first.bitsPerComponent,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: first.bitmapInfo.rawValue
        ) else { return nil }

        var y = totalHeight
        for strip in strips {
            // CGContext 默认坐标系原点在左下：从顶部开始依次向下堆放
            y -= strip.height
            context.draw(strip, in: CGRect(x: 0, y: y, width: strip.width, height: strip.height))
        }
        return context.makeImage()
    }

    public func reset() {
        strips = []
        lastFrame = nil
    }
}
