import CapturePermission
import Foundation

var failures = 0

@MainActor
func check(_ condition: Bool, _ name: String) {
    if condition {
        print("PASS  \(name)")
    } else {
        failures += 1
        print("FAIL  \(name)")
    }
}

print("--- 屏幕录制权限状态 ---")

var flow = ScreenCapturePermissionFlow()
check(flow.state == .checking, "初始状态为 checking")
check(!flow.state.canEnumerateWindows, "检查中不枚举窗口")

check(!flow.resolve(isAuthorized: false), "拒绝权限时不允许枚举")
check(flow.state == .denied, "拒绝后进入 denied")
check(!flow.state.canEnumerateWindows, "denied 不允许枚举窗口")

flow.beginCheck()
check(flow.state == .checking, "重新检查先进入 checking")
check(flow.resolve(isAuthorized: true), "授权后允许枚举")
check(flow.state == .authorized, "授权后进入 authorized")
check(flow.state.canEnumerateWindows, "authorized 允许枚举窗口")

flow.beginCheck()
check(!flow.resolve(isAuthorized: false), "权限撤销后停止枚举")
check(flow.state == .denied, "权限撤销后回到 denied")

print("--- 普通目录错误与权限分离 ---")

let enumerationIssue = WindowCatalogIssue.enumerationFailed("测试错误")
check(
    enumerationIssue.message == "无法读取窗口列表：测试错误",
    "枚举错误保留底层原因"
)
check(
    !enumerationIssue.message.contains("权限"),
    "普通枚举错误不猜测为权限问题"
)
check(
    WindowCatalogIssue.thumbnailCaptureFailed.message.contains("缩略图"),
    "缩略图失败有独立错误"
)
check(
    !WindowCatalogIssue.thumbnailCaptureFailed.message.contains("权限"),
    "缩略图失败不猜测为权限问题"
)
check(
    WindowCatalogIssue.relaunchFailed("测试错误").message
        == "无法重新打开应用：测试错误",
    "重新打开失败保留底层原因"
)
check(
    ScreenCapturePermissionFeedback.manualCheckMessage(isAuthorized: false)
        == "仍未检测到权限。若已在系统设置中开启，请退出并重新打开应用。",
    "未授权的手工检查立即产生明确反馈"
)
check(
    ScreenCapturePermissionFeedback.manualCheckMessage(isAuthorized: true) == nil,
    "已授权的手工检查不保留警告"
)

print("--- 权限重检协调 ---")

var coordinator = PermissionRefreshCoordinator()
check(coordinator.request(), "首个重检立即执行")
check(coordinator.isRunning, "执行期间标记为 running")
check(!coordinator.request(), "运行中的重复重检不并发执行")
check(
    !coordinator.request(enumerationAllowed: true),
    "真实枚举许可到达时合并到下一轮"
)

let repeated = coordinator.complete()
check(repeated.shouldRefresh, "加载期间的重检不会丢失")
check(repeated.enumerationAllowed, "合并后的真实枚举许可被保留")
check(coordinator.isRunning, "下一轮继续保持 running")

let completed = coordinator.complete()
check(!completed.shouldRefresh, "无待处理请求时结束")
check(!coordinator.isRunning, "全部完成后解除 running")

var grantedCoordinator = PermissionRefreshCoordinator()
check(
    grantedCoordinator.request(enumerationAllowed: true),
    "真实枚举许可可启动首轮重检"
)
check(!grantedCoordinator.request(), "激活事件合并到授权后的重检")
let grantedRepeat = grantedCoordinator.complete()
check(
    grantedRepeat.shouldRefresh && grantedRepeat.enumerationAllowed,
    "合并重检不会丢失当前真实枚举许可"
)
_ = grantedCoordinator.complete()

print("---")
if failures == 0 {
    print("ALL CAPTURE PERMISSION TESTS PASSED")
    exit(0)
} else {
    print("\(failures) 项失败")
    exit(1)
}
