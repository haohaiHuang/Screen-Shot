import AppKit
import CapturePermission
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// 可选择的窗口条目（对 SCWindow 的轻量封装）
struct WindowInfo: Identifiable, Hashable {
    let id: CGWindowID
    let title: String
    let appName: String
    let frame: CGRect
    /// 原始 SCWindow，供缩略图捕获与后续 M3/M4 捕获会话使用
    let scWindow: SCWindow

    static func == (lhs: WindowInfo, rhs: WindowInfo) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// 窗口目录：枚举当前可见窗口并为每个窗口生成缩略图
@MainActor
final class WindowCatalog: ObservableObject {
    @Published private(set) var windows: [WindowInfo] = []
    @Published private(set) var thumbnails: [CGWindowID: CGImage] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var permissionState: ScreenCapturePermissionState = .checking
    @Published private(set) var hasRequestedPermission = false
    @Published private(set) var permissionFeedback: String?
    @Published private(set) var issue: WindowCatalogIssue?

    var errorMessage: String? { issue?.message }

    private static let thumbWidth = 320
    private var permissionFlow = ScreenCapturePermissionFlow()
    private var refreshCoordinator = PermissionRefreshCoordinator()

    func refresh(enumerationAllowed: Bool = false) async {
        guard refreshCoordinator.request(enumerationAllowed: enumerationAllowed) else { return }
        isLoading = true

        var currentEnumerationAllowed = enumerationAllowed
        while true {
            await performRefresh(enumerationAllowed: currentEnumerationAllowed)
            let decision = refreshCoordinator.complete()
            guard decision.shouldRefresh else { break }
            currentEnumerationAllowed = decision.enumerationAllowed
        }
        isLoading = false
    }

    private func performRefresh(enumerationAllowed: Bool) async {
        issue = nil
        permissionFlow.beginCheck()
        permissionState = permissionFlow.state
        let preflightGranted = CGPreflightScreenCaptureAccess()
        let isAuthorized = enumerationAllowed || preflightGranted
        guard permissionFlow.resolve(isAuthorized: isAuthorized) else {
            permissionState = permissionFlow.state
            clearContent()
            return
        }
        permissionState = permissionFlow.state

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let ownPID = ProcessInfo.processInfo.processIdentifier

            windows = content.windows
                .filter { $0.windowLayer == 0 }                       // 常规应用窗口
                .filter { $0.owningApplication?.processID != ownPID } // 排除自身
                .filter { $0.frame.width >= 200 && $0.frame.height >= 150 } // 过滤过小工具窗
                .map {
                    WindowInfo(
                        id: $0.windowID,
                        title: $0.title ?? "",
                        appName: $0.owningApplication?.applicationName ?? "未知应用",
                        frame: $0.frame,
                        scWindow: $0
                    )
                }

            await loadThumbnails()
            if permissionState == .authorized {
                permissionFeedback = nil
            }
        } catch {
            let preflightAfterFailure = CGPreflightScreenCaptureAccess()
            if !preflightAfterFailure {
                _ = permissionFlow.resolve(isAuthorized: false)
                permissionState = permissionFlow.state
                clearContent()
            } else {
                windows = []
                thumbnails = [:]
                issue = .enumerationFailed(error.localizedDescription)
            }
        }
    }

    func requestPermission() async {
        guard !isLoading else { return }
        isLoading = true
        issue = nil

        let requestGranted = CGRequestScreenCaptureAccess()
        hasRequestedPermission = true
        isLoading = false
        await refresh(enumerationAllowed: requestGranted)
    }

    func recheckPermission() async {
        let isAuthorized = CGPreflightScreenCaptureAccess()
        permissionFeedback = ScreenCapturePermissionFeedback.manualCheckMessage(
            isAuthorized: isAuthorized
        )
        // macOS 可能在当前进程内继续返回旧的 preflight 结果。手工检查时允许
        // ScreenCaptureKit 做一次真实枚举；只有真实枚举也失败才维持拒绝状态。
        await refresh(enumerationAllowed: true)
    }

    func relaunchApplication() {
        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else {
            issue = .relaunchFailed("当前开发运行方式不是独立 .app，请手动退出后重新打开。")
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(
            at: appURL,
            configuration: configuration
        ) { [weak self] _, error in
            Task { @MainActor in
                if let error {
                    self?.issue = .relaunchFailed(error.localizedDescription)
                } else {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
    }

    private func loadThumbnails() async {
        var result: [CGWindowID: CGImage] = [:]
        for window in windows {
            let filter = SCContentFilter(desktopIndependentWindow: window.scWindow)
            let config = SCStreamConfiguration()
            let scale = CGFloat(Self.thumbWidth) / window.frame.width
            config.width = Self.thumbWidth
            config.height = max(1, Int(window.frame.height * scale))
            config.showsCursor = false
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                result[window.id] = image
            }
        }
        thumbnails = result
        if result.isEmpty && !windows.isEmpty {
            if !CGPreflightScreenCaptureAccess() {
                _ = permissionFlow.resolve(isAuthorized: false)
                permissionState = permissionFlow.state
                clearContent()
            } else {
                issue = .thumbnailCaptureFailed
            }
        }
    }

    private func clearContent() {
        windows = []
        thumbnails = [:]
    }
}
