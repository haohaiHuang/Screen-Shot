# Changelog

本项目的所有重要变更都会记录在此文件。

格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，
版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [0.1.0] - 2026-07-28

### 新增

- Harness 开发保障框架：`AGENTS.md`、`feature_list.json`、`progress.md`、`init.sh`、`session-handoff.md`
- 项目规划文档 `docs/PLAN.md` v0.3：Vision 主引擎 + Ollama 可选语义增强、Liquid Glass UI、SwiftPM 构建
- M1 工程骨架：SwiftPM executable（macOS 26），SwiftUI 入口与 Liquid Glass 风格空白窗口（`glassEffect` + `.glass` 按钮）

### 环境限制记录

- 本机仅 Command Line Tools（无完整 Xcode）：`#Preview` 宏、XCTest、swift-testing 均不可用；测试目标推迟至 M4，`init.sh` 检测到 Xcode 才执行 `swift test`
