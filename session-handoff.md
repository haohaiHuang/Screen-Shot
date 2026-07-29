# Session Handoff

## Current Objective

- Goal: macOS 任意窗口长截屏工具（规划见 `docs/PLAN.md` v0.3）
- Current status: M1~M4 已完成并打 tag（v0.1.0~v0.4.0）；M5 未开始
- Branch / commit: `main`（v0.4.0 tag 指向 M4 功能提交）

## Completed This Session

- [x] feat-004 M3 单窗口静态截图（v0.3.0，用户真机验收通过）
- [x] feat-005 M4 VisionStitcher 主引擎（v0.4.0）：Stitching 库 + 无框架断言 runner，合成序列单测全 PASS（位移误差 0.00px，验收 < 2px）

## Verification Evidence

| Check | Command | Result | Notes |
|---|---|---|---|
| 全量验证 | `./init.sh` | 通过 | build + StitchingTests 全绿 |
| 拼接单测 | `swift run StitchingTests` | ALL TESTS PASSED | 11 组步长 37~400px，位移误差 0.00px |
| M3 真机 | `swift run` + 手动保存 PNG | 用户确认「验证无问题」 | 内容一致 + Retina 正确 |

## Files Changed

- 新增 `Sources/Stitching/VisionStitcher.swift`、`Sources/ScreenShot/Capture/WindowCapture.swift`、`Tests/StitchingTests/main.swift`
- 修改 `Sources/ScreenShot/ContentView.swift`、`Package.swift`（三目标）、`init.sh`（跑 runner）
- 更新 `feature_list.json` / `progress.md` / `CHANGELOG.md`

## Decisions Made

- 测试基架：无框架断言 runner（executable + 退出码），CLT 下替代 XCTest
- 配准：dy = -alignmentTransform.ty；strip 从 CGContext 顶部向下堆放
- 拼接只消费 dy：水平周期内容的 dx 周期锁定对结果无影响（实测记录于代码注释）
- SCStream 实时帧流接入随 M6 落地，M4 只交付引擎 + 单测

## Blockers / Risks

- 屏幕录制权限绑定 debug 二进制路径，路径变化后 TCC 可能重新询问
- Ollama 无视觉模型——不阻塞 M6/M7；M5 需要用户拉取 qwen2.5vl 之类模型才能实测

## Next Session Startup

1. Read `AGENTS.md`.
2. Read `feature_list.json` and `progress.md`.
3. Review this handoff.
4. Run `./init.sh` before editing.

## Recommended Next Step

- 按用户既定顺序，M5（Ollama 增强）可跳过或最后做 → 建议直接 **feat-007 M6 实时拼接预览**：
  SCStream 帧流捕获选中窗口 → VisionStitcher 逐帧拼接 → 实时长图预览 + 引擎状态可见。
  验收：浏览器/文档窗口滚出正确长图。CaptureEngine/ 按 PLAN.md 架构新增。
