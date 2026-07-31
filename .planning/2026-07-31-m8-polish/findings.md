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
- T2 开始时，`WindowCatalog.refresh()` 没有权限 preflight；枚举异常和缩略图全部
  失败都被写成带权限猜测的通用错误，普通 ScreenCaptureKit 错误无法保留真实语义。
- `WindowPickerView` 已有“打开屏幕录制设置”入口，但未授权时仍展示普通“刷新”，
  没有独立“请求权限”动作或授权后重新检查状态。
- macOS SDK 提供 `CGPreflightScreenCaptureAccess` 与 `CGRequestScreenCaptureAccess`
  （macOS 10.15+），可在调用 ScreenCaptureKit 前区分授权状态。
- T2 真机节点发现：`swift run ScreenShot` 运行的是
  `.build/arm64-apple-macosx/debug/ScreenShot` 裸 Mach-O，不存在 `.app`。
- 当前二进制为 ad-hoc 签名，`Info.plist=not bound`、无 Team ID，签名标识为带构建
  哈希的 `ScreenShot-...`；它没有可供 TCC 稳定展示的 app bundle 身份。
- 该进程的父进程是 ChatGPT.app 内的 Codex host，因此当前可用的屏幕录制权限很可能
  归属于宿主 ChatGPT/Codex，而不是名为 Screen-Shot 的独立应用。
- 当前进程无法读取用户 TCC 数据库，不能以数据库查询直接确认归属；但
  “不存在 `.app` + 无绑定 Info.plist + 宿主进程为 ChatGPT”已解释系统设置中没有
  Screen-Shot 独立条目。
- 已在 Git 忽略的 `.build/m8-permission-test-v1/` 生成隔离测试包
  `Screen-Shot Dev.app`，使用稳定 Bundle ID `com.huanghaohai.screenshot.dev`；
  `codesign --verify --deep --strict` 通过，签名工具确认格式为 app bundle 且绑定
  10 项 Info.plist，可用于独立 TCC 真机测试。
- 用户真机确认：点击请求并允许后，权限 UI 没有自动恢复；其余权限相关操作正常。
- 用户进一步确认两点：系统“请求权限”只响应一次，之后不能再次触发；通过授权后
  窗口目录仍没有自动刷新。
- 当前 `requestPermission()` 只在同步返回 `granted == true` 时调用 `refresh()`；
  同时 `refresh()` 在 `isLoading` 时直接返回，因此系统授权结果稍后生效或激活回调
  与请求重叠时，都可能永久丢失这次重新检查。
- 统一日志没有返回该测试进程的 TCC 结果；运行中调试器附加受 macOS 调试权限限制，
  不能直接读取进程内的 preflight 返回值。
- v1 测试包的 ad-hoc designated requirement 仅为构建相关 `cdhash`，每次重新编译
  都会改变，不能跨测试版本复用 TCC 身份；本机没有可用开发者签名证书。
- v2 测试包改用显式稳定 requirement
  `identifier "com.huanghaohai.screenshot.dev"`，签名严格校验通过，可在同一
  Bundle ID 下复测授权后的自动恢复。
- v3 定点日志显示所有 preflight 均为 `false`，权限请求的同步结果也是 `false`，
  因此前置门禁直接返回，ScreenCaptureKit 枚举从未被调用；自动和手工重检确实执行，
  但 macOS 不承认当前进程是系统设置中已授权的客户端。
- 根因是 v1 先以 cdhash-only 身份占用了 `com.huanghaohai.screenshot.dev` 的 TCC
  记录；v2/v3 后改 designated requirement 不能让旧记录自动迁移到新代码身份。
- 下一轮必须使用全新 Bundle ID，并从首次启动起就固定 designated requirement；
  不能靠沿用旧 ID 或自动 `tccutil reset` 修复。
- v4 使用全新 Bundle ID 后，按钮动作日志确认已执行，但
  `CGRequestScreenCaptureAccess()` 返回 `false`、前后 preflight 均为 `false`，
  没有进入 ScreenCaptureKit；需确认系统是否只注册了新权限项而未直接弹窗/授权。
- 在不重置 TCC 的前提下关闭并重新打开同一 v4 测试包后，日志立即变为
  `preflight=true`，且 ScreenCaptureKit 窗口枚举连续成功。由此确认当前 macOS
  的屏幕录制授权对该应用必须在新进程中生效，原进程内自动或手工 refresh 都无效。
- v5 真机确认“退出并重新打开”按钮可完成重启，重启后恢复授权窗口列表。
- 用户提出系统授权选择“以后”后的状态检查。定时轮询不适用：同一进程内 preflight
  不会因设置变化而生效，轮询只会重复得到 false，也不会再次触发系统提示。
- 用户要求删除此前创建的测试实例并重新验证手工刷新。已核对旧实例仅为
  `.build/m8-permission-test-v1` 至 `v5`，涉及两个测试 Bundle ID：
  `com.huanghaohai.screenshot.dev` 与
  `com.huanghaohai.screenshot.permissiontest`。
- Computer Use 直接检查 v2 测试实例，确认运行路径和 Bundle ID 都正确；点击前界面
  已显示“仍未检测到权限……退出并重新打开应用”，点击“重新检查状态”后文本完全
  相同。按钮动作有效，但相同结果没有新的视觉反馈，因此用户感知为“没有反应”。
- 代码复核发现手工检查仍以前置 `CGPreflightScreenCaptureAccess()` 为门禁；既然
  当前进程中的 preflight 已被真机证明可能保持旧值，该路径不可能恢复。手工检查应
  绕过前置值，直接尝试一次 ScreenCaptureKit 枚举，以真实成功或失败决定状态。
- v3 使用全新 Bundle ID 和固定 designated requirement。授权后未退出进程，手工
  真实枚举成功，界面直接从权限提示恢复为窗口列表；证明 ScreenCaptureKit 可热恢复，
  先前“必须重启”的结论只适用于滞后的 CoreGraphics preflight。
- 用户确认 v3 真机验收通过。系统设置的“录屏与系统录音”列表中仅有一个
  `Screen-Shot Manual Refresh Test.app`，对应当前必要的 v3；旧测试身份未显示。
- v2 的 ScreenCapture 授权已精确撤销，测试 App 已移入废纸篓。更早三个 Bundle ID
  已无 LaunchServices 身份，`tccutil` 无法解析，但系统设置确认没有残留可见实例。
- 最终差异复核发现真实枚举开始前会过早清空手工反馈；成功路径无影响，但失败时会
  丢失重启提示。已改为只有枚举和缩略图路径维持 authorized 后才清除反馈。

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
| T2 将权限状态与目录错误分开建模 | 权限是进入 ScreenCaptureKit 前的门禁，枚举/缩略图错误是授权后的运行错误 |
| 权限请求只响应用户按钮 | 系统弹窗不应由普通刷新或应用激活自动触发 |
| 应用重新激活时只做 preflight + refresh | 从系统设置返回即可恢复，同时不会反复弹授权框 |
| 权限撤销时清空窗口与过期选择 | 防止旧 `SCWindow` 继续进入捕获会话 |
| 不让用户为 T2 关闭 ChatGPT 的屏幕录制权限 | 当前开发进程由 ChatGPT/Codex 托管，撤销宿主权限会影响超出项目范围的能力 |
| 请求返回值作为一次性授权提示并尝试真实枚举 | preflight 可能晚于系统允许结果同步；真实 ScreenCaptureKit 成功是更强的授权证据 |
| 合并加载期间到达的权限重检 | 防重入不能以丢失从设置返回的激活事件为代价 |
| 临时测试包使用固定 designated requirement | 仅固定 Bundle ID 不够，默认 ad-hoc 签名会退化为随构建变化的 cdhash 身份 |
| 首次请求后按钮切换为“重新检查权限” | macOS 系统授权提示本身是一次性行为，重复调用不应伪装成可再次请求 |
| 同一批合并重检持续携带授权提示 | 激活事件不能用尚未同步的 preflight 覆盖刚得到的系统允许结果 |
| 新测试身份使用全新 Bundle ID | 已被 cdhash-only 记录占用的旧 ID 不能验证后续稳定签名，且项目禁止自动重置 TCC |
| 重启作为真实枚举失败后的兜底 | 真机证明同进程 preflight 不更新，但用户触发的 ScreenCaptureKit 真实枚举可成功；不能用滞后的 preflight 拦截恢复 |
| 权限检查采用启动、前台激活和用户操作触发，不加定时器 | 事件驱动覆盖可恢复节点；同进程定时轮询无法让 TCC 新授权生效 |
| 请求后同时保留手工检查与重启入口 | 用户应能主动确认当前状态；检查失败需明确说明已在设置开启时仍需重启 |
| 旧测试实例用系统 `trash` 移到废纸篓 | 测试构建可清理，同时保留可恢复性，不直接永久删除 |
| 手工检查必须产生可辨认的新反馈 | 即使权限结果未变化，也要显示检查完成的时间或状态变化，避免相同静态文案让用户误判按钮失效 |
| 手工检查以真实 ScreenCaptureKit 枚举为准 | preflight 在当前进程可能缓存旧值；真实枚举若能成功即可无重启恢复，失败再提示重启 |
| 仅保留 v3 测试授权 | v3 是当前真机验收基准；旧身份精确撤销，不使用会误伤其他应用的全局 TCC reset |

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
