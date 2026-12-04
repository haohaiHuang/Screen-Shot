// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ScreenShot",
    platforms: [.macOS(.v26)],
    targets: [
        .target(
            name: "ImageExport",
            path: "Sources/ImageExport"
        ),
        .target(
            name: "CaptureLifecycle",
            path: "Sources/CaptureLifecycle"
        ),
        .target(
            name: "CapturePermission",
            path: "Sources/CapturePermission"
        ),
        .target(
            name: "Stitching",
            path: "Sources/Stitching"
        ),
        .target(
            name: "ScreenShotCore",
            dependencies: ["CaptureLifecycle", "CapturePermission", "ImageExport", "Stitching"],
            path: "Sources/ScreenShot"
        ),
        .executableTarget(
            name: "ScreenShot",
            dependencies: ["ScreenShotCore"],
            path: "Sources/ScreenShotApp"
        ),
        // 无框架断言 runner：CLT 工具链无 XCTest/Testing 模块，
        // 用普通 executable + assert 式检查 + 退出码代替 testTarget
        .executableTarget(
            name: "StitchingTests",
            dependencies: ["Stitching"],
            path: "Tests/StitchingTests"
        ),
        .executableTarget(
            name: "ExportTests",
            dependencies: ["ImageExport"],
            path: "Tests/ExportTests"
        ),
        .executableTarget(
            name: "CaptureLifecycleTests",
            dependencies: ["CaptureLifecycle", "ScreenShotCore"],
            path: "Tests/CaptureLifecycleTests"
        ),
        .executableTarget(
            name: "CapturePermissionTests",
            dependencies: ["CapturePermission"],
            path: "Tests/CapturePermissionTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
