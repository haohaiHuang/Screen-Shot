# V1-T06 重做方案：截取前框选固定区域 + 可选保留

> 状态：已落稿（2026-08-07），**待执行**。执行时请遵守 AGENTS.md 的 TDD 与单 feature 纪律。

## 背景与根因诊断

上一个 Agent 的失败有四个明确根因（均已从代码和 progress.md 核实）：

1. **预览尺寸来源错误**：`CaptureSessionView.swift:222` 用 `.background(GeometryReader)` 包在 `.scaledToFit().frame(maxWidth:.infinity)` 的 Image 上，拿到的是容器尺寸而非图片实际绘制区域（letterbox 后两侧留空），缩放比例和手柄位置全错。
2. **单位换算 bug（顶/底 vs 左/右不一致）**：`CaptureSessionView.swift:265,275` 顶/底拖拽直接存视图坐标（未除以 scale），`:285,295` 左/右却除以 scale；显示时 `:230-233` 又统一乘 scale → 顶/底被双重缩放。这是"手柄定位错误"的直接原因。
3. **方案二用 SCScreenshotManager 取静态帧**：其返回尺寸与 SCStream 实际帧尺寸（Retina 像素）口径不一致，无法精确控制（progress.md 已记录该结论）。
4. **架构级限制**：截屏过程中改 insets 必然失败——几何锁定（cropLeft/cropRight/initialHeight/stableMargin）在首次成功滚动时已固化。

另外核实到两个事实：

- `VisionStitcher.UserInsets.top` 定义了但**引擎完全没使用**（仅 left/right/bottom 生效，见 `VisionStitcher.swift:718-720,752,856`）。
- 当前 HEAD 编译和 `./init.sh` 全部通过（2026-08-07 实测），"编译一直有问题"是上个 Agent 实验过程中的状态，真正留下的是上述 UI/架构缺陷。

## 目标交互

1. 选窗口 → 开始截屏后，先进入**截取前设置**：显示捕获流的真实首帧，用户拖拽框选四边固定区域。
2. 提供开关：**最终长图是否包含固定区域**。
   - 不包含：只拼活动区域（固定区域从每帧裁掉）。
   - 包含：固定区域只取首帧拼一次，后续滚动帧不再重复拼入（避免横纹/错位）。
3. 确认后开始正式拼接；也可跳过设置直接开始（保持现有自动检测行为）。

## 实施步骤

### 第 1 步：StitchSession 增加"设置"阶段（`Sources/ScreenShot/CaptureSession/StitchSession.swift`）

- 新增 `@Published private(set) var setupFrame: CGImage?` 和状态标记（如 `isAwaitingSetup`）。
- `start()` 启动帧流后，在 `isAwaitingSetup` 期间**不把帧送入 stitcher**，只把首帧存为 `setupFrame`（后续帧丢弃）。
- 新增 `beginCapture(insets: UserInsets?, includeFixedRegions: Bool)`：设置 `stitcher.userDefinedInsets` 与新开关，关闭设置阶段，之后的帧正常 `ingest`。
- 新增 `skipSetup()`：不设 insets 直接开始（现状行为）。

关键收益：设置用的图就是 stitcher 将处理的真实 SCStream 帧，像素尺寸完全确定，彻底绕开 SCScreenshotManager 尺寸问题和"截屏中改 insets"的架构限制。

### 第 2 步：新建设置视图，替换 InsetEditorView（`Sources/ScreenShot/CaptureSession/CaptureSessionView.swift`）

- 删除现有 `InsetEditorView`（`:195-338`）、`DragLine`（`:341-357`）和"调整固定栏"按钮（`:96-98`）。
- 新增 `InsetSetupView`：
  - **坐标换算单一来源**：一个容器级 `GeometryReader` 拿容器尺寸，用已知的 CGImage 像素尺寸在代码里算 aspect-fit 矩形（`displayRect`），不用 `.background(GeometryReader)`、不嵌套 GeometryReader。`scale = displayRect.width / image.width`，视图坐标 ↔ 源像素只在这一处换算。
  - **insets 一律以源像素存储**（`@State` 四个 Int），手势回调里 `viewPoint / scale` 转像素；遮罩和手柄渲染时 `pixel * scale` 转视图。消除双重缩放。
  - 遮罩 + 四条拖拽线逻辑沿用现有思路，但拆成小的 private 子视图/计算属性，避免 SwiftUI 类型检查器在深层嵌套 ZStack 上超时（上个 Agent 编译困难的主因之一）。
  - 底部放"包含固定区域"Toggle（默认开，文案说明"固定区域只截取一次"）、"跳过设置"和"开始截屏"按钮。
- `CaptureSessionView` 在 `session.isAwaitingSetup` 时显示 `InsetSetupView`，确认后切换到现有预览界面。

### 第 3 步：引擎补齐能力（`Sources/Stitching/VisionStitcher.swift`）

- **`top` inset 生效**：几何锁定时把现有左右裁剪（`cropSides`，`:1150` 附近）推广为活动区域裁剪（left/right/top/bottom），首帧 `initialHeight` 相应减去 top。配准前裁掉固定顶/底栏也避免静态区域把位移锁零。
- **新增 `includeFixedRegions: Bool`（默认 false = 现状）**：为 true 时扩展 `composeWithStaticSides`（`:1165`）的思路，在 `stitchedImage()` 里把首帧的固定区域**各拼一次**：顶栏贴长图顶端、底栏贴底端、侧栏沿用现有 backdrop 逻辑；为 false 时输出仅活动区域。
- 用户显式指定 bottom 时跳过 `bottomSafetyInset` 的 72px 叠加和 `recoverBottomContent()` 的自动补回（用户手动指定优先，职责边界清晰）。

### 第 4 步：测试（TDD，先 RED 后绿）

在 `Tests/StitchingTests`（现有合成序列机制）新增断言：

- 设 top inset 后，首帧顶栏不出现在长图活动区、且不干扰 dy 测量。
- `includeFixedRegions = true`：长图 = 顶栏(一次) + 活动区 + 底栏(一次)，高度与像素抽样验证顶/底栏只出现一次（无重复条纹）。
- `includeFixedRegions = false`：输出尺寸 = 活动区域，不含固定区域像素。
- 不设 insets 时行为与现状完全一致（回归）。

### 第 5 步：真机验证 + 文档同步

- `swift run ScreenShot`（或 `scripts/package-app.sh`）实测：Retina 屏上手柄落点准确；包含/不包含两种输出目检正确。
- 更新 `feature_list.json`（V1-T06 改回 in-progress → 完成后 done，写明 UI 已重做）、`progress.md`（新会话记录，含 RED 证据）。
- 顺带修正已核实的文档错位：`CHANGELOG.md` 补 V1-T03/T06 条目、删掉底部错挂在 `[0.1.0]` 后的 T05 段；`session-handoff.md`、`AGENTS.md` 的"当前任务"改为实际状态。

## 不做的事

- 不做数值输入替代方案（用户明确要拖拽框选；数值显示保留即可）。
- 不保留"截屏过程中调整"能力（架构上不可行，删除）。
- 不动 V1-T04（发布签名，已 deferred）和其他模块。
- 不合回 main、不打 tag（v1.0 分支纪律）。

## 验证标准（Definition of Done）

- `./init.sh` 全绿（含新增断言）。
- 真机拖拽框选位置准确，两种包含模式的输出目检正确。
- 证据写入 `feature_list.json` / `progress.md`，仓库保持干净。
