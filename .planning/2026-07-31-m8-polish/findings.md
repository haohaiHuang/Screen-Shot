# Findings & Decisions: M8 打磨

## Requirements

- 用户要求先把 M8 梳理为明确 Task，再按 Task 顺序执行。
- 每个 Task 必须有清晰边界、依赖、验收标准和验证方式。
- 当前基线为 `v0.6.1`，下一里程碑为 `feat-009 / M8 打磨`。

## Research Findings

- M8-T3 启动基线干净，`./init.sh` 全绿；现有架构已经区分
  `lowConfidence`、`verificationFailed`、`discarded` 和 `appended`，因此本 Task
  应在会话层增加连续失败状态和 UI 告警，不改 Vision 配准算法。
- `StitchSession` 目前只有累计低置信度/校验失败计数，没有连续失败状态；成功追加
  也不会清除任何告警。`CaptureSessionView` 只在状态栏显示橙色累计数字，没有
  可操作的恢复建议。
- `.discarded` 同时承载静止、向上滚动、几何校准不足和两帧缺少重叠等不同原因。
  M8-T3 要保证静止不误报，同时覆盖快速滚动，因此需要把“位移接近整帧、重叠不足”
  从普通 discarded 中分离为明确的质量失败事件。
- `VisionStitcher` 有两处“位移达到帧高 95%”门禁：初始几何锁定前和锁定后重测。
  两处都应返回新的 `insufficientOverlap` 事件；其余 discarded 保持普通静止/无新增
  语义，避免改变已有统计。
- 最小可测状态模型是 `StitchQualityTracker`：连续记录 low confidence、
  verification failed 和 insufficient overlap；第三次失败显示统一告警；first frame
  或 appended 清零；discarded 不增不减，因此长时间静止不会产生误报。
- 近整屏快速滚动的合成帧只保留 20px 重叠时，Vision 会锁到无关负位移而不是返回
  真实大位移；因此不能用该图像稳定覆盖 95% 门禁。门禁应提取为确定性纯规则测试，
  真机快速滚动仍可能通过低置信度、校验失败或重叠不足任一路径累计告警。
- 当前实现以 3 次连续明确质量失败为告警阈值；警告文案同时覆盖放慢滚动和暂停
  视频/GIF/动画。普通 discarded 不改变连续失败状态，成功 appended 或新首帧清零。
- 明显反向位移（绝对值至少达到 8px）不再混入普通 discarded，而是
  `unexpectedMotion`；这覆盖快速滚动/动态内容造成的错误负位移，也会提示仅支持的
  向下慢速滚动路径。接近 0 的静止帧仍不计失败。
- 首轮真机动态测试未出现告警。Computer Use 读取结束页统计：长图 2,045px、
  appended 100、普通 discarded 138、last confidence 1.00，且 low confidence、
  verification failed、insufficient overlap 均为 0。由此排除“告警已触发但 UI
  隐藏”，问题是动态场景没有产生当前跟踪器认定的质量失败事件。
- 排名假设：① 动态帧仍被高置信度追加；② 失败被成功追加穿插导致连续阈值清零；
  ③ 局部动态撕裂被整帧抽样平均稀释；④ 旧二进制（证据最弱）。
- 定点转储 `ScreenShot-Debug-132931` 共 171 帧，直接推翻假设 ①/②：后段
  frame 117–170 连续产生 `verificationFailed`，其中 frame 118–170 的 dy 固定为
  166px；按当前 tracker 第三帧就应触发告警。问题已从“检测不到动态内容”收敛为
  “会话已收到连续失败，但用户未看到告警 UI”。
- 精确解析得到 70 次 verification failure，最大连续 56 帧（frame 115–170）；
  结束页 AX 同时显示累计失败 70，证明会话发布计数有效。当前 UI 仅在
  `state == .capturing` 时显示 banner，用户点击结束后 banner 立即消失，这是最符合
  现象的根因：用户在目标窗口滚动期间容易错过，回到结束页又无法看到。
- 构建二进制与测试 App 可执行文件哈希不同，但 App bundle 重签名会修改 Mach-O
  签名区，不能据此判定旧版本；需以嵌入文案或去签名后的内容比较核对。
- 当前 CLT 环境没有 SwiftUI/XCTest 视图测试缝隙，无法用纯 runner 断言条件视图是否
  渲染；使用 tracker 断言锁定“结束事件不清除 warning”，再以同一真机复现后的
  Accessibility 文本是否包含告警作为原始红/绿反馈环。
- 修复后原始真机环转绿：`ScreenShot-Debug-135909` 包含 70 次 unexpected motion、
  22 次 verification failure，最大连续失败 79 帧；结束页 AX 明确包含完整恢复建议
  和“当前结果可能不完整，建议重新截取”。
- 最终根因不是阈值或检测器，而是展示生命周期：质量状态持续存在，SwiftUI 却在
  `state != capturing` 时主动移除 banner。预防措施是让质量状态决定可见性，捕获
  状态只决定文案语气；结束页继续暴露未恢复风险。
- 最终差异审查发现 unexpected motion 被累计到普通 discarded，使状态栏把动态干扰
  误标为“未滚动/重复”。已拆为独立累计计数，保持统计语义与事件分类一致。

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
- 用户在 M8 最终真机验收后确认：视频、GIF 和窗口动画不阻塞 v0.7.0；稳定帧采样、
  动态区域检测与单帧冻结独立进入 `feat-010 / M9`。M8 的契约保持为检测持续异常、
  告警并建议暂停。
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
- M8-T4 启动基线 `./init.sh` 全绿，现有 `ExportTests` 只覆盖剪贴板写入—读回与
  像素尺寸保持；保存进行中、取消、失败、重试及重复触发尚无状态测试。
- 当前 `StitchSession.save()` 在首次 `await` 前没有保存中门禁，快速连续点击会创建
  多个并发任务和多个 `NSSavePanel`；UI 按钮也始终可用。
- `WindowCapture.savePNG()` 已用 `nil` 区分用户取消，现有会话恰好不会覆盖先前消息；
  这一正确语义需要进入纯状态测试，避免后续把取消误报为失败。
- 导出反馈当前只有可变字符串，无法验证失败后是否恢复为可重试；适合在现有
  `ImageExport` target 增加无 AppKit 面板依赖的纯 `ExportOperationState`。
- `CapturePhase.canExport` 只在成功生成 `finalImage` 后进入，但结束页仍应显式使用
  会话级 `canExport`（生命周期可导出且最终图存在），使 UI 条件直接表达产品约束。
- 保存操作在 `StitchSession.save()` 首次挂起前调用 `beginSaving()`，Swift
  MainActor 上连续创建的 Task 会先完成该同步门禁，因此第二次请求不会创建保存面板。
- 剪贴板写入是同步 MainActor 操作，没有可感知的中间帧；T4 对复制路径记录明确的
  成功/失败结果，并在保存面板活动期间禁用复制，避免互相覆盖反馈。
- 用户真机确认：连续点击只出现一个保存面板；取消不覆盖成功结果；再次保存正常；
  复制后的长图可在真实应用中粘贴且尺寸不变。T4 自动化与真机验收闭环。
- M8-T5 启动时仓库干净，`./init.sh` 全绿；最高 Git 标签为 `v0.6.1`，
  `CHANGELOG.md` 尚未记录 0.7.0，需在最终矩阵确认后统一收尾。
- T1–T4 已分别留有真机证据：生命周期异常、权限恢复、动态内容告警、不同窗口尺寸
  与多栏/圆角拼接、PNG 取消/重试及剪贴板粘贴。T5 应复用已通过的同版本链路证据，
  只补最终构建后的完整冒烟，不重复破坏性重置系统权限。
- 对照 `docs/M8_TASKS.md` 的真机矩阵，既有证据明确覆盖半屏和大屏，但未单独记录
  小窗口；动态播放路径已有告警证据，暂停动态内容未单独记录。可用一次“小窗口 +
  暂停视频/动画 + 正常结束”的最终冒烟同时补齐，不需要重跑整套破坏性异常矩阵。
- T5 小窗口冒烟暴露恢复缺口：会话内尺寸变化检测正确，但返回选择页后仍保留原
  `WindowInfo/SCWindow` 快照；用户观察到重新开始仍使用旧尺寸，说明恢复动作缺少
  重新枚举或将选择映射到同一 windowID 的最新快照。
- Computer Use 确认最小复现：Tabbit AX 截图已是约 1200×656，但重新开始后的
  Screen-Shot 状态仍显示 891px 初始画布、0 个追加段。反馈环能区分“会话处于
  capturing”与“真正使用新窗口尺寸”，修复后应降为约 656px 并能继续追加。
- 代码证据锁定根因：`ContentView` 返回后确实调用 `catalog.refresh()`，
  `WindowCatalog` 也会按当前 frame 创建新的 `WindowInfo/SCWindow`；但
  `onChange(of: catalog.windows)` 只检查旧选择的 ID 是否仍存在，从不把
  `selection` 替换为同一 ID 的新对象。随后 `sessionWindow = selection` 继续把旧
  `SCWindow` 交给 `FrameCapture`，其 `SCContentFilter.contentRect` 因此仍生成旧画布。
- 返回后的 refresh 在独立 Task 中异步执行，选择页会先出现；即使修正映射，快速点击
  “开始截屏”仍可能抢在 refresh 完成前使用旧对象。正确修复需让返回流程等待重新
  枚举并完成选择映射后再退出会话页，消除竞态。
- 真机证伪 H3：在返回页手工点击“刷新”并等待完成后再次开始，画布仍为旧的 891px。
  因此目录枚举确实执行但 selection 对象没有替换；H1/H4 为根因，H2 是其后果。
- 修复后同一 Computer Use 环转绿：尺寸失败后的返回流程等待枚举，选择映射到最新
  同 ID 快照；重新开始显示 552px，与目标实际 1003×552 一致。根因结论为
  “旧 selection 对象未替换 + 返回刷新竞态”。
- `WindowInfo.==` 只比较 `windowID`，所以同一窗口 frame/SCWindow 更新时，
  `.onChange(of: catalog.windows)` 可能因数组仍相等而不触发。改用
  `onReceive(catalog.$windows)`，确保手工刷新、前台刷新等每次发布都映射新快照。
- 用户与 Computer Use 均确认第二层症状：新会话尺寸已正确更新，但目标内容滚动后
  appended 仍为 0、discarded 持续上升。selection 修复必要但不充分；下一步比较
  新会话滚动前后真实捕获帧哈希，区分流冻结与拼接误判。
- 第二次会话转储的连续 PNG 哈希每帧均不同，且尺寸稳定为 1409×611，证明
  ScreenCaptureKit 新流并未冻结、continuation 也持续产出；滚动前事件却全部为
  `discarded(dy: -0.0)`。下一步聚焦配准输入画布与实际内容区域。
- 视觉对比 `frame-0113` 与 `frame-0579`：主内容已从 “What are they saying?”
  明显滚到视频卡片区域，但左侧标签栏和顶部浏览器/页面导航保持不动；引擎仍持续
  `dy=-0.0`。根因进一步收敛为几何锁定前的全窗配准被大面积固定区域锁零，导致
  永远无法进入依赖首个有效位移的固定栏检测，自举死锁。
- 已通过返回选择页停止诊断采集；`ScreenShot-Debug-144324` 固定为 3,528 张
  `1409×611` 帧和 1 份日志，连续两次计数一致。先前运行中记录的 1,453 帧只是
  尚在增长的中途快照，后续重放以固定后的完整目录为准。
- 相邻样本 `frame-0490` → `frame-0495` 明确包含一次向下滚动：窗口侧栏、浏览器
  工具栏及页面导航保持原位，正文从标题/推文卡片移动到推荐卡片/视频区域。这一帧对
  可用于局部候选配准探针，避免把视频轮播本身的水平动画误认作垂直滚动。
- 更细的相邻滚动帧 `frame-0493` → `frame-0494` 上，全帧和左/中/右局部裁剪都
  仍得到 `dy≈0`；页面固定点阵背景不只存在于侧栏/顶部，因此区域硬裁无法解决。
  将两帧同坐标几乎未变化的像素置黑后再配准，阈值 4/8/12/20 均稳定得到
  `dy=222、dx=5、confidence=1.0`。这支持“运动像素掩码作为零位移兜底”假设。
- 跨 5 帧的较远样本上运动掩码会因重叠不足/横向轮播产生错误位移，说明兜底必须
  使用独立的最近帧参考，并对水平漂移设门禁；不能始终拿首帧与远端当前帧做掩码。
- 确定性回归模型采用 300px 固定侧栏、180px 固定顶部与 400px 滚动正文：全帧
  Vision 稳定锁 `dy≈0`，正文裁剪可测 `dy=60`。新增运动像素测量后同样恢复
  `dy=60`，并使端到端结果从 700×600 首屏变为长图。
- 运动兜底只在常规配准和底部补偿仍低于 `minShift` 时启用；静止像素用两组弱且
  不相关的确定性噪声替换，随后裁到运动包围盒。使用独立近邻参考避免远帧失配，
  水平漂移门禁为 `max(8px, 宽度×1%)`，成功追加后再同步主参考与运动参考。
- 几何锁定时必须继续用原始首帧重建画布，而固定栏检测使用最近运动帧对；否则为
  解决自举而更新近邻参考会把真正的第一屏丢掉。
- 运动兜底不能沿用旧侧栏检测：真机 `frame-0492` → `0493` 上旧算法得到
  `left=324/right=704`，只剩 425px 中栏。按列统计同坐标运动比例后得到
  `left=241/right=6`，结合 24px 内容回退形成 `left=217/right=0`，与实际
  Tabbit 侧栏边界一致。
- 运动路径的逐像素重叠校验会被固定顶部、点阵背景和视频动画否决；同一真机帧对
  在 128px/320px 两级探针分别测得 `222.18/223.54px`，误差 <1%，且
  `dx=3.7px`。最终以两级位移差 `≤ max(4px, 8%)` 作为运动路径专用一致性门禁，
  同时继续保留 1% 水平漂移、置信度和 95% 重叠门禁。
- 完整 3,528 帧重放最终从 1409×611 首屏转为 1409×774 长图，关键事件为
  `frame-0493 appended 34px`、`frame-0494 appended 223px`。输出中的卡片叠影
  来自诊断期间等待数分钟后页面横向轮播已变化，属于既有动态内容质量边界。
- 用户最终真机确认“捕获中缩放失败 → 返回 → 重新选择 → 再次开始”恢复路径通过。
  M8 的异常恢复矩阵已闭环。
- 视频、GIF 和窗口动画不存在跨时间点唯一正确的长图语义；M9 采用“滚动停止后的
  稳定帧采样 + 持续动态区域冻结为单帧画面”作为目标，不在 v0.7.0 内扩张实现。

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
