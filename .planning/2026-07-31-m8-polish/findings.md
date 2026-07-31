# Findings & Decisions: M8 打磨

## Requirements

- 用户要求先把 M8 梳理为明确 Task，再按 Task 顺序执行。
- 每个 Task 必须有清晰边界、依赖、验收标准和验证方式。
- 当前基线为 `v0.6.1`，下一里程碑为 `feat-009 / M8 打磨`。

## Research Findings

- 权限处理目前是事后推断：`WindowCatalog.refresh()` 捕获异常或全部缩略图失败时显示
  通用文案，没有独立的权限状态模型或启动前 preflight。
- “打开屏幕录制设置”入口已经存在，可在 Task 中复用；无需重新设计整套权限页面。
- `WindowInfo` 持有枚举时的 `SCWindow`，进入捕获前没有重新确认目标窗口仍存在。
- `StitchSession.State` 只有 `capturing / finished / failed`。对象创建后立即显示
  `capturing`，无法区分“正在启动”“正在停止”“已达高度上限”等状态。
- 捕获视图在捕获中也允许直接“返回”，但没有先调用 `FrameCapture.stop()`；这是
  明确的生命周期缺口。
- `FrameCapture` 没有设置 `SCStreamDelegate`，目标窗口关闭或流异常时缺少结构化回调；
  `AsyncStream` 正常结束后，`StitchSession.start()` 也不会自动改变状态。
- `ingest()` 发生拼接异常时只把状态改为 `failed`，没有同步停止底层捕获。
- `finish()` 在没有任何有效帧时仍切换为 `finished`；导出按钮随后出现，但保存和复制
  因 `finalImage == nil` 静默无动作。
- 达到 40,000px 高度上限会自动结束，但没有告诉用户结束原因。
- 低置信度和重叠校验失败目前只有累计数字，没有阈值、解释或恢复建议。
- 保存失败和复制失败已有文本反馈；保存取消、导出进行中、防重复点击尚未建模。
- `FrameCapture` 约 10fps，`AsyncStream` 默认无显式缓冲上限；慢处理场景可能积压帧。
- 当前没有动态视频/动画检测。M8 更适合做持续不稳定提示，不应在本阶段引入局部
  动态区域遮罩或浏览器注入。
- 最后一屏额外 72px 尾部仍是已知限制。安全补回需要区分页面内容与固定浮层，
  当前没有可靠输入可恢复被遮挡内容，因此明确延后，不列入 M8。
- 自动化测试目前只有 `StitchingTests` 与 `ExportTests`，会话状态机没有可注入的
  捕获依赖；测试 M8 状态转换需要先建立最小测试缝，不宜把真实 ScreenCaptureKit
  直接塞进无框架 runner。
- `SCStreamConfiguration.width/height` 会固定输出像素缓冲区；窗口在捕获期间缩放时，
  `CGImage.width/height` 不一定变化，不能用于可靠判断窗口几何变化。
- `SCStreamFrameInfo.contentRect` 是每帧实际内容在捕获表面中的区域，可用于检测捕获
  期间的窗口尺寸变化；非 `.complete` 帧不应送入拼接器。

## Technical Decisions

| Decision | Rationale |
|---|---|
| 使用独立 `.planning/2026-07-31-m8-polish/` | 避免与项目正式 `progress.md` 冲突，并支持跨会话恢复 |
| 先修生命周期，再做提示和导出 | 生命周期错误会影响后续所有状态文案与验收 |
| 最后一屏安全补回不列入 M8 | 无法从已被覆盖的像素恢复原页面内容，贸然追加会回归固定浮层和圆角 |
| 动态内容只做检测提示 | 局部遮罩需要新的图像分割机制，超出 M8 打磨范围 |
| 删除 M8 的“无 Ollama 提示”交付描述 | Ollama 功能尚未实现，给不存在的增强添加缺席提示会制造死 UI |
| T1 使用独立 `CaptureLifecycle` 纯状态核心 | 当前 CLT 没有 XCTest；独立 target 可由无框架 runner 验证状态转换 |
| 帧流改为 `AsyncThrowingStream` 且只缓冲最新 2 帧 | 流错误可到达会话，同时避免 Vision 暂时落后时无限积压旧帧 |
| 捕获期间帧尺寸变化直接失败 | 静默重置会把不同窗口几何拼进同一长图，明确失败更安全 |
| 用每帧 `contentRect` 而不是输出图尺寸锁定窗口几何 | 输出画布尺寸在启动时固定，会让基于 `CGImage` 的检查假通过 |

## Issues Encountered

| Issue | Resolution |
|---|---|
| 项目根目录已有正式 `progress.md` | 使用 planning-with-files 的隔离计划目录 |
| Swift 6 将测试 runner 的全局可变状态隔离到 MainActor | 无框架断言辅助函数显式标注 `@MainActor` |

## Resources

- `feature_list.json`
- `docs/PLAN.md`
- `docs/ARCHITECTURE.md`
- `session-handoff.md`
- `Sources/ScreenShot/WindowPicker/WindowCatalog.swift`
- `Sources/ScreenShot/CaptureEngine/FrameCapture.swift`
- `Sources/ScreenShot/CaptureSession/StitchSession.swift`
- `Sources/ScreenShot/CaptureSession/CaptureSessionView.swift`
- `Sources/CaptureLifecycle/CaptureLifecycle.swift`
- `Tests/CaptureLifecycleTests/main.swift`

## Visual/Browser Findings

- 本次规划阶段尚无新增视觉材料。
