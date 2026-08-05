public enum StitchQualityWarning: Equatable, Sendable {
    case unstableContent

    public var message: String {
        switch self {
        case .unstableContent:
            "连续多帧无法可靠拼接。请放慢滚动；如果页面包含视频、GIF 或动画，请暂停后继续。"
        }
    }
}

public enum StitchQualityRules {
    /// 至少保留帧高 5% 的重叠区域，才能继续做可靠的像素校验。
    public static func hasSufficientOverlap(dy: Double, frameHeight: Int) -> Bool {
        dy < Double(frameHeight) * 0.95
    }
}

/// 会话级拼接质量状态。只把明确的不可靠配准计为失败，普通静止帧不会触发告警。
public struct StitchQualityTracker: Sendable {
    public let warningThreshold: Int
    public private(set) var consecutiveFailureCount = 0
    public private(set) var warning: StitchQualityWarning?

    public init(warningThreshold: Int = 3) {
        precondition(warningThreshold > 0)
        self.warningThreshold = warningThreshold
    }

    public mutating func record(_ event: StitchEvent) {
        switch event {
        case .firstFrame, .appended:
            consecutiveFailureCount = 0
            warning = nil
        case .lowConfidence, .verificationFailed, .insufficientOverlap, .unexpectedMotion,
             .unstableContent:
            if consecutiveFailureCount < Int.max {
                consecutiveFailureCount += 1
            }
            if consecutiveFailureCount >= warningThreshold {
                warning = .unstableContent
            }
        case .discarded, .limitReached:
            break
        }
    }
}
