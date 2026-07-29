# Changelog

本项目的所有重要变更都会记录在此文件。

格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，
版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [0.4.0] - 2026-07-29

### 新增

- M4 VisionStitcher 主引擎：新 `Stitching` 库目标，`TranslationMeasurer`（VNTranslationalImageRegistrationRequest 平移配准）+ `VisionStitcher`（逐帧追加新区域拼长图，置信度门槛、静止帧丢弃）
- 无框架断言测试 runner：`StitchingTests` executable 目标（CLT 无 XCTest 的替代方案），`init.sh` 改为执行 `swift run StitchingTests`
- 合成滚动序列测试：11 组滚动步长（37~400px）位移误差全部 0.00px（验收 < 2px）、端到端长图高度精确、逐像素内容一致性抽样、水平位移 sanity、静止帧丢弃

### 修正

- 配准符号：`alignmentTransform` 将 previous 对齐到 current，dy 需对 ty 取负（实测确认）
- 长图合成：CGContext 默认坐标系原点在左下，strip 须从顶部向下堆放（原实现会倒序堆叠）

### 已知特性记录

- 水平等距周期结构（如等宽分栏线）可使 dx 锁定到相邻周期（误差为间距倍数）；dy 不受影响，拼接只消费 dy 故天然免疫
- SCStream 实时帧流接入随 M6 预览一并落地（M4 仅交付引擎与单测）

## [0.3.0] - 2026-07-29

### 新增

- M3 单窗口静态截图：`WindowCapture`（SCScreenshotManager 按 `pointPixelScale` 全分辨率捕获，Retina 正确）+ NSSavePanel 保存 PNG（ImageIO 编码，文件名自动清洗）
- ContentView「开始截屏」按钮启用：捕获状态防重入、成功后显示文件名与像素尺寸、失败显示错误信息

## [0.2.0] - 2026-07-28

### 新增

- M2 窗口枚举与选择：`WindowCatalog`（SCShareableContent 枚举可见窗口，过滤自身/小窗/非常规层）+ 缩略图选择器（SCScreenshotManager 逐窗口缩略图，LazyVGrid 卡片）
- 屏幕录制权限缺失时的橙色警告与「打开屏幕录制设置」跳转按钮
- 底部选中状态栏与「开始截屏」按钮占位（M3/M4 启用）

### 修正

- 选中态配色遵循 macOS 规范：硬编码 `.blue`/`.green` 改为系统强调色（`.tint` + `accentColor.opacity(0.2)` 玻璃着色）

## [0.1.0] - 2026-07-28

### 新增

- Harness 开发保障框架：`AGENTS.md`、`feature_list.json`、`progress.md`、`init.sh`、`session-handoff.md`
- 项目规划文档 `docs/PLAN.md` v0.3：Vision 主引擎 + Ollama 可选语义增强、Liquid Glass UI、SwiftPM 构建
- M1 工程骨架：SwiftPM executable（macOS 26），SwiftUI 入口与 Liquid Glass 风格空白窗口（`glassEffect` + `.glass` 按钮）

### 环境限制记录

- 本机仅 Command Line Tools（无完整 Xcode）：`#Preview` 宏、XCTest、swift-testing 均不可用；测试目标推迟至 M4，`init.sh` 检测到 Xcode 才执行 `swift test`
