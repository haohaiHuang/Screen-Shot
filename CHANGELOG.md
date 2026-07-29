# Changelog

本项目的所有重要变更都会记录在此文件。

格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，
版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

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
