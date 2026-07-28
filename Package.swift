// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ScreenShot",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "ScreenShot",
            path: "Sources/ScreenShot"
        )
        // 测试目标待 M4 加入：本机 CLT 工具链无 XCTest/Testing 模块，
        // 届时用无框架断言可执行目标或安装 Xcode 后恢复 testTarget
    ]
)
