// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ScreenShot",
    platforms: [.macOS(.v26)],
    targets: [
        .target(
            name: "Stitching",
            path: "Sources/Stitching"
        ),
        .executableTarget(
            name: "ScreenShot",
            dependencies: ["Stitching"],
            path: "Sources/ScreenShot"
        ),
        // 无框架断言 runner：CLT 工具链无 XCTest/Testing 模块，
        // 用普通 executable + assert 式检查 + 退出码代替 testTarget
        .executableTarget(
            name: "StitchingTests",
            dependencies: ["Stitching"],
            path: "Tests/StitchingTests"
        )
    ]
)
