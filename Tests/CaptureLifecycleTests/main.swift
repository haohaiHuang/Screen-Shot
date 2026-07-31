import CaptureLifecycle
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

print("--- 捕获生命周期状态转换 ---")

var normal = CaptureLifecycle()
check(normal.phase == .starting, "初始状态为 starting")
check(normal.didStart(), "starting 可进入 capturing")
check(normal.phase == .capturing && normal.phase.canFinish, "capturing 可主动结束")
check(!normal.didStart(), "重复启动被拒绝")
check(normal.beginFinishing(), "capturing 可进入 finishing")
check(!normal.beginFinishing(), "重复结束被拒绝")
check(normal.didFinish(reason: .user), "finishing 可完成为 user")
check(normal.phase.canExport, "用户正常结束后可导出")
check(!normal.fail(.streamEnded), "完成后不会被迟到的流回调改写")

var limited = CaptureLifecycle()
_ = limited.didStart()
_ = limited.beginFinishing()
_ = limited.didFinish(reason: .heightLimit)
check(limited.phase == .finished(.heightLimit), "高度上限结束原因保留")
check(limited.phase.canExport, "达到高度上限仍可导出已有长图")

var cancelled = CaptureLifecycle()
check(cancelled.beginFinishing(), "启动中允许取消")
check(cancelled.didFinish(reason: .cancelled), "取消形成终态")
check(!cancelled.phase.canExport, "取消后不可导出")

var failed = CaptureLifecycle()
_ = failed.didStart()
check(failed.fail(.streamEnded), "捕获中可进入失败态")
check(failed.phase == .failed(.streamEnded), "流意外结束原因保留")
check(!failed.beginFinishing(), "失败后不能再次结束")

let changed = CaptureFailure.frameSizeChanged(
    expectedWidth: 800,
    expectedHeight: 600,
    actualWidth: 1000,
    actualHeight: 700
)
check(
    changed.message.contains("800×600") && changed.message.contains("1000×700"),
    "尺寸变化错误包含前后尺寸"
)

var sizes = CaptureFrameSizeValidator()
check(sizes.validate(width: 800, height: 600) == nil, "首帧锁定尺寸")
check(sizes.validate(width: 800, height: 600) == nil, "相同尺寸继续捕获")
check(
    sizes.validate(width: 801, height: 600) == .frameSizeChanged(
        expectedWidth: 800,
        expectedHeight: 600,
        actualWidth: 801,
        actualHeight: 600
    ),
    "尺寸变化产生明确失败"
)

print("---")
if failures == 0 {
    print("ALL CAPTURE LIFECYCLE TESTS PASSED")
    exit(0)
} else {
    print("\(failures) 项失败")
    exit(1)
}
