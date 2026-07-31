/// PNG 保存的终止结果。用户取消与失败分开建模，取消不会覆盖上一次有效反馈。
public enum ExportSaveOutcome: Equatable, Sendable {
    case success(fileName: String, width: Int, height: Int)
    case cancelled
    case failure(String)
}

/// 剪贴板复制是同步操作，只需要记录最终结果。
public enum ExportCopyOutcome: Equatable, Sendable {
    case success(width: Int, height: Int)
    case failure(String)
}

/// 最近一次已完成导出操作的用户反馈。
public enum ExportFeedback: Equatable, Sendable {
    case saved(fileName: String, width: Int, height: Int)
    case copied(width: Int, height: Int)
    case saveFailure(String)
    case copyFailure(String)

    public var message: String {
        switch self {
        case .saved(let fileName, let width, let height):
            "已保存：\(fileName)（\(width)×\(height)px）"
        case .copied(let width, let height):
            "已复制到剪贴板（\(width)×\(height)px）"
        case .saveFailure(let reason):
            "保存失败：\(reason)"
        case .copyFailure(let reason):
            "复制失败：\(reason)"
        }
    }

    public var isFailure: Bool {
        switch self {
        case .saveFailure, .copyFailure:
            true
        case .saved, .copied:
            false
        }
    }
}

/// 导出操作的纯状态核心：保存中的重复请求会被拒绝，取消保留上一次反馈。
public struct ExportOperationState: Equatable, Sendable {
    public private(set) var isSaving = false
    public private(set) var feedback: ExportFeedback?

    public init() {}

    /// 返回 false 表示已经有保存面板在进行中，调用方不应再次创建面板。
    @discardableResult
    public mutating func beginSaving() -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        return true
    }

    public mutating func finishSaving(_ outcome: ExportSaveOutcome) {
        guard isSaving else { return }
        isSaving = false

        switch outcome {
        case .success(let fileName, let width, let height):
            feedback = .saved(fileName: fileName, width: width, height: height)
        case .cancelled:
            break
        case .failure(let reason):
            feedback = .saveFailure(reason)
        }
    }

    public mutating func recordCopy(_ outcome: ExportCopyOutcome) {
        guard !isSaving else { return }

        switch outcome {
        case .success(let width, let height):
            feedback = .copied(width: width, height: height)
        case .failure(let reason):
            feedback = .copyFailure(reason)
        }
    }
}
