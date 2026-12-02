public enum CaptureCompletionReason: Equatable, Sendable {
    case user
    case heightLimit
    case cancelled
}

public enum CaptureFailure: Equatable, Sendable {
    case start(String)
    case stream(String)
    case streamEnded
    case stitching(String)
    case firstFrameExceedsHeightLimit(limit: Int)
    case stopping(String)
    case bitmapSizeChanged
    case noFrames
    case frameSizeChanged(
        expectedWidth: Int,
        expectedHeight: Int,
        actualWidth: Int,
        actualHeight: Int
    )

    public var message: String {
        switch self {
        case .start(let detail):
            "捕获启动失败：\(detail)。请确认目标窗口仍存在且屏幕录制权限有效。"
        case .stream(let detail):
            "捕获流已中断：\(detail)。请重新选择目标窗口后再试。"
        case .streamEnded:
            "捕获流意外结束。目标窗口可能已关闭或不可用，请重新选择窗口。"
        case .stitching(let detail):
            "拼接失败：\(detail)。请重新开始截屏。"
        case .firstFrameExceedsHeightLimit(let limit):
            "首帧与要保留的固定区域超过 \(limit) px 高度上限。请返回后缩小目标窗口，或调整固定区域设置。"
        case .stopping(let detail):
            "停止捕获失败：\(detail)。请返回窗口列表后重试。"
        case .bitmapSizeChanged:
            "捕获位图尺寸发生变化。请返回后重新截屏。"
        case .noFrames:
            "没有获得可导出的画面。请确认目标窗口可见并重新开始截屏。"
        case .frameSizeChanged(
            let expectedWidth,
            let expectedHeight,
            let actualWidth,
            let actualHeight
        ):
            "捕获期间窗口尺寸从 \(expectedWidth)×\(expectedHeight) 变为 " +
            "\(actualWidth)×\(actualHeight)。为避免错图，请保持窗口大小不变后重新截屏。"
        }
    }
}

public enum CapturePhase: Equatable, Sendable {
    case starting
    case capturing
    case finishing
    case finished(CaptureCompletionReason)
    case failed(CaptureFailure)

    public var canFinish: Bool {
        self == .capturing
    }

    public var canExport: Bool {
        switch self {
        case .finished(.user), .finished(.heightLimit):
            true
        default:
            false
        }
    }

    public var isActive: Bool {
        switch self {
        case .starting, .capturing, .finishing:
            true
        case .finished, .failed:
            false
        }
    }

    public var statusText: String {
        switch self {
        case .starting:
            "正在启动"
        case .capturing:
            "捕获中"
        case .finishing:
            "正在结束"
        case .finished(.heightLimit):
            "已达高度上限"
        case .finished(.user):
            "已结束"
        case .finished(.cancelled):
            "已取消"
        case .failed:
            "捕获失败"
        }
    }
}

public struct CaptureLifecycle: Sendable {
    public private(set) var phase: CapturePhase = .starting

    public init() {}

    @discardableResult
    public mutating func didStart() -> Bool {
        guard phase == .starting else { return false }
        phase = .capturing
        return true
    }

    @discardableResult
    public mutating func beginFinishing() -> Bool {
        switch phase {
        case .starting, .capturing:
            phase = .finishing
            return true
        case .finishing, .finished, .failed:
            return false
        }
    }

    @discardableResult
    public mutating func didFinish(reason: CaptureCompletionReason) -> Bool {
        guard phase == .finishing else { return false }
        phase = .finished(reason)
        return true
    }

    @discardableResult
    public mutating func fail(_ failure: CaptureFailure) -> Bool {
        switch phase {
        case .starting, .capturing, .finishing:
            phase = .failed(failure)
            return true
        case .finished, .failed:
            return false
        }
    }
}

public struct CaptureFrameSizeValidator: Sendable {
    public private(set) var expectedWidth: Int?
    public private(set) var expectedHeight: Int?

    public init() {}

    public mutating func validate(width: Int, height: Int) -> CaptureFailure? {
        guard let expectedWidth, let expectedHeight else {
            self.expectedWidth = width
            self.expectedHeight = height
            return nil
        }
        guard expectedWidth == width, expectedHeight == height else {
            return .frameSizeChanged(
                expectedWidth: expectedWidth,
                expectedHeight: expectedHeight,
                actualWidth: width,
                actualHeight: height
            )
        }
        return nil
    }
}
