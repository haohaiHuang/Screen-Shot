# Screen-Shot v1.x 能力规划

当前稳定性修复从 [v1.0.1 修复规范与计划](V1_0_1_PLAN.md) 开始。下文保留 v1.0 的规划、候选能力与历史决策。

本文记录 v1.x 的候选能力与编号规则。M9 / v0.8.0 已经完成。v1.0 于 2026-08-05
启动，开发分支 `v1.0` 从 `v0.8.0` 标签创建。`V1-T*` 的历史状态与验收证据见
[feature_list.json](../feature_list.json)。

## 分支与编号基准

1. 已完成 M9，并以 `v0.8.0` 标记最终 v0.x 基线。
2. 从该标签创建干净的 v1.0 开发分支。
3. v1.0 不继承 M1~M9，也不复用 v0.x 的 `feat-*` 状态。
4. v1.0 Task 从 `V1-T01` 重新编号；进入分支后再建立独立状态表和验收证据。

## v1.0 核心 Task

| Task | 能力 | 状态 |
|---|---|---|
| V1-T01 | 动态内容稳定截取 | ✅ done |
| V1-T05 | iPhone 镜像窗口兼容 | ✅ done |
| V1-T02 | 底部内容安全补回 | ✅ done |
| V1-T03 | 极端低纹理场景增强 | ⚠️ partial（用户拍板接受已知限制，详见 feature_list.json） |
| V1-T04 | 正式发布链路 | ⏸ deferred（留到正式版） |

执行顺序 V1-T01 → V1-T05 → V1-T02 → V1-T03 已交付（V1-T03 为 partial，
见 feature_list.json 证据）。

## v1.x 后续 Task

| Task | 能力 | 目标 |
|---|---|---|
| V1-T06 | 固定栏手动指定 | 当前像素级静态检测对半透明栏、动态内容栏、渐变背景等复杂页面通用性差。提供手动指定固定栏区域的 UI 控制，用户可框选或调整固定栏边界，拼接引擎据此裁剪 |

### V1-T06 作业计划

**问题**：`measureStaticSides` / `measureStaticBottom` 基于像素级静态假设，对以下场景失效：
- 半透明/毛玻璃栏（像素值随背后内容变化）
- 栏内动态内容（计数器、时间戳、badge）
- 渐变背景（压缩噪声导致像素微变）
- hover 效果、嵌套滚动区

**目标**：用户可通过 UI 手动指定固定栏区域，拼接引擎优先使用用户指定的边界。

#### 阶段一：数据层（VisionStitcher）

1. VisionStitcher 新增 `userDefinedInsets: UIEdgeInsets?` 属性
   - `topInset`: 用户指定的顶部固定栏高度（像素）
   - `bottomInset`: 用户指定的底部固定栏高度
   - `leftInset`: 用户指定的左侧固定栏宽度
   - `rightInset`: 用户指定的右侧固定栏宽度
   - `nil` 表示未指定，回退到自动检测

2. 修改 `appendFrame` 中的裁剪逻辑：
   - 若 `userDefinedInsets` 非 nil，跳过 `measureStaticSides` / `measureStaticBottom`
   - 直接使用用户指定的 inset 裁剪
   - 保留 `effectiveBottomInset` 中的 `bottomSafetyInset` 逻辑（用户 inset + 安全区）

3. 修改几何锁定逻辑：
   - 若 `userDefinedInsets` 非 nil，跳过自动侧栏检测
   - 直接用用户指定的 left/right inset 裁剪首帧

#### 阶段二：UI 层（SwiftUI）

1. 捕获预览页新增「调整固定栏」按钮
   - 点击后进入编辑模式
   - 四边显示可拖拽的调整手柄（半透明遮罩可视化）

2. 拖拽交互：
   - 顶部/底部：垂直拖拽，调整 inset 高度
   - 左侧/右侧：水平拖拽，调整 inset 宽度
   - 实时预览裁剪区域（半透明蓝色遮罩）
   - 显示当前 inset 数值（像素）

3. 确认/取消：
   - 确认：将 inset 传递给 VisionStitcher
   - 取消：恢复自动检测

4. 数据流：
   ```
   CaptureSessionView (UI)
     → userTopInset / userBottomInset / userLeftInset / userRightInset (@Published)
     → StitchSession.setUserInsets(top:bottom:left:right:)
     → VisionStitcher.userDefinedInsets = UIEdgeInsets(...)
   ```

#### 阶段三：测试

1. 合成测试：
   - 创建含固定侧栏的合成序列
   - 用户指定 left inset = 侧栏宽度
   - 验证：侧栏不重复、内容完整

2. 回退测试：
   - 不指定 inset 时，自动检测正常工作

3. 真机验证：
   - 多栏页面（如 Tabbit 多栏阅读器）
   - 半透明栏页面
   - iPhone 镜像窗口

**依赖**：V1-T01（动态区域检测已落地）
**验收**：1) UI 拖拽调整并预览；2) 指定后固定栏不重复；3) 未指定时自动检测正常；4) ./init.sh 全绿

### V1-T06 构建历史与已知问题

**2026-08-07 实验记录**：

#### 方案一：截屏过程中设置 insets（Sheet）
- **实现**：在 CaptureSessionView 中添加 Sheet，用户点击「调整固定栏」弹出 Sheet，
  在 Sheet 中拖拽手柄调整固定栏边界，确认后设置 insets
- **遇到的问题**：
  1. **预览图尺寸问题**：Sheet 中的 Image 使用 `aspectRatio(contentMode: .fit)`，
     导致预览图实际绘制区域与 GeometryReader 容器尺寸不匹配，手柄位置错误
  2. **滚动截屏失效**：用户在截屏过程中调用 `setUserInsets`，导致 Vision 配准失败，
     所有帧都被 `discarded(dy: -0.0)` 丢弃
  3. **开关逻辑反了**：`cropInsets = true` 时应该裁掉固定栏，但实际没有裁掉
- **根因**：在截屏过程中修改 `userDefinedInsets` 会破坏已锁定的几何参数，
  导致后续帧的配准基准与实际裁剪不匹配

#### 方案二：截屏开始前设置 insets
- **实现**：在 ContentView 中添加 Sheet，用户选择窗口后点击「调整固定栏」，
  弹出 Sheet 捕获一帧静态截图供用户调整
- **遇到的问题**：
  1. **SCScreenshotManager 截图尺寸问题**：手动设置 width/height 导致截图尺寸不符
  2. **手柄位置仍然错误**：overlay/background GeometryReader 获取的是容器尺寸而非 Image 实际绘制尺寸
- **结论**：SCScreenshotManager 的返回尺寸与配置不一致，难以精确控制

#### 当前状态（2026-08-08 重做完成）
- **V1-T06 done**：按 `.planning/2026-08-07-v1-t06-rework/task_plan.md` 重做，
  方案一/二的 UI 已全部移除
- **交互改为截取前框选**：开始截屏后展示捕获流真实首帧（SCStream 帧，像素尺寸
  确定，绕开 SCScreenshotManager 尺寸问题），拖拽框选四边固定区域；可跳过
- **新增 includeFixedRegions 开关**：包含时固定区域取首帧各拼一次，不包含时
  只输出活动区域
- **引擎**：appendFrame 入口 cropUserRegion 预裁活动区域，根治静态顶栏锁零配准
  （原"截屏过程中改 insets"路径已随旧 UI 删除，架构限制不复存在）
- **真机问题修复**：框线手势坐标系（letterbox 时左/右无法抓取）、保存面板文件名
  无法键入（激活策略）、返回按钮位置
- **验证**：测试 18/19 RED→GREEN，./init.sh 全绿，真机两种模式验收通过

#### 历史教训（供后续参考）
1. SwiftUI 预览尺寸不要用 .background(GeometryReader) 取容器尺寸，aspect-fit
   矩形应由代码从图片像素尺寸直接计算
2. 手势坐标系：contentShape/gesture 挂在 position 之后会变成容器坐标
3. insets 一律以源像素存储，视图坐标单点换算，避免双重缩放

## 非阻塞候选能力

以下能力不默认进入 v1.x 范围，需单独评估价值和复杂度：

- OllamaClient / OllamaAssistant 可选语义增强
- 动态区域输出冻结为首帧
- 自动滚动
- 全局快捷键
- 菜单栏模式
- 浏览器脚本注入或特定应用适配

## v1.0 启动条件

- M9 / v0.8.0 产品化收尾完成。
- 标准 `.app` 可从 Finder 启动，应用图标、Bundle ID 和版本元数据稳定。
- 屏幕录制权限、截图、拼接、保存和剪贴板回归全绿。
- 最终 v0.x 标签已创建，Git 工作区干净。

以上启动条件已在 v0.8.0 总验收中满足。2026-08-05 经用户批准启动：分支 `v1.0`
已从 `v0.8.0` 创建，`feature_list.json` 已重建为 v1.0 独立状态表，下一任务为
`V1-T01`。
