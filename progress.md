# Progress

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

- 用户确认关键决策：任意应用窗口滚动截屏、Swift 原生、普通窗口形态、Ollama 优先 + Vision 回退、最新苹果 UI 风格（Liquid Glass）
- 产出 `docs/PLAN.md` v0.2；`feature_list.json` 已替换为 feat-002~009（M1~M8 里程碑）
- `AGENTS.md` 技术栈已更新；`init.sh` 加入 Package.swift 存在后的 `swift build/test`
- 下一步：feat-002 M1 SwiftPM 工程骨架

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
- 下一步：feat-003 M2 窗口枚举与选择（SCShareableContent）

## 2026-07-28 — 状态快照与版本管理建立

- 当前状态：M1 完成，应用可运行；用户已亲眼确认 M1 窗口外观
- 用户确认下一批需求顺序：M2（窗口选择）→ M3（单张截图）→ M4（拼接引擎）→ M6（实时预览）→ M7（导出）；M5（Ollama 增强）可跳过或最后做
- 已知限制备忘：
  - CLI `screencapture` 无屏幕录制权限，无法为会话内验证抓窗口图（M8 权限引导的预演）
- 建立版本管理：`CHANGELOG.md` + Git 仓库初始化（本次提交为首版本 v0.1.0）

## 2026-07-28 — feat-003 M2 窗口枚举与选择完成（done，v0.2.0）

- 新增 `Sources/ScreenShot/WindowPicker/WindowCatalog.swift`（枚举 + SCScreenshotManager 缩略图 + 权限错误提示）、`WindowPickerView.swift`（缩略图网格选择器）；重写 `ContentView.swift` 承载选择器
- 用户真机验证：窗口枚举正常、缩略图正常、屏幕录制权限已授权
- 用户反馈修正：选中态从硬编码 .blue/.green 改为系统强调色（.tint / accentColor 低透明玻璃着色），符合最新 macOS UI 规范
- 环境事实：SwiftPM 二进制首次捕获触发了 TCC 授权弹窗，用户已允许
- 下一步：feat-004 M3 单窗口静态截图并保存 PNG

## 2026-07-28 — 今日收尾

- 完成 session-handoff.md 交接文档；Git 停在 v0.2.0（cd4ade8），工作区干净，无运行中实例
- 下次会话起点：feat-004 M3（详见 session-handoff.md「Recommended Next Step」）
- 待办备忘：M4 前解决测试基架（装 Xcode 或无框架断言 runner）

## 2026-07-29 — feat-004 M3 单窗口静态截图完成（done，v0.3.0）

- 新增 `Sources/ScreenShot/Capture/WindowCapture.swift`：SCScreenshotManager 按 `SCContentFilter.pointPixelScale` 全分辨率捕获；NSSavePanel + ImageIO 保存 PNG，文件名清洗路径分隔符
- ContentView 接通「开始截屏」：防重入（isCapturing）、状态文案显示保存文件名与像素尺寸、失败显示错误
- 编译期修正记录：
  - `contentScaleFactor` 不存在，正确 API 为 `SCContentFilter.pointPixelScale`（Float，需转 CGFloat）
  - 静态方法跨 actor 传 WindowInfo 触发 Swift 6 数据竞争检查 → `capture` 加 `@MainActor`
- 验证：`swift build` 通过；用户真机验收「验证无问题」（内容一致 + Retina 正确）
- 下一步：feat-005 M4 VisionStitcher 主引擎；开工前先实施测试基架方案——经讨论定为「无框架断言 runner」（executable 测试目标，assert + 退出码），装 Xcode 为可选项不阻塞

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
- 下一步：feat-006 M5 OllamaClient + OllamaAssistant（可选增强）；按既定顺序 M5 可跳过直奔 feat-007 M6 实时拼接预览

## 2026-07-29 — feat-007 M6 实时拼接预览（进行中，修复轮未完结，未打 tag）

- M6 主体已落地：`Sources/ScreenShot/CaptureEngine/FrameCapture.swift`（SCStream 帧流）、`CaptureSession/StitchSession.swift`（逐帧拼接会话）、`CaptureSessionView.swift`（实时预览 UI）
- 用户真机验收（Tabbit/Arc 系浏览器窗口）发现三大问题，逐项修复：
  1. **卡死**：逐帧全尺寸画布合成 O(n²) → 增量画布（容量倍增，追加摊销 O(1)）+ 480px 小预览画布供 UI
  2. **无保存入口**：结束后无保存按钮 → CaptureSessionView 加「保存 PNG…」（复用 WindowCapture.savePNG）
  3. **大量横纹**：根因确诊——窗口**底部约 8~16px 静态边距+圆角**（不随内容滚动的 webview 卡片外边距）被「全帧平移」模型反复拼入。证据：坏 PNG 逐行分析 + 帧转储（`SCREENSHOT_DEBUG_DUMP=1` → 桌面 ScreenShot-Debug-HHmmss/，log.txt 显示真实帧 dy 测量准确）
- 横纹修复（已写入）：`TranslationMeasurer.measureStaticBottom`（帧底向上实测两帧间静态行数，tolerance 8，maxHeight=H/4）+ appendFrame 新内容 strip 改取边距之上；`verifyOverlap` 重叠区像素校验防周期内容锁错；亚像素累计位移；FrameCapture 串行队列直接 yield 保帧序
- **坐标系探针结论（修正 M4 记录）**：画布合成规则 = 朴素 draw + 从 capacity 顶部堆放（minY = capacity - used - h）+ crop (0,0,w,used)，**不要加 CTM 翻转**；`tightPixels` 不翻转。M4 条目中「strip 从顶部向下堆放」以此为准
- 当前卡点（明日继续）：`Tests/StitchingTests/main.swift` test 7（底部静态边距用例）RED。今日最后诊断：纯内容组装帧（imageFromBytes，无边距）Vision 测量 dy=60.00 conf=1.0 正常 → 组装方式无问题；带边距帧直接测量 dy=-0.0 但 `verifyOverlap(dy:60)=true`（内容平移实际正确）→ **合成均匀灰边距**（首行深色 50 + 其余均匀 189）**无纹理，破坏 Vision 相位相关**。真实 Arc 帧 dy 测量是准的，故这是合成数据过干净导致的测试假象
- 明日方案：A（优先）给测试边距加微纹理/噪声逼近真实捕获，生产代码不动；B 生产代码 Vision 测量前先裁掉已测得静态底边（真机本就能测准，收益待验证）
- 现场保留：main.swift 内有 DEBUG 前缀 print（含纯内容对照），明日修通后删；`./init.sh` 预期在 test 7 失败；M6 代码全部未提交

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
- 下一步：feat-008 M7 导出，补剪贴板复制；PNG 保存入口已随 M6 提前落地。
