# Session Handoff

## Current Objective

- Goal: macOS 任意窗口长截屏工具（规划见 `docs/PLAN.md` v0.3）
- Current status: M1 骨架、M2 窗口选择器已完成并打 tag；M3 未开始
- Branch / commit: `main` @ `26107dd`（tag v0.2.0 指向 M2 功能点 `cd4ade8`）

## Completed This Session

- [x] Harness 五件套装（AGENTS.md / feature_list.json / progress.md / init.sh / session-handoff.md）
- [x] 规划文档 `docs/PLAN.md` v0.3（Vision 主引擎 + Ollama 可选增强，经用户确认反转优先级）
- [x] M1 SwiftPM 骨架 + Liquid Glass 窗口（v0.1.0）
- [x] M2 窗口枚举 + 缩略图选择器（v0.2.0），选中态配色按用户反馈修正为系统强调色
- [x] CHANGELOG.md 建立；Git 初始化，v0.1.0 / v0.2.0 两个 tag

## Verification Evidence

| Check | Command | Result | Notes |
|---|---|---|---|
| 构建 | `swift build` | 通过 | M1/M2 均验证 |
| 运行 | `swift run` | 进程存活，窗口正常 | 用户真机确认 M1 外观、M2 枚举与选中 |
| 环境检查 | `./init.sh` | 通过 | 测试阶段 SKIP（CLT 无 XCTest/Testing） |

## Files Changed

- `Package.swift`、`Sources/ScreenShot/{ScreenShotApp,ContentView}.swift`
- `Sources/ScreenShot/WindowPicker/{WindowCatalog,WindowPickerView}.swift`
- Harness 全套 + `docs/PLAN.md` + `CHANGELOG.md` + `.gitignore`

## Decisions Made

- 任意窗口滚动截屏 / Swift 原生 / 普通窗口形态 / Liquid Glass UI / 最低 macOS 26
- 拼接：Vision 主引擎（像素测量），Ollama 仅作可选语义增强（默认关闭，缺席静默降级）
- SwiftPM 构建（本机无完整 Xcode）；测试目标推迟至 M4（CLT 无 XCTest/Testing 模块）
- 开发顺序：M2→M3→M4→M6→M7，M5（Ollama）可跳过或最后做

## Blockers / Risks

- **M4 前需解决测试基架**：装 Xcode，或写无框架断言 runner
- 屏幕录制权限已授权给当前 debug 二进制；二进制路径变化后 TCC 可能重新询问
- Ollama 无视觉模型（仅 qwen2.5 文本模型）——当前不阻塞任何里程碑

## Next Session Startup

1. Read `AGENTS.md`.
2. Read `feature_list.json` and `progress.md`.
3. Review this handoff.
4. Run `./init.sh` or the documented verification command before editing.

## Recommended Next Step

- feat-004 M3：对选中窗口静态截图并保存 PNG（验收：图与窗口内容一致、Retina 正确）。
  启用 ContentView 中「开始截屏」按钮，复用 WindowCatalog 里的 SCContentFilter 捕获路径，
  导出用 NSSavePanel + NSImage PNG 编码。开发顺序已经用户确认。
