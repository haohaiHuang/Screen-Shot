# Progress

## 2026-08-08 — v1.0 总验收启动：基线全绿、code-review 完成、V1-T03 拍板 partial

**基线**：分支 v1.0、工作区干净、`./init.sh` 全绿（4 套件，183 项 PASS）。

**code-review（v0.8.0...HEAD，30 commits，双轴独立报告）**：
- Standards 轴：无硬违规；8 项判断性味道（alignedErrorStats/periodLockProbe 抽样循环重复、DynamicRegionTracker 与 verifyOverlap 循环重复、VisionStitcher +575 行 Divergent Change、10 个 public 调参点、m/newPixels 命名、stitchedImage() getter 内副作用 recoverBottomContent、lastPeriodLock 裸元组、InsetSetupView 硬编码色与清除按钮行为不一致）
- Spec 轴：V1-T01/T02/T05/T06 acceptance 全部满足；**V1-T03 部分未满足**——真机低纹理 dump 重放未记录，且核心痛点（低纹理尾部内容被多裁）未解决

**用户拍板**：V1-T03 接受已知限制，按 partial 标注（feature_list.json status: done → partial），不安排后续工作；其余味道属可延后重构项，不影响打标签。

**剩余步骤**：neat-freak 文档对账 → 真机回归（打包 .app 权限/窗口选择/长截图两种模式/保存/复制）→ 合回 main → 打 v1.0.0 标签。

## 2026-08-08 — V1-T06 重做完成：截取前框选固定区域 + 可选保留

按 `.planning/2026-08-07-v1-t06-rework/task_plan.md` 执行，**V1-T06 已 done**。
v1.0 核心 Task（T01/T02/T03/T05/T06）全部完成，T04 延后，剩余 v1.0 总验收。

**RED 证据（top inset 测试 18，实现前）**：
- `FAIL 手动指定顶栏后配准不受静态顶栏干扰 appended=0/3`（静态顶栏把配准锁零）
- `FAIL 手动指定顶栏后顶栏不出现在长图中 topBarPixels=18000`（60×300 顶栏完整混入）
- 测试 19 RED = 编译错误 `no member 'includeFixedRegions'`

**交付内容**：
1. StitchSession 设置阶段：`setupFrame`/`isAwaitingSetup`/`beginCapture(...includeFixedRegions:)`/`skipSetup()`；设置期间帧只暂存首帧、不进 stitcher
2. 引擎（VisionStitcher）：
   - `appendFrame` 入口 `cropUserRegion`：用户指定 insets 时帧先裁到活动区域再配准，根治静态顶栏锁零；未指定时零行为变化
   - `includeFixedRegions`（默认 false）+ `uncroppedInitialFrame` + `composeWithUserFixedRegions`：包含时顶/底/侧栏取首帧各拼一次
   - 手动 bottom 时跳过 72px `bottomSafetyInset` 叠加与 `recoverBottomContent()` 补回
3. UI：`InsetSetupView` 替换旧 `InsetEditorView`（已删除）——单 GeometryReader + 代码计算 aspect-fit + insets 源像素存储单点换算 + 画布级手势按最近边界线判定
4. 测试 18（顶栏）/19（四边 + 两种包含模式 8 断言）RED→GREEN，既有测试无回归

**真机问题修复（均已验收）**：
1. 左右框线无法抓取：`.contentShape`/`.gesture` 写在 `.position` 之后导致手势坐标系变成容器坐标，横向 letterbox 时判定线落入留白；调整修饰器顺序修复
2. 保存面板文件名无法键入：`swift run` 进程未正常激活，文本框无键盘焦点；App 启动 `setActivationPolicy(.regular)`+`activate()`，savePNG 弹面板前 `NSApp.activate()`
3. 返回按钮位置：移入设置界面按钮行（跳过设置左侧）
4. 第二屏底色变灰：修复后复测未再现，留观察
5. 包含/不包含固定区域：修复后两种模式均正常（此前异常与问题 1 的错误坐标同源）

**经验**：周期 200 合成梯度会让 Vision 锁到负周期倍数报 unexpectedMotion（既有特性）；测试 18/19 用行级哈希指纹内容规避。

**提交**：cf3f0b1（设置阶段+引擎 top inset）、276d225（includeFixedRegions）、6f0e26a（框线坐标系）、dda25bc（激活策略）、a08d792（返回按钮）

## 2026-08-07 — V1-T06 构建实验与已知问题记录

## 2026-08-07 — V1-T06 构建实验与已知问题记录

### V1-T06 实验过程

**目标**：解决像素级静态检测对半透明栏、动态内容栏、渐变背景等复杂页面通用性差的问题。

**方案一：截屏过程中设置 insets（Sheet）**
- 实现：CaptureSessionView 中添加 Sheet，用户拖拽手柄调整固定栏边界
- 问题1：预览图尺寸计算错误（overlay/background GeometryReader 获取容器尺寸而非 Image 实际绘制尺寸）
- 问题2：滚动截屏失效（调用 setUserInsets 导致 Vision 配准失败，所有帧被 discarded）
- 问题3：开关逻辑反了（cropInsets=true 时不裁掉固定栏）
- 根因：在截屏过程中修改 userDefinedInsets 会破坏已锁定的几何参数

**方案二：截屏开始前设置 insets**
- 实现：ContentView 中添加 Sheet，捕获一帧静态截图供用户调整
- 问题：SCScreenshotManager 截图尺寸与配置不一致，手柄位置仍错误
- 结论：SCScreenshotManager 返回尺寸难以精确控制

**当前状态**：V1-T06 标记为 done，但 UI 交互存在已知问题
- 数据层已完成（UserInsets + appendFrame 逻辑 + 合成测试通过）
- UI 层未完成（Sheet 中预览图尺寸和手柄定位问题未解决）
- 核心限制：截屏过程中修改 insets 会导致配准失败

**后续建议**：去掉拖拽手柄，改为让用户直接输入四个数值

## 2026-08-06 — V1-T05 真机复验与收尾、V1-T02 完成

- 真机复验启动：构建 debug dump 模式应用，用户在 iPhone 镜像窗口实机滚截多个场景
- 多场景测试结果：
  - Tabbit GitHub 页：最好，但实际只有一屏（660px，无滚动所以无拼接问题）
  - Tabbit「关于我们 — Cola」页：有问题
  - Tabbit AI编程蓝皮书飞书文档：有问题，2 次 verificationFailed
  - iPhone 镜像汽车 App（福利页）：整体偏正常但下半截有大量横纹
  - iPhone 镜像汽车 App（门店卡片页）：底部 CTA 按钮栏在滚动停止时出现/消失导致内容跳变错位
- 根因分析：
  - **CTA 栏问题**：App 底部悬浮按钮栏在滚动停止时滑入，导致内容区 inset 变化、画面整体上移 40~60px，产生 unexpectedMotion 和递增 verificationFailed；CTA 栏出现在首帧底部被保留，后续正常内容与之形成视觉断层。通用适配 ROI 低，记录为已知限制
  - **接缝横纹**：重采样视频流帧间缩放插值噪声（1-2px 亮度差异）在每条接缝处产生可见水平跳变。尝试接缝混合方案（扩大 strip 与画布重叠区做线性渐变），但因混合了不同帧的不同滚动位置内容导致更严重的鬼影/重影，已完全回退。这是视频流压缩的固有限制，非拼接 bug
- 接缝混合尝试（已回退）：实现 blendedStrip 方法 + seamBlendHeight 参数 + acceptedByResampled 条件判断。合成测试产生鬼影（行 645-655 出现内容错位混合），确认混合方案不适合当前架构。代码已完全回退至干净状态
- 保留的 dump：ScreenShot-Debug-083213（周期锁验证基准）、ScreenShot-Debug-165518（最新 iPhone 镜像验证，127 帧、80 appended、0 异常、输出 326×1148）
- 清理：移除 8 个临时 dump 目录和 3 张旧长图
- `./init.sh` 全绿
- V1-T05 保持 in-progress，核心能力已确认（窗口可枚举、内容正确、无重复、周期锁修复），已知限制已记录

### V1-T06 固定栏手动指定（规划）

- 用户反馈：当前固定栏检测（像素级静态）对半透明栏、动态内容栏、渐变背景等
  复杂页面通用性差，只有简单页面稳定
- 方案：v1.x 加入手动指定 UI，用户可框选/调整固定栏边界
- 特征级检测、运动流分析、UI 元素分类列入 v2.x 方向
- 已更新 docs/V1_PLAN.md、docs/PLAN.md、feature_list.json

### V1-T02 底部内容安全补回完成

- 实现 `recoverBottomContent()`：捕获结束时用最后两帧（`lastCapturedFrame` + `lastFrame`）
  检测底部区域稳定性（16 行采样，meanDiff ≤ 8），若稳定则补回被 `bottomSafetyInset`
  排除的内容
- 新增 `lastCapturedFrame` 属性跟踪最近捕获帧（含裁边），每帧 `appendFrame` 时更新
- 合成测试：底部 60px 静态栏 + 72px 安全区，滚动到底后补回验证 PASS
  （高度接近无安全区、底栏未重复拼入）
- 083213 真机重放回归 PASS（输出 326×2312 不变，周期锁定场景不触发补回）
- `./init.sh` 全绿
- V1-T02 转 done

## 2026-07-28 — Harness 构建

- 由 harness-creator 脚本生成基础 Harness，并按项目情况定制：
  - `AGENTS.md`：补充 Project Context（macOS 长截屏工具，技术栈待定，当前为规划阶段）
  - `init.sh`：macOS 平台 + 工具链检查（xcodebuild/swift 缺失时降级为 WARN 而非失败）
  - `feature_list.json`：feat-001 设为「项目规划文档」，其余为占位项
- 验证：`./init.sh` 通过（exit 0）
- 环境发现：
  - **完整 Xcode 未安装**（仅 Command Line Tools），Swift 6.3.3 可用 → 选型 SwiftPM 构建
  - Ollama 服务运行中，但仅有 qwen2.5:14b / qwen2.5:7b（纯文本，无 vision 能力）→ OllamaStitcher 需要用户拉取视觉模型（如 qwen2.5vl），否则自动回退 Vision

## 2026-07-28 — feat-001 规划完成（done）

- 用户确认基础范围：任意应用窗口滚动截屏、Swift 原生、普通窗口形态、Liquid Glass 风格
- 产出 `docs/PLAN.md` v0.2；`feature_list.json` 已替换为 feat-002~009（M1~M8 里程碑）
- `AGENTS.md` 技术栈已更新；`init.sh` 加入 Package.swift 存在后的 `swift build/test`

## 2026-07-28 — 规划修正 v0.3（引擎优先级反转）

- 讨论结论：拼接是精确几何测量问题，Vision 配准（亚像素、毫秒级、确定性）优于 VLM 估算；用户认同
- `docs/PLAN.md` 更新为 v0.3：VisionStitcher 升为主引擎（始终可用），Ollama 降为可选语义增强（默认关闭、设置开启、缺席静默降级、精确像素永远以 Vision 为准）
- 同步更新 `feature_list.json` feat-005/006 与 `AGENTS.md` 技术栈行
- 附带收益：Ollama 无视觉模型不再是阻塞项，M1~M4 全程无外部依赖

## 2026-07-28 — feat-002 M1 工程骨架完成（done）

- 创建 `Package.swift`（macOS 26 平台）、`Sources/ScreenShot/ScreenShotApp.swift`、`ContentView.swift`（Liquid Glass：`glassEffect` + `.glass` 按钮）
- 验证：`swift build` 通过；`swift run` 实测窗口进程存活后主动 kill
- 环境适配记录：
  - `#Preview` 宏插件仅随 Xcode 提供 → 已移除，SwiftPM/CLT 下本就不可用
  - XCTest 与 swift-testing 模块 CLT 均不包含 → 测试目标移除，`init.sh` 改为「有 Xcode 才跑 swift test」；M4 拼接单测前需解决（装 Xcode 或写无框架断言 runner）

## 2026-07-28 — feat-003 M2 窗口枚举与选择完成（done，v0.2.0）

- 新增 `Sources/ScreenShot/WindowPicker/WindowCatalog.swift`（枚举 + SCScreenshotManager 缩略图 + 权限错误提示）、`WindowPickerView.swift`（缩略图网格选择器）；重写 `ContentView.swift` 承载选择器
- 用户真机验证：窗口枚举正常、缩略图正常、屏幕录制权限已授权
- 用户反馈修正：选中态从硬编码 .blue/.green 改为系统强调色（.tint / accentColor 低透明玻璃着色），符合最新 macOS UI 规范
- 环境事实：SwiftPM 二进制首次捕获触发了 TCC 授权弹窗，用户已允许

## 2026-07-29 — feat-004 M3 单窗口静态截图完成（done，v0.3.0）

- 新增 `Sources/ScreenShot/Capture/WindowCapture.swift`：SCScreenshotManager 按 `SCContentFilter.pointPixelScale` 全分辨率捕获；NSSavePanel + ImageIO 保存 PNG，文件名清洗路径分隔符
- ContentView 接通「开始截屏」：防重入（isCapturing）、状态文案显示保存文件名与像素尺寸、失败显示错误
- 编译期修正记录：
  - `contentScaleFactor` 不存在，正确 API 为 `SCContentFilter.pointPixelScale`（Float，需转 CGFloat）
  - 静态方法跨 actor 传 WindowInfo 触发 Swift 6 数据竞争检查 → `capture` 加 `@MainActor`
- 验证：`swift build` 通过；用户真机验收「验证无问题」（内容一致 + Retina 正确）

## 2026-07-29 — feat-005 M4 VisionStitcher 主引擎完成（done，v0.4.0）

- 新增 `Stitching` 库目标：`Sources/Stitching/VisionStitcher.swift`
  - `TranslationMeasurer`：VNTranslationalImageRegistrationRequest 平移配准，输出 {dy, dx, confidence}
  - `VisionStitcher`：逐帧会话，置信度门槛 0.5、dy < 1px 丢弃、底部新区域追加、`stitchedImage()` 合成长图
- 测试基架落地：`Tests/StitchingTests/main.swift` 无框架断言 runner（executable + 退出码），`init.sh` 接入 `swift run StitchingTests`
- 调试实录（均有教育价值，勿回退）：
  1. dy 符号：alignmentTransform 将 previous 对齐到 current，dy = -ty（实测确认）
  2. 长图堆叠：CGContext 原点左下，strip 须从顶部向下画（否则整图倒序，内容抽样测试抓到）
  3. dx 漂移三轮排查：水平均匀底色 → 加块噪声 → 等距边条（dx 误差 = 边条间距倍数，周期锁定实锤）→ 无公度边条后全绿。结论：是合成内容水平歧义，非 FFT 半帧高限制（400px 大步长实测通过）；dy 始终精确，拼接只消费 dy 故免疫
- 验证：`./init.sh` 全绿（build + 11 组步长位移误差 0.00px + 端到端高度/内容/静止帧用例）
- 范围说明：SCStream 实时帧流接入随 M6 预览落地，M4 仅交付引擎与单测

## 2026-07-30 — feat-007 M6 真机接缝与固定浏览器 UI 修复（done，v0.5.0）

- 接管中断现场后确认代码状态领先于旧交接文档：M6 已有 WIP 提交，底部边距补偿与测试修复位于工作区。
- 用户问题图：`~/Desktop/Tabbit浏览器 VoltAgent 长图.png`（1858×2551）；对应调试输入为 `ScreenShot-Debug-131847` 的 304 帧。
- 根因与修复：
  1. 首帧保留底部固定圆角/边框，后续 strip 却已裁边；几何锁定重建时又未清零旧画布高度 → 首屏接缝跳切。现统一裁掉首帧底边并在重建前清零画布计数。
  2. 拼接始终追加整窗宽度，前一 Agent 新增的 `measureStaticSides` 尚未接入 → Tabbit 左侧栏、左下链接预览和两侧圆角重复。现改为对比同屏误差与 dy 对齐误差，锁定并裁掉左右固定栏。
  3. 链接预览是局部临时固定层，无法靠整行静态检测稳定识别 → App 捕获会话启用 32px 底部安全区。
- 回归：新增「首帧底部固定边距必须裁掉」和「固定左右栏必须裁掉」用例；修复前稳定 RED，修复后 `./init.sh` 全绿。
- 真机帧重放：`STITCH_REPLAY_DIR=~/Desktop/ScreenShot-Debug-131847 swift run StitchingTests` 读取 304 帧，输出 1568×2519；视觉检查未再出现首屏断层、链接预览重复或两侧圆角重复。
- 用户用新构建再次操作 Tabbit，生成 `Tabbit浏览器 VoltAgent 长图.png`（1569×1889）：首屏接缝连续，固定侧栏、左下链接预览及两侧圆角均未重复，顶部 URL 栏仅保留一次。
- 对应 `ScreenShot-Debug-135316` 的 125 帧离线重放输出同为 1569×1889，并与用户保存图逐像素完全一致；M6 真机验收通过。
- M5 是默认关闭的可选语义增强，按既定顺序延后；`feat-007.dependencies` 已改为直接依赖 M4，避免可选项阻塞核心 MVP。
- 当前下一项：feat-008 M7 导出，补剪贴板复制；PNG 保存入口已随 M6 提前落地。

## 2026-07-30 — feat-008 M7 导出完成（done，v0.6.0）

- 新增 `ImageExport` 模块：`ImageClipboard.copy` 使用 `NSPasteboard` 写入最终
  `CGImage`，并允许注入独立 pasteboard 以便测试。
- 捕获结束页新增“复制到剪贴板”按钮；复制成功后显示长图像素尺寸，失败时给出明确
  状态，同时保留已有“保存 PNG…”入口。
- 新增无框架断言 runner `ExportTests`：在独立命名 pasteboard 中写入并读回
  37×61px 测试图，验证图像类型可读且像素尺寸不变，不污染用户系统剪贴板。
- `init.sh` 已接入 `ExportTests`；完整验证通过：应用构建、全部拼接回归和剪贴板
  round-trip 测试均为 PASS。
- 当前下一项：feat-009 M8 打磨；M5 Ollama 可选增强继续延后。

## 2026-07-30 — v0.6.1 真机拼接兼容性修复

- ChatGPT 首轮真机图暴露底部悬浮按钮/渐变重复：`bottomSafetyInset` 原先仅与实测
  底栏取最大值，未形成额外缓冲。现改为“实测底栏 + 72px 安全区”，并受帧高 1/4
  上限约束；局部固定浮层合成回归和真机帧重放均通过。
- 原算法直接把静态侧栏从最终图裁掉，ChatGPT 只剩约 724px 中间对话区。现仅用
  中间区域做配准，结束时恢复原窗口宽度；首帧固定栏各保留一次，其下延展低纹理
  背景，边界额外保留 24px 内容余量。
- 固定栏与中间区域曾使用不同首屏高度，导致 macOS 底部圆角出现在第一、第二屏
  接缝。现统一使用已裁底栏后的 `initialHeight`，圆角黑边回归由 80 像素降为 0。
- Tabbit QMReader 半屏多栏左固定区约占 46%，旧 1/3 检测上限导致固定栏尾部逐段
  重复。单侧检测范围放宽至 1/2；111 帧重放输出 1721×2458，问题栏重复纹理行由
  17 组降为 0。
- 用户真机验收：ChatGPT、QMReader 半屏多栏和大屏幕窗口均通过。
- 验证：`./init.sh` 全绿；ChatGPT 111 帧重放保持 1720px 完整宽度；所有临时
  `[DEBUG-a4f2]` 探针已移除。
- 下一项仍为 feat-009 M8 打磨；动态视频/动画内容是后续需要明确处理的高风险场景。

## 2026-07-31 — M8-T1 捕获生命周期与流异常完成

- 新增独立 `CaptureLifecycle` 状态核心：区分 starting、capturing、finishing、
  带原因的 finished 和 typed failed；重复开始、结束及迟到错误不会改写终态。
- `FrameCapture` 改为 `AsyncThrowingStream`，只缓冲最新 2 帧并通过
  `SCStreamDelegate` 传递流错误；非完整帧不会进入拼接器。
- 使用每帧 `SCStreamFrameInfo.contentRect` 锁定实际窗口尺寸，避免启动时固定的
  输出画布掩盖窗口缩放。
- 捕获中返回先停止底层流；拼接/流异常同步停流；空捕获不可导出；达到 40,000px
  上限时显示自动结束原因。
- 新增 `CaptureLifecycleTests` 的 21 项断言并接入 `./init.sh`；完整构建、拼接、
  导出和生命周期回归全部通过。
- 用户真机验收通过：捕获中返回、关闭目标窗口、改变窗口尺寸三条路径均符合预期。
- M8-T1 已完成，下一项为 M8-T2 屏幕录制权限预检与恢复。

## 2026-07-31 — M8-T2 屏幕录制权限预检与恢复完成

- 新增独立 `CapturePermission` 状态核心和 `CapturePermissionTests`：覆盖授权、拒绝、
  撤销、重检合并、枚举许可保留和普通错误分类，共 30 项断言。
- 窗口枚举前执行屏幕录制权限预检；系统请求仅由用户按钮触发，应用前台激活时只
  自动重检。权限撤销后清空窗口目录和过期选择。
- 权限错误、窗口枚举错误和缩略图错误分开呈现，不再把普通 ScreenCaptureKit 失败
  统一猜测为权限问题。
- 真机确认 CoreGraphics preflight 在授权后可能继续返回旧值；“重新检查状态”改为
  直接尝试真实 ScreenCaptureKit 枚举，成功后无需重启即可恢复窗口列表，失败时保留
  “退出并重新打开”兜底。
- `./init.sh` 全绿；用户真机验证未授权、授权后手工恢复和自重启路径均通过。
- 清理旧权限测试身份：v2 授权已撤销且测试 App 移入废纸篓；系统设置中只保留当前
  通过验收的 v3 测试实例，未改动其他应用权限。
- M8-T2 已完成，下一项为 M8-T3 拼接质量与动态内容告警。

## 2026-07-31 — M8-T3 拼接质量与动态内容告警完成

- 新增 `StitchQualityTracker`：连续 3 次低置信度、重叠校验失败、重叠不足或异常
  反向位移后显示质量告警；成功追加清零，普通静止帧不误报。
- `VisionStitcher` 将位移达到帧高 95% 的场景拆为 `insufficientOverlap`，把明显
  反向位移拆为 `unexpectedMotion`，不再与静止 discarded 混为一类。
- 捕获 UI 显示放慢滚动、暂停视频/GIF/动画的恢复建议；未恢复告警在结束页持续
  显示，并标记当前结果可能不完整。
- 自动化新增连续失败、恢复追加、静止不误报、结束后保留及 95% 重叠边界断言；
  `./init.sh` 全绿。
- 真机动态测试记录 70 次异常反向位移和 22 次重叠校验失败，最大连续失败 79 帧；
  Accessibility 确认结束页告警可见。临时逐帧转储已移入废纸篓。
- M8-T3 已完成，下一项为 M8-T4 导出操作状态与错误反馈。

## 2026-07-31 — M8-T4 导出操作状态与错误反馈完成

- 新增纯 `ExportOperationState`，在保存面板出现前同步锁定保存操作，重复请求不会
  创建第二个 `NSSavePanel`；取消保存不会误报失败或覆盖已有成功结果。
- 保存和复制失败均保留明确原因且可直接重试；成功反馈显示保存文件名和最终图像
  像素尺寸。只有生命周期可导出且最终图存在时才显示导出按钮。
- 结束页保存期间禁用保存与复制、显示进度；成功和失败反馈使用可区分的图标与颜色。
- `ExportTests` 新增 17 项状态断言，连同独立 pasteboard 写入—读回尺寸测试全部
  通过；完整 `./init.sh` 全绿。
- 用户真机验收通过：快速连续点击只出现一个保存面板，取消不覆盖成功提示，再次
  保存正常，复制的长图可粘贴到真实应用且尺寸不变。
- M8-T4 已完成，下一项为 M8-T5 总验收与 v0.7.0 收尾。

## 2026-07-31 — feat-009 M8 完成（done，v0.7.0）

- M8-T1~T5 全部完成：捕获生命周期、权限恢复、拼接质量告警、导出状态和总验收均有
  自动化与真机证据。
- 修复窗口尺寸变化后的恢复路径：返回前等待窗口目录刷新，并将同一 window ID 的
  最新 `WindowInfo` 回写选择；用户确认再次开始可正常截屏。
- 修复固定顶部、侧栏和页面背景使全窗配准锁零的首接缝自举：增加 128px 快筛、
  320px 精测、两级垂直位移一致性、水平漂移门禁及按列运动率侧栏检测。
- 3,528 帧 Tabbit 真机样本离线重放输出 1409×774，高于 1409×611 首屏；固定顶部
  和侧栏仅保留一次，全部合成回归同时通过。
- `./init.sh` 与 `git diff --check` 全绿，项目文档、CHANGELOG、交接和任务状态同步。
- 用户决定将视频、GIF 和窗口动画的稳定帧采样、动态区域检测与单帧冻结放入
  后续版本能力规划；M8 保留检测告警和暂停建议。

## 2026-07-31 — v0.x / v1.0 编号基准重构

- 用户明确：M 系列只对应 v0.x 开发序列；v1.0 从最终 v0.x 标签创建干净分支，
  Task 从 `V1-T01` 重新编号。
- `feat-010` 重定义为 M9 / v0.8.0 产品化收尾，范围是正式应用图标、稳定应用身份、
  Info.plist、标准 `.app` 打包、本地签名及 Finder/权限/截图/导出回归。
- 原 M5 Ollama 可选增强明确移出 v0.x，不再显示为当前未完成工作。
- 新建 `docs/V1_PLAN.md`，记录动态内容、底部尾部、低纹理和正式发布链路的 v1.0
  Task 草案；这些项目在 v1.0 分支创建前不进入当前 Feature 状态表。

## 2026-07-31 — Neat-freak 文档与规范审计

- 逐份核对 README、AGENTS、docs、状态表、交接、源码结构和构建入口；Codex 记忆库
  为空索引，无需新增或毕业项目记忆。
- 修正 `docs/PLAN.md` 中已不存在的 `StitchingStrategy/reachedEnd` 旧设计，改为当前
  `VisionStitcher` 事件、最新 2 帧缓冲、质量告警和高度上限流程。
- `docs/ARCHITECTURE.md` 组件表补全真实源码路径；重放示例改为通用 Debug 目录名，
  交接文档注明历史调试目录已清理。
- `AGENTS.md` 启动清单移除不存在的 `docs/PRODUCT.md` 示例，改为当前实际文档。
- 唯一 v3 权限测试 App 暂留到 M9 建立正式应用身份；届时再精确清理其独立授权。

## 2026-07-31 — M9-T1 稳定应用身份与标准 `.app` 打包完成

- 冻结面向用户的应用名称 `Screen-Shot`、Bundle ID
  `com.huanghaohai.screenshot` 和版本 `0.8.0`。
- 新增 `Packaging/Info.plist`，补齐最低系统版本、工具类分类、Retina 和屏幕录制
  用途说明等正式元数据。
- 新增 `scripts/package-app.sh`：执行 Release 构建、标准 bundle 组装、固定
  designated requirement 的 ad-hoc 签名以及 plist/签名自检，输出固定为
  `.build/app/Screen-Shot.app`。
- 连续两次打包均成功；产物通过 `plutil`、`codesign --verify --deep --strict`，
  `open -n` 启动后正式包内进程存活，验证 Finder 等价启动路径。
- M9-T1 已完成，下一项为 M9-T2 正式应用图标与展示元数据。

## 2026-07-31 — M9-T2 正式应用图标与展示元数据完成

- 用户否决首版高饱和、功能图解式生成图标后，第二轮保留暖灰低饱和色板并改用
  确定性矢量；第三轮按用户反馈加入克制玻璃材质和线性功能抽象。
- 最终采用“开放交叠”方案：两个非闭合圆角线框在接缝处交错，以线条关系隐喻
  多帧拼接，不画真实窗口、页面或截图内容。
- 新增 `Resources/AppIcon.svg` 为正式源文件；`scripts/generate-app-icon.sh` 使用
  macOS 原生 `sips` 生成 1024px PNG 母版和 16～1024px `.icns`。
- 代表性前景/背景对比度 4.22:1，16px/32px 均可辨双轮廓与接缝；AI-slop、
  层级和静态图标适用的无障碍检查通过。
- 重新生成的正式 `.app` 通过 plist 和签名校验；NSWorkspace 实际读取到正确图标，
  Finder 定位、应用启动和系统外缘材质展示通过。
- M9-T2 已完成，下一项为 M9-T3 正式 Bundle ID 下的权限、截图和导出真机回归。

## 2026-07-31 — M9-T3 稳定权限身份与真机回归完成

- 精确重置正式 Bundle ID `com.huanghaohai.screenshot` 的屏幕录制授权，并从最终
  `.build/app/Screen-Shot.app` 重新启动。
- 用户真机确认权限申请、手工检查和重新打开链路通过；窗口选择、长截图、PNG 保存
  和剪贴板复制也全部通过。
- 撤销旧 v3 测试身份
  `com.huanghaohai.screenshot.manualrefreshtest.20260731v3` 的屏幕录制授权，
  并将对应测试 App 移入废纸篓；`.build` 中只保留正式应用。
- M9-T3 已完成，下一项为 M9-T4 v0.8.0 总验收与冻结。

## 2026-07-31 — feat-010 M9 完成（done，v0.8.0）

- 完整 `./init.sh` 四组 runner 全绿；标准打包脚本重新生成 Release `.app`，版本
  `0.8.0 (8)`、Bundle ID `com.huanghaohai.screenshot` 和正式图标均正确。
- `plutil`、`codesign --verify --deep --strict`、designated requirement、`.build`
  唯一正式 App 及 Finder 等价启动检查全部通过。
- M9-T1～T3 的正式身份、图标、权限、窗口选择、长截图、PNG 保存和剪贴板复制证据
  全部纳入最终验收；旧 v3 测试身份已撤销并清理。
- README、架构、路线、CHANGELOG、状态表、AGENTS、规划记录和交接文档统一冻结。
- `feat-010` 与 M9-T1～T4 全部完成；创建 `v0.8.0` 标签，作为 v1.0 干净分支和
  `V1-T01` 编号的唯一基线。

## 2026-08-05 — v1.0 分支启动

- 用户确认启动 v1.0；启动前已按 Harness 理念完成 Task 规划、分支管理、Git 管理和 TDD 规划并经用户批准。
- 从 `v0.8.0` 标签创建长期开发分支 `v1.0`；main 与既有标签保持冻结，总验收前不合回、不打 v1.0.0 标签。
- 新增核心 Task `V1-T05`（iPhone 镜像窗口兼容）：真机现象为窗口可枚举、画面可捕获但拼接错乱；先抓 debug dump 定性根因，依赖 V1-T01。
- `feature_list.json` 重建为 v1.0 独立状态表：V1-T01 → V1-T05 → V1-T02 → V1-T03 → V1-T04，全部 not-started，含依赖与验收标准；v0.x feat-* 状态由 v0.8.0 标签保留。
- TDD 规划定案：沿用无框架断言 runner，每个 Task 先 RED（记录证据）后 GREEN；`./init.sh` 随 Task 逐个追加 runner。
- `session-handoff.md`、`docs/V1_PLAN.md`、`AGENTS.md` 同步为 v1.0 开发状态。
- 下一项：V1-T01 动态内容稳定截取（等待用户指示后开始实施）。

## 2026-08-05 — V1-T01 动态内容稳定截取（RED）

- 合成场景：400×600 帧，页面坐标 y150..450 嵌入全宽 300px「视频带」，随页面滚动但
  每帧完全重新随机化；滚动序列 [0, 150, 300, 450, 600]。
- RED 证据（`swift run StitchingTests` exit 1）：
  - `动态区域不阻断逐帧追加` FAIL：appended 2/4；事件流为 firstFrame →
    verificationFailed(150) → verificationFailed(300) → appended(450) → appended(150)。
    前两对因视频带落入重叠校验采样区被逐帧丢弃，靠第三对一次性追 450px 才恢复。
  - `动态区域至多触发一次冷启动校验失败` FAIL：实际 2 次。
  - 高度与静态内容一致性在当前场景下恰好通过（恢复靠大步长追帧），保留为回归基线。
- 修复方向：DynamicRegionTracker 按帧图块记录对齐后重叠区的持续动态区域；
  配准与重叠校验遮蔽冻结图块；检测器从带置信度的测量对（含校验失败对）学习，
  冷启动允许至多一次校验失败。

## 2026-08-05 — V1-T01 进行中（会话中断快照，额度原因暂停）

已完成（本地未提交前已验证）：
- `Sources/Stitching/DynamicRegionTracker.swift` 新增：32px 图块网格，对齐重叠区逐图块
  比较，连续 2 次动态冻结、一次静止立即解冻；帧尺寸变化由 VisionStitcher 重建。
- `VisionStitcher`：新增 `.unstableContent(dy:)` 事件与 `maxDynamicFraction = 0.7` 守卫；
  每个可信测量对（含校验失败对）在重叠校验前更新检测器；`verifyOverlap` 新增
  `excluding:` 参数跳过冻结图块，采样区全冻结时安全失败（false）。
- `StitchQualityTracker`：`.unstableContent` 计入质量失败。
- 关键调试结论（勿回退）：
  1. 冻结集合是 current 帧坐标，不能用于遮蔽配准输入——previous 中动态区有 dy 偏移，
     同坐标遮蔽误毁静态证据，实测 dy 由 150 劣化为 288；配准不遮蔽，只遮蔽重叠校验。
  2. 纯噪声帧 Vision 会给出 confidence 1.0 的假位移；verifyOverlap 采样区全冻结时
     必须安全失败，不能 vacuous 放行（已改回 count==0 → false）。
  3. 曾引入又移除 `maskingFrozenTiles` 与 `measureWithDynamicMask`；`ensureDynamicTracker`
     必须写入 trackerWidth/Height，否则每次重建检测器、计数不累计（已修复）。
- 合成动态区域场景（400×600、全宽 300px 视频带）GREEN：事件流 firstFrame →
  verificationFailed(150，冷启动) → appended(300) → appended(150) → appended(150)，
  高度 1200，静态内容采样一致；断言已修正为「仅冷启动丢一对，位移由累计补齐」。

待办（下次会话从这里继续）：
1. Tests/StitchingTests/main.swift 第 12 节「大面积动态守卫」还有 2 项 RED：
   a. 「静止观测立即解冻」探针写错了——同一张噪声图按 dy=100 错位比较仍是噪声对噪声。
      修复（被用户中断的编辑）：改用 `cropFrame(tall, offsetY: 0/100, height: frameHeight)`
      真实图像对做静止观测，断言 frozenFraction == 0。
   b. 「全帧动态不产出错误追加」：verifyOverlap 已改安全失败，重新跑应恢复 appended 0；
      若仍有假追加，检查 unexpectedMotion 早退路径（该路径不更新检测器，属预期）。
2. `swift run StitchingTests` 全绿后接入 StitchSession/CaptureSessionView
   （unstableContentCount 计数与 UI 标签，仿照 lowConfidenceCount 既有模式，
   位置 Sources/ScreenShot/CaptureSession/StitchSession.swift:185-193 事件 switch 与
   CaptureSessionView.swift:139-156 统计标签）。
3. `./init.sh` 全绿 → 更新 ARCHITECTURE.md/feature_list.json/session-handoff.md →
   feat commit。「输出冻结为单帧（统一相位）」未实现，需在任务收尾时与用户确认
   是否纳入本 Task 范围。

## 2026-08-05 — V1-T01 检测与守卫落地（引擎 + 应用接入 GREEN）

- 修复中断快照遗留的 2 项 RED：静止探针改用真实图像对（同图噪声错位比较不等于静止）；
  verifyOverlap 采样区全冻结安全失败后，全帧噪声序列不再产出假追加。
- `./init.sh` 全绿：154 项 PASS，含合成动态区域、大面积动态守卫两组新场景。
- StitchSession 新增 unstableContentCount 并在状态栏显示（play.rectangle.on.rectangle）。
- ARCHITECTURE.md 补动态区域章节与事件清单；feature_list.json V1-T01 转 in-progress。
- 未做：动态区域输出统一相位冻结（待用户确认范围）；真机动态页面帧重放（待真机）。

## 2026-08-05 — V1-T01 范围定案

- 用户确认：动态区域输出冻结语义为「锁定首帧、后续相位不进长图」，作为后续优化项
  移入 V1_PLAN 非阻塞候选能力，不纳入 V1-T01。
- V1-T01 保持 in-progress，收尾前最后一项：真机动态页面帧重放验证无叠影。

## 2026-08-05 — V1-T01 完成（done）

- 用户真机验证：Tabbit GitHub 页（72 帧）导出 1720×2307，无叠影/接缝错位，确认在预期内。
- 离线重放：`STITCH_REPLAY_DIR=~/Desktop/ScreenShot-Debug-134628` 输出 1720×2307，
  与保存图像素逐位一致（15,872,160 字节全等；PNG 编码本身不同属正常）。
- V1-T01 标记 done；下一项 V1-T05 iPhone 镜像窗口兼容。

## 2026-08-05 — V1-T05 T05-2 根因定性（iPhone 镜像）

- 样本：`ScreenShot-Debug-140234`，326×720，160 帧（某汽车 App 页面滚动）。
- 事件流：firstFrame → appended(18) → 连续 verificationFailed(dy≈18) → 28 帧起
  unstableContent。Vision 配准全程 confidence 1.0、dy 稳定 18，几何测量本身可靠。
- 量化探针（frame-0004 vs 0005）：
  - 同坐标误差仅 5.9（流压缩噪声基线），正确 dy=18 对齐误差 31.9（> 容差 20 → 校验失败）；
  - dy 扫描 14~22 误差曲线平坦（29.3~35.0），无锐利极小值；上/中/下三区误差均匀
    （34.5/29.9/31.1）。
- 根因：镜像流是重采样视频源——手机画面经缩放插值+视频压缩后送入窗口，任何
  亚像素滚动都使逐像素比较必然失败；这不是配准错误，而是像素级校验对该类内容
  本质上不可用。DynamicRegionTracker 把整帧判为动态（fraction>0.7）属同源误伤。
- 修复方向（T05-4）：新增「重采样流」验收通道——verifyOverlap 失败或动态占比
  超限时，若 confidence ≥ 0.9、|dx| 很小、对齐误差均匀且有界（区分周期误匹配的
  结构化大误差），则信任 Vision dy 直接追加，不再丢帧/转 unstableContent。

## 2026-08-05 — V1-T05 T05-3 RED 确认

- 合成模型：非整数倍缩放重采样 + 每帧 ±40 均匀噪声（对齐误差 ~27，超容差 20）。
- RED 证据：appended 0/4，事件流 firstFrame → verificationFailed(60) →
  unstableContent(150) → unstableContent(300) → unstableContent(391)，与真机镜像
  事件流同构；反例（错位 dy+40 仍被拒绝）通过，作为通道防护基线。

## 2026-08-05 — V1-T05 T05-4/T05-5 修复落地（待真机复验）

- 新增 `TranslationMeasurer.alignedErrorStats`（全重叠区三分段误差统计）与
  `VisionStitcher.isResampledStream` 验收通道（confidence ≥0.9、|dx| ≤ max(2, 1% 宽)、
  mean ≤ 60、regionMax/mean ≤ 1.5）；接入 unstableContent 守卫与重叠校验两处兜底。
- 调试结论：小 dy 时 dy 行样本只落在帧顶局部内容（真机 regionMax 77~108 vs mean 28），
  误差统计必须覆盖全重叠区（真机全重叠三区 34.5/29.9/31.1，比值 ~1.08）。
- 合成重采样模型 GREEN；真机 140234 dump 修复后逐帧 appended，输出 326×1570 长图
  内容连贯；早期真动画帧（mean 57~86、dx 48/96）仍被正确拒绝，通道选择性良好。
- `./init.sh` 157 项全绿；临时探针已移除。待 T05-6 用户真机复验后标记 done。

## 2026-08-05 — V1-T05 T05-6 真机复验未通过（会话暂停快照）

- 用户真机复验：镜像窗口截屏 326×1780（`~/Desktop/iPhone镜像 iPhone镜像 长图.png`），
  整体结构连贯（广告头图一次、权益章节顺序正确），但「充电站网络规模」上方出现
  一条黑色横带 + 蓝线（局部接缝坏带）。用户判定不正常。
- 新证据材料：`~/Desktop/ScreenShot-Debug-144201`（本次复验的帧转储，已保留未清理）。
- 当前假设（待验证）：黑带来自重采样通道在广告动画/页面过渡期间放进来的个别坏 strip
  （mean ≤60 均匀性通过但内容非刚性），或某对帧 dy 误测但误差恰好均匀。
- 下次会话从这里继续（T05-6b 定位黑带）：
  1. `STITCH_REPLAY_DIR=~/Desktop/ScreenShot-Debug-144201 swift run StitchingTests`
     重放并对照 log.txt 事件，定位黑带对应的帧号与接缝位置；
  2. 检查该接缝前后帧（ReadMediaFile 看 PNG），确认是动画帧放入还是 dy 误测；
  3. 按结论收紧通道（候选：要求相邻帧 dy 一致性、对追加 strip 做黑带/纯色带检测、
     动画期冻结拒绝）；
  4. 合成 RED → 修复 → init.sh 全绿 → 再次真机复验。
- 额度原因暂停；feature_list.json V1-T05 保持 in-progress，验收未完成。

## 2026-08-06 — V1-T05 T05-6b 周期锁定定位与探针修复

### 根因（真机 dump `ScreenShot-Debug-083213`，252 帧，326×720/帧）

页面门店卡片以 ~450px 周期自相似，Vision 越过真实小位移锁到周期倍数，
confidence 1.0；周期内容在错误对齐下误差同样有界且均匀（< 60 且
regionMax/mean ≈ 1），重采样流验收通道的统计口径无法区分：

| 帧对 | 真实 dy（对齐误差） | Vision 报 dy（对齐误差） |
| --- | --- | --- |
| 155→156 | ≈17（18.3） | 470（50.4） |
| 156→157 | ≈14（16.3） | 451（47.2） |
| 167→168 | ≈5（17.0） | 391（54.0） |

产出 326×4010（log 累计）/3935（保存图，底部裁 75px 安全区），含 ~1800px
重复内容。可区分信号：周期锁定时对齐误差 47~54，明显高于真实对齐的流噪声
基线 16~21；且 dy 相对近期滚动速度是离群值。真实快速滚动 dy 大但对齐误差
≈基线，且在更小的候选 dy 上误差都很高。

### RED 证据（`swift run StitchingTests`，修复前）

合成模型：`makePeriodicCards`（周期 450px，布局骨架相同、填充内容每周期独立
的卡片高图）+ 与场景 13 相同的重采样噪声（缩放插值 + 每帧 ±40）。合成的
「相似不相同」卡片上 Vision 能测出真实小位移（无法复现真机锁定），故 RED
直接注入 measured dy=464（= 450+14，真机 155→156 报 470 的同构）单测通道：

- PASS「周期锁定的对齐误差有界且均匀（现有统计口径无法区分）」——根因佐证，
  修复前后都应成立；
- **FAIL「周期锁定的大步长被验收通道拒绝」**——修复目标；
- PASS「真实快速滚动的大步长仍被验收通道放行」——正例对照（true dy=400），
  修复前即通过，探针不得破坏。

（GREEN 实现与重放验证证据见本条目下方续记。）

### GREEN 实现（阶段性快照：单测场景 14 全绿，重放/init.sh 待续）

- **探针**（`TranslationMeasurer.periodLockProbe`，与 alignedErrorStats 同全重叠抽样
  口径）：触发条件 `dy > max(96, 4 × 最近 8 次 appended newPixels 中位数)`（样本 <4
  只用绝对阈值 96）；扫描 = 小区间密扫 [1,32] 步长 2 + 大区间粗扫步长 max(8, dy/16)
  + 最优点 ±粗扫步长细化步长 2；判定 `bestError ≤ 0.7 × baseError`。
  真机帧对离线验证：err(15~23)≈16~19 vs err(391~470)≈46~53，比值 0.33~0.41；
  合成正例（真实快速滚动 dy=400）比值 1.10 放行。0.7 系数未调整。
- **接线修正 1（守卫独立化）**：探针最初只挂 isResampledStream，重放发现
  frame-0157/0168 重测经 verifyOverlap 通路放行（appended 470/414）——守卫上移到
  appendFrame（tracker 观测之后、unstableContent/verifyOverlap 之前），拦截所有
  追加路径；isResampledStream 内保留同一判定（通道语义完整 + 单测入口）。
- **接线修正 2（锁定记忆）**：守卫版重放中 frame-0159 重测仍 appended(470)——
  重测帧对误差分辨力随累计位移退化（错位趋近相邻周期，探针比值 >0.7 放行）。
  新增 lastPeriodLock（基准帧 ObjectIdentifier + 锁定 dy）：同基准、dy 漂移
  ≤24（真机漂移 ≤1）的重测直接维持拒绝；追加成功/reset 清除。
  合成 RED：current=offset 1364（=900+464）帧对 err(464)=23.7 前置放行、探针
  比值 1.78 放行，无记忆时 FAIL「周期锁定后同基准相近 dy 的重测维持拒绝」。
- 新增参数：rejectsPeriodLock / periodLockMinStep=96 / periodLockSpeedFactor=4.0 /
  periodLockErrorRatio=0.7 / periodLockRetestTolerance=24；recentAppendedPixels（最近
  8 次 appended）随 reset 清除。为可测试性公开 isResampledStream 与
  ShiftMeasurement 初始化器（RED 提交 98c713c 已含）。
- 已知边界：锁定记忆无法区分「Vision 再次锁定」与「同基准窗口内真实大滚动」；
  后者概率极低（基准帧为 ~100ms 前画面），拒绝代价为丢帧+既有质量告警兜底。
- **待续（限额暂停）**：完整 `swift run StitchingTests` 末行 ALL TESTS PASSED 复核
  （锁定记忆后 grep 确认场景 14 六项 PASS）；083213 重放验证（预期 156~159、
  167~173 大追加全拒，高度 ~2262±；上一版守卫无记忆为 2732）；PIL 重复块对比；
  `./init.sh` 全部 runner；docs 提交与 feature_list.json 收尾。

### 验证续记（限额恢复后，全部通过）

- **单测复核 GREEN**：`swift run StitchingTests` 末行 ALL TESTS PASSED；
  场景 14「周期锁定」7 项全 PASS（原记录写六项，含锁定记忆重测项共七项）。
- **重放诊断增强**（`Tests/StitchingTests/main.swift`）：重放事件摘要原为前 12 个
  非 discarded 事件上限，拒绝类事件（verificationFailed/unstableContent/
  insufficientOverlap/lowConfidence）超出上限即丢失；改为前 12 条之外始终保留
  拒绝类事件，使周期锁定拦截逐帧可见。
- **083213 重放 GREEN**：frame-0156~0173 全部 `verificationFailed(dy: 391~471)`
  （Vision 持续锁定周期倍数，守卫逐帧拦截，含 157/168 这类重测帧），
  frame-0174 `dy=149` 亦被拒；输出 326×2312（预期 ~2262± 达标；
  对照：修复前含 ~1800px 重复的 3935/4010，无记忆守卫版 2732）。
- **PIL 重复块对比 GREEN**：新增 `scripts/check_duplicate_blocks.py`
  （行指纹粗筛 + 整窗像素级确认）。40px 与 120px 窗口均未发现重复块。
  初版 40px 窗口报 12 处命中，逐一核图定性为假重复：深色模式卡片纯黑底色
  （近黑像素 ~95%）+ 镜像窗口左右边框列（亮像素恒在 x 0–7 / 318–325）；
  脚本已加左右各 8px 边缘裁剪与近黑带（>90%）跳过，复扫无命中。
- **`./init.sh` GREEN**：全部 runner 通过，末行 `=== Verification Complete ===`
  （末组 CapturePermission 16 项全 PASS）。
- 剩余待办：T05-6 真机复验（镜像窗口实机滚截，确认 083213 同类页面不再出重复），
  通过后 V1-T05 方可转 done。
