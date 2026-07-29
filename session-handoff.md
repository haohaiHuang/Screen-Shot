# Session Handoff

## Current Objective

- Goal: macOS 任意窗口长截屏工具（规划见 `docs/PLAN.md` v0.3）
- Current status: M1 骨架、M2 窗口选择器、M3 单窗口静态截图已完成并打 tag；M4 未开始
- Branch / commit: `main`（v0.3.0 tag 指向 M3 功能提交）

## Completed This Session

- [x] feat-004 M3：`Capture/WindowCapture.swift`（全分辨率捕获 + NSSavePanel/PNG 保存）+ ContentView 按钮接通
- [x] 用户真机验收通过（内容一致 + Retina 正确）
- [x] M4 测试基架方案定案：无框架断言 runner（executable 目标，assert + 退出码），装 Xcode 仅为可选项

## Verification Evidence

| Check | Command | Result | Notes |
|---|---|---|---|
| 构建 | `swift build` | 通过 | 修正两处编译错误后 Build complete |
| 真机验收 | `swift run` + 手动截图保存 | 用户确认「验证无问题」 | PNG 内容一致、Retina 像素尺寸正确 |
| 环境检查 | `./init.sh` | 通过 | 测试阶段 SKIP（CLT 无 XCTest/Testing） |

## Files Changed

- 新增 `Sources/ScreenShot/Capture/WindowCapture.swift`
- 修改 `Sources/ScreenShot/ContentView.swift`（按钮接通 + 状态文案）
- 更新 `feature_list.json` / `progress.md` / `CHANGELOG.md`（v0.3.0）

## Decisions Made

- Retina 捕获：`SCContentFilter.pointPixelScale`（Float→CGFloat）× `contentRect` 得到物理像素尺寸
- PNG 编码用 ImageIO（CGImageDestination），不经 NSImage
- M4 测试基架：无框架断言 runner，不依赖 XCTest

## Blockers / Risks

- 屏幕录制权限已授权给当前 debug 二进制；二进制路径变化后 TCC 可能重新询问
- Ollama 无视觉模型（仅 qwen2.5 文本模型）——不阻塞 M4（Vision 主引擎无外部依赖）

## Next Session Startup

1. Read `AGENTS.md`.
2. Read `feature_list.json` and `progress.md`.
3. Review this handoff.
4. Run `./init.sh` before editing.

## Recommended Next Step

- feat-005 M4 VisionStitcher 主引擎：SCStream 帧流 + Vision 平移配准拼接。
  第一步先实施测试基架（无框架断言 runner：新 executable 目标，合成滚动序列，断言位移误差 < 2px），
  再实现配准逻辑。详见 `docs/PLAN.md`「拼接核心流程」。
