# Screen-Shot

> [English](README.en.md) · 中文

macOS 26+ 原生长截屏工具。选择任意可见应用窗口后，手动滚动内容，应用通过
ScreenCaptureKit 捕获帧流，并使用 Vision 配准实时拼接成长图。

当前公开版本为 [v1.0.0](https://github.com/haohaiHuang/Screen-Shot/releases/tag/v1.0.0)（MIT 许可）。
应用支持窗口选择、Retina 捕获、实时拼接预览、PNG 保存和剪贴板复制，并具备权限恢复、拼接质量告警、导出状态及异常恢复、
动态区域遮罩（视频/GIF/动画）、iPhone 镜像窗口兼容、底部内容自动补回，以及
截取前手动框选固定区域（标题栏/底栏/侧栏）。Ollama 为未来候选能力，未集成。

## 环境要求

- macOS 26+
- Apple Swift 6.2+（Command Line Tools 即可）
- 屏幕录制权限

完整 Xcode 不是当前 SwiftPM 开发流程的必需项。项目使用无框架断言 runner，
因为仅安装 Command Line Tools 时没有 XCTest / swift-testing 模块。

## 安装 v1.0.1 候选版

`main` 分支包含 1.0.1（10）候选源码，适用于搭载 Apple Silicon 的 macOS 26 或更新版本。
运行下方的打包命令后，在 `.build/app/` 找到 `Screen-Shot-1.0.1.dmg` 和校验文件，
并从该目录校验 DMG。

```bash
shasum -a 256 -c Screen-Shot-1.0.1.dmg.sha256
```

校验通过后，打开 DMG 并将 Screen-Shot 拖入「应用程序」。本地候选包采用 ad-hoc
签名，已通过 `codesign --verify --deep --strict`。Developer ID 签名、公证和
干净机器上的默认 Gatekeeper 安装路径由 V1-T04 验收。

## 构建与运行

```bash
./init.sh
swift run ScreenShot
```

`./init.sh` 用 Apple Swift 构建应用并运行四套测试。启动应用时指定 `swift run ScreenShot`。

开发时用 Node.js 22 或更新版本运行 `npm run check`，与 GitHub Actions 使用同一入口。
它检查任务状态、文档链接、Swift 格式、Swift 6 语言模式和 SwiftUI 设计变量，再运行
构建与应用测试。无需执行 `npm install`。首次检查需要下载 SwiftSyntax。
用 `npm run format` 应用 Swift 格式。
发布前可单独运行 `npm run check:packaging`，用故障注入验证打包失败时的产物回滚。

生成具有稳定应用身份的 Release `.app`：

```bash
./scripts/package-app.sh
open .build/app/Screen-Shot.app
```

标准产物为 `.build/app/Screen-Shot.app`，显示名称为 `Screen-Shot`，Bundle ID
为 `com.huanghaohai.screenshot`。当前本地版本使用 ad-hoc 签名；Developer ID
分发签名和公证（V1-T04）留待正式分发阶段。

首次捕获窗口时，macOS 会请求屏幕录制权限。授权后可点击“重新检查状态”直接尝试
恢复窗口列表；如果系统仍未让当前进程生效，再点击“退出并重新打开”。

## 使用流程

1. 启动应用并刷新窗口列表。
2. 选择目标窗口，点击“开始截屏”。
3. 如需手动指定固定区域（标题栏/底栏/侧栏等不随滚动移动的区域），在展示的
   首帧上拖拽四边边界线框选，并可选“最终长图包含固定区域”；不需要可直接
   “跳过设置”使用自动检测。
4. 在目标窗口中手动向下滚动；应用实时显示长图预览和拼接统计。
5. 点击“结束截屏”。
6. 点击“复制到剪贴板”直接粘贴到其他应用，或点击“保存 PNG…”选择输出位置。

如果连续多帧无法可靠拼接，应用会提示放慢滚动；页面包含视频、GIF 或动画时，建议
先暂停再继续。未恢复的质量告警会保留到结束页，提示当前结果可能不完整。

保存面板打开期间不会重复触发第二个面板；取消保存不会显示失败或覆盖上次成功提示。
保存或复制失败后可以直接重试，成功提示会显示文件名和最终图像像素尺寸。

拼接时会把滚动内容与固定侧栏分离处理，结束后恢复完整窗口宽度：顶部窗口栏和
左右固定栏各保留一次，其余高度只延展背景；底部固定层会被排除，避免浏览器链接
预览、悬浮按钮或窗口圆角在每道接缝重复。对于固定顶部、侧栏及页面背景占比较高、
全窗配准被锁在零位移的页面，引擎会改用运动像素进行两级位移复核。

## 调试与帧重放

启用逐帧转储：

```bash
SCREENSHOT_DEBUG_DUMP=1 swift run ScreenShot
```

应用会在桌面创建 `ScreenShot-Debug-HHmmss/`，其中包含每帧 PNG 和 `log.txt`。
这些目录不属于项目源码，完成诊断后可以删除。

重放一次真实捕获：

```bash
STITCH_REPLAY_DIR="$HOME/Desktop/ScreenShot-Debug-HHmmss" \
STITCH_REPLAY_OUTPUT="/tmp/ScreenShot-Replay.png" \
swift run StitchingTests
```

未设置 `STITCH_REPLAY_OUTPUT` 时，默认输出到 `/tmp/ScreenShot-Replay.png`。

## 项目结构

```text
Sources/ScreenShot/
├── WindowPicker/       窗口枚举、缩略图和选择 UI
├── Capture/            单窗口静态捕获与 PNG 保存
├── CaptureEngine/      SCStream 实时帧流
└── CaptureSession/     捕获状态机和实时预览
Sources/ImageExport/     保存/剪贴板导出操作状态
Sources/CapturePermission/ 屏幕录制权限状态与错误分类
Sources/Stitching/      Vision 配准与增量长图画布
Tests/CapturePermissionTests/ 权限状态与重检协调测试
Tests/ExportTests/      导出状态与剪贴板写入—读回测试
Tests/StitchingTests/   合成序列测试和可选真机帧重放
```

## 文档

- [项目规划](docs/PLAN.md)：产品范围、技术选型和路线图
- [M9 收尾任务](docs/M9_TASKS.md)：v0.8.0 产品化收尾的执行顺序和验收条件
- [v1.0 能力规划](docs/V1_PLAN.md)：干净分支、Task 重编号和候选能力边界
- [当前架构](docs/ARCHITECTURE.md)：已实现的数据流、拼接算法和约束
- [界面一致性改善计划](docs/UI_IMPROVEMENT_PLAN.md)：待设计确认的候选任务
- [版本记录](CHANGELOG.md)

## License

[MIT](LICENSE) © 2026 HHHBeWater

## 当前限制

- 仅支持手动向下滚动。
- 长图高度上限为 40,000px。
- 捕获结束时会自动补回 72px 安全区内的稳定底部内容（V1-T02）；若底部存在浮动
  元素则放弃补回，页面绝对底部仍可能少约 72px。
- 视频、GIF 或窗口动画区域会被自动检测并遮罩。Vision 位移配准使用原始帧，重叠
  校验按当前帧坐标跳过被遮罩的图块。大面积动态内容可能触发放慢滚动提示。
- 极端低纹理页面（均匀背景）尾部内容可能被多裁（V1-T03 partial）。
