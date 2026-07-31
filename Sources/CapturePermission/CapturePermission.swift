public enum ScreenCapturePermissionState: Equatable, Sendable {
    case checking
    case authorized
    case denied

    public var canEnumerateWindows: Bool {
        self == .authorized
    }
}

public enum ScreenCapturePermissionFeedback {
    public static func manualCheckMessage(isAuthorized: Bool) -> String? {
        guard !isAuthorized else { return nil }
        return "仍未检测到权限。若已在系统设置中开启，请退出并重新打开应用。"
    }
}

public struct ScreenCapturePermissionFlow: Sendable {
    public private(set) var state: ScreenCapturePermissionState

    public init(initialState: ScreenCapturePermissionState = .checking) {
        state = initialState
    }

    public mutating func beginCheck() {
        state = .checking
    }

    @discardableResult
    public mutating func resolve(isAuthorized: Bool) -> Bool {
        state = isAuthorized ? .authorized : .denied
        return isAuthorized
    }
}

public struct PermissionRefreshDecision: Equatable, Sendable {
    public let shouldRefresh: Bool
    public let enumerationAllowed: Bool

    public init(shouldRefresh: Bool, enumerationAllowed: Bool) {
        self.shouldRefresh = shouldRefresh
        self.enumerationAllowed = enumerationAllowed
    }
}

public struct PermissionRefreshCoordinator: Sendable {
    public private(set) var isRunning = false
    private var hasPendingRefresh = false
    private var activeEnumerationAllowed = false
    private var pendingEnumerationAllowed = false

    public init() {}

    /// 返回 true 表示调用方应立即执行；运行中收到的请求会合并到下一轮。
    @discardableResult
    public mutating func request(enumerationAllowed: Bool = false) -> Bool {
        guard !isRunning else {
            hasPendingRefresh = true
            pendingEnumerationAllowed = pendingEnumerationAllowed || enumerationAllowed
            return false
        }
        isRunning = true
        activeEnumerationAllowed = enumerationAllowed
        return true
    }

    /// 完成当前轮。若期间收到过请求，保持 running 并返回下一轮需要携带的授权提示。
    public mutating func complete() -> PermissionRefreshDecision {
        guard hasPendingRefresh else {
            isRunning = false
            activeEnumerationAllowed = false
            return PermissionRefreshDecision(
                shouldRefresh: false,
                enumerationAllowed: false
            )
        }

        let enumerationAllowed = activeEnumerationAllowed || pendingEnumerationAllowed
        activeEnumerationAllowed = enumerationAllowed
        hasPendingRefresh = false
        pendingEnumerationAllowed = false
        return PermissionRefreshDecision(
            shouldRefresh: true,
            enumerationAllowed: enumerationAllowed
        )
    }
}

public enum WindowCatalogIssue: Equatable, Sendable {
    case enumerationFailed(String)
    case thumbnailCaptureFailed
    case relaunchFailed(String)

    public var message: String {
        switch self {
        case .enumerationFailed(let detail):
            "无法读取窗口列表：\(detail)"
        case .thumbnailCaptureFailed:
            "窗口列表已读取，但缩略图捕获全部失败。请稍后重试。"
        case .relaunchFailed(let detail):
            "无法重新打开应用：\(detail)"
        }
    }
}
