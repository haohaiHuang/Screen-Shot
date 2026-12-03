# Screen-Shot 当前架构

本文描述 `v1.0` 分支（自 `v0.8.0` 冻结基线演进）的已实现系统。v0.x 路线见
[`PLAN.md`](PLAN.md)，v1.0 Task 范围与状态见 [`V1_PLAN.md`](V1_PLAN.md) 与
`feature_list.json`。

## 组件

| 组件 | 位置 | 职责 |
|---|---|---|
| 应用入口 | `Sources/ScreenShotApp/ScreenShotApp.swift` | 创建 SwiftUI 主窗口 |
| 窗口目录 | `Sources/ScreenShot/WindowPicker/WindowCatalog.swift` | 枚举可见窗口并生成缩略图 |
| 窗口选择器 | `Sources/ScreenShot/WindowPicker/WindowPickerView.swift` | 展示、刷新和选择目标窗口 |
| 权限状态核心 | `Sources/CapturePermission/CapturePermission.swift` | 屏幕录制权限状态、重检协调与错误分类 |
| 静态捕获/保存 | `Sources/ScreenShot/Capture/WindowCapture.swift` | Retina 静态截图、NSSavePanel |
| PNG 写入 | `Sources/ImageExport/PNGExport.swift` | 同卷暂存、完整解码校验、原子提交 |
| 剪贴板导出 | `Sources/ImageExport/ImageClipboard.swift` | 将最终 CGImage 写入 macOS 系统剪贴板 |
| 导出状态核心 | `Sources/ImageExport/ExportOperationState.swift` | 保存/复制的进行中、成功、取消、失败与重试状态 |
| 帧流 | `Sources/ScreenShot/CaptureEngine/FrameCapture.swift` | 以约 10fps 从 SCStream 产出有序、可抛错的捕获帧 |
| 生命周期核心 | `Sources/CaptureLifecycle/CaptureLifecycle.swift` | 纯状态转换、失败原因和窗口尺寸锁定 |
| 会话状态机 | `Sources/ScreenShot/CaptureSession/StitchSession.swift` | 消费帧、维护生命周期与统计、结束、保存和复制 |
| 会话 UI | `Sources/ScreenShot/CaptureSession/CaptureSessionView.swift` | 实时预览、状态和操作按钮 |
| 拼接引擎 | `Sources/Stitching/VisionStitcher.swift` | 位移测量、校验、裁边与增量画布 |
| 质量跟踪 | `Sources/Stitching/StitchQualityTracker.swift` | 连续失败、重叠规则和可恢复告警 |
| 动态区域检测 | `Sources/Stitching/DynamicRegionTracker.swift` | 视频/GIF/动画图块的持续动态检测与冻结 |
| 应用元数据 | `Packaging/Info.plist` | 固定显示名称、Bundle ID、版本、图标和权限用途说明 |
| 标准打包 | `scripts/package-app.sh` | Release 构建、`.app` 组装、ad-hoc 签名和产物自检 |

## 数据流

```text
SCShareableContent
  → WindowInfo
  → SCContentFilter
  → SCStream / CMSampleBuffer
  → FrameCapture (AsyncThrowingStream<CapturedFrame>)
  → StitchSession
  → VisionStitcher.appendFrame
  → previewImage / stitchedImage
  → SwiftUI 预览 / PNG 保存 / NSPasteboard
```

`FrameCapture` 的 ScreenCaptureKit 回调运行在专用串行队列。携带有效位图的
`.started` 和 `.complete` 在该队列中直接写入只保留最新 2 帧的 `AsyncThrowingStream`。
`SCStreamDelegate` 将底层流错误传给会话。`StitchSession` 在 MainActor 上串行消费帧。
它使用 `SCStreamFrameInfo.screenRect` 的宽高（屏幕点）检测窗口缩放，并以像素独立
校验输出位图的宽高。窗口尺寸附件缺失时，保留先前已验证的点尺寸，等附件恢复后再比较。

## 屏幕录制权限

窗口目录在调用 ScreenCaptureKit 前先用 `CGPreflightScreenCaptureAccess()` 区分
未授权与普通枚举错误。系统权限请求只由用户点击触发；应用重新激活时只检查状态，
不会反复弹出系统请求。权限撤销后会清空窗口目录和过期选择。

macOS 可能在当前进程中保留旧的 CoreGraphics preflight 结果。因此用户点击“重新
检查状态”时会直接尝试一次真实 ScreenCaptureKit 枚举：成功便恢复窗口列表，失败
则维持拒绝状态并提示“退出并重新打开”。独立 `.app` 运行时可由应用完成自重启；
SwiftPM 裸可执行方式则提示手工重启。枚举失败和缩略图失败保留各自的真实错误，
不会统一伪装成权限问题。

## 拼接算法

### 位移测量

`TranslationMeasurer` 使用 `VNTranslationalImageRegistrationRequest` 测量当前帧相对
最近成功追加帧的平移，首次追加前以首帧为基准。正 `dy` 表示当前帧向下滚入新内容。

- `dy < 1px`：视为静止、向上滚动或到底，丢弃。
- 置信度低于 `0.5`：不追加，保留基准帧等待下一帧。
- `dy` 接近整帧高度：两帧缺少可靠重叠，丢弃。
- 有效结果还要通过重叠区像素校验，防止周期内容锁到错误位移。

当固定顶部、侧栏或页面背景使全窗配准无法确认下滚时，引擎先用窗口中区的原始像素
测量，要求重叠区各段的对齐误差明显低于同坐标误差。中区证据不足时再用运动内容
兜底。快速探测和精测均使用同一提交基准，静止、反向和被拒绝的帧不推进基准。
快速探测用 128px 宽的等比缩略图，精测将宽度限制在 320px 并保留原始像素行。
两级垂直位移须一致，各自的水平漂移不得超过 8px 或窗口宽度的 1%，取较大值。
窗口高度的中间一半也须有像素变化，避免把边缘控件的焦点动画拼入正文。
该路径按列变化率识别固定侧栏，避免固定背景主导传统静态像素判断。画布几何仍以
原始首帧为准，因此不会丢失完整窗口宽度或重复顶部区域。全窗配准得到有效位移时，
仍需校验重叠区。

### 持续动态区域（视频/GIF/动画）

`DynamicRegionTracker` 把帧划分为 32px 图块，对每一对位移可信的相邻帧（含重叠
校验失败的对——那往往正是动态内容造成的）比较对齐后的重叠区：图块平均像素差
连续 2 次超阈值即冻结，观测到一次静止立即解冻，因此冻结集合只跟踪当前仍在动
的区域。重叠校验跳过冻结图块；采样区全被冻结时安全失败，因为纯噪声帧上
Vision 也会给出高置信度假位移。冻结占比超过 `maxDynamicFraction`（0.7）时返回
`.unstableContent`，不产出错图，画面稳定后检测器自动解冻恢复。

冻结集合以当前帧坐标记录。重叠校验按当前帧采样行查询遮罩，再与前帧中偏移 `dy`
行的像素对比。Vision 配准使用原始像素，长图仍使用采集帧中的像素。此前对配准
输入做遮蔽的实验中，测得的位移从 150 px 偏到 288 px。

### 重采样流（iPhone 镜像等）

镜像窗口的内容是经缩放插值重建并带压缩噪声的视频流：任何亚像素滚动都使逐像素
校验必然失败，但 Vision 相位相关配准依然可靠（真机：confidence 1.0、dy 稳定）。
像素校验失败或动态占比超限时，启用重采样流验收通道——同时满足高置信度
（≥ 0.9）、几乎无水平漂移、对齐误差有界（≤ 60）且空间分布均匀（三段区域最大
均值 ≤ 整体均值 × 1.5），且对齐后的整体误差小于同坐标误差时信任 Vision dy 追加。
周期内容误匹配的误差集中在纹理带（regionMax/mean 显著大于 1），真动画缺少稳定
一致的 dy，均会被通道拒绝。
误差统计覆盖整个重叠区而非仅 dy 行：小 dy 时 dy 行样本只落在帧顶局部内容，
无法代表整帧分布。

### 几何锁定与固定界面裁剪

首次累计滚动达到 `8px` 后，引擎锁定本次会话的几何：

1. 比较同屏坐标误差与按 `dy` 对齐后的误差。
2. 从左右边缘识别不随页面滚动的连续静态列；多栏阅读器允许单侧检测到半屏。
3. 边界向固定栏方向回退 24px 作为内容余量，只用中间滚动区域配准和追加。
4. 测量并移除底部静态边距。

应用会话在实测静态底栏之上额外设置 `72px` 安全区，用于避开浏览器链接预览、
悬浮按钮和渐变等只覆盖局部宽度的临时固定层。核心 `VisionStitcher` 默认安全区
为 0，合成测试可保持完整视口。

正文以首帧活动区的顶行为源行 0。每次追加从已验证正文的下一行开始，换算到
当前帧后，追加至本帧裁边确定的正文末端。底边估计下降时，新增条带可以比
本次配准位移更长。

捕获结束时，引擎从同一源行接续，用最后一次成功追加的两张配准帧逐像素校验
安全区内的共同可见行。整行对齐后，如果活动正文中有连续 16 px 在同屏位置
保持相同，仍视为局部运动证据不足。已识别的静态侧栏余量参与整行对齐。
引擎只补回通过检查的连续行。静止帧只表明画面停住。尾部仍有未验证行时，
成品保留已验证正文，并提示末尾可能不完整。

结束时，引擎把中间长图放回原窗口坐标，恢复完整窗口宽度。首帧左右固定栏只保留
一次，并与中间首屏使用同一有效高度，防止 macOS 底部圆角落入下一屏接缝；固定栏
以下选取首帧低纹理行延展背景，不重复侧栏图标或文字。

### 用户手动指定固定栏（V1-T06）

像素级静态检测对半透明栏、动态内容栏、渐变背景等复杂页面通用性差，因此引擎
支持用户在截取前手动指定四边固定栏边界（`userDefinedInsets`），优先级高于自动
检测：

1. **设置阶段**：开始截屏后首帧到达即暂存（`StitchSession.isAwaitingSetup`），
   设置期间帧不进入拼接；用户在真实首帧上拖拽框选四边（`InsetSetupView`），
   insets 以源像素存储、单点换算，可跳过或返回。确认或跳过使用已显示的帧建立
   拼接基准。若跳过时还没有可用画面，收到第一张有效帧后建立基准。
2. **入口预裁**：`appendFrame` 先把帧裁到活动区域（`cropUserRegion`），根治
   静态顶栏把整帧配准锁零的问题；手动指定底栏时跳过 72px 安全区叠加与
   `recoverBottomContent` 补回。
3. **可选保留固定区域**（`includeFixedRegions`，默认关）：开启时从未裁剪首帧取
   手动栏和检测到的自动侧栏各拼一次，恢复原窗口宽度。顶栏和底栏使用首帧全宽，
   正文横坐标包含手动和自动侧裁偏移，侧栏下方延展背景。关闭时只输出裁剪后的活动区。
4. 未指定时行为与自动检测完全一致。

### 长图画布

全分辨率画布使用容量倍增策略，追加 strip 的摊销成本为 O(1)。UI 使用独立的
480px 宽预览画布，避免每帧复制完整长图。

成品高度上限为 40,000 px。首帧进入画布前为保留的顶底栏预留高度，放不下时
进入失败态并提供返回入口。后续条带通过配准与重叠校验后才检查剩余高度。
有效条带恰好用完预算时立即结束，整段放不下时保留之前已验证的正文。
收尾只补回预算内可核验的连续行，达到上限时以高度上限结束。界面在结束后
显示成品实际高度。

亚像素位移先累计再取整，因此总高度误差不会随接缝数量随机游走。结束捕获时才从
全分辨率画布生成最终 `CGImage`。

## 会话状态与事件

`CapturePhase`：

- `starting`
- `capturing`
- `finishing`
- `finished(user / heightLimit / cancelled)`
- `failed(typed reason)`

`VisionStitcher.appendFrame` 返回：

- `firstFrame`
- `appended`
- `discarded`
- `lowConfidence`
- `verificationFailed`
- `insufficientOverlap`
- `unexpectedMotion`
- `unstableContent`
- `limitReached`

会话将这些事件映射为追加、丢弃、低置信度和校验失败计数。正常结束即时封闭帧入口，
消费任务按到达顺序处理仍在缓冲中的有效帧，再停止底层流并生成最终图。尾帧触发
高度上限时保留该结束原因。返回时跳过剩余帧和合成，等待底层启动和停止完成后离开。
目标窗口关闭、流中断、拼接失败和窗口尺寸变化都会显示具体错误与返回入口。

### 拼接质量告警

`StitchQualityTracker` 把低置信度、重叠校验失败、位移达到帧高 95% 导致的重叠
不足，以及明显反向位移视为明确质量失败。连续 3 帧失败时显示告警，建议放慢滚动
或暂停视频、GIF 和动画；普通静止帧不计失败，成功追加后立即解除告警。

如果捕获结束时质量尚未恢复，结束页继续保留告警并标记当前结果可能不完整，避免
用户只在操作目标窗口时错过瞬时提示。累计低置信度、校验失败、重叠不足、异常反向
位移和普通丢弃统计分别保留。

## 导出状态

只有生命周期允许导出且最终 `CGImage` 已生成时，结束页才显示保存和复制操作。
`ExportOperationState` 在弹出 `NSSavePanel` 前同步进入保存中状态，拒绝重复请求；
保存期间两个导出按钮均禁用并显示进度。用户取消面板会退出保存中状态，但不显示
失败，也不覆盖此前的成功反馈。

PNG 先写到目标目录所在卷，校验文件结尾并按预期尺寸完整解码后才原子更新目标。
写入、校验或替换失败时保留已有文件，清理本次暂存文件。

保存和复制失败会记录操作类型与底层原因，按钮随即恢复，可直接重试；成功反馈包含
文件名（保存）以及最终图像的像素宽高。剪贴板写入仍在 MainActor 同步完成，并由
独立 pasteboard 回归验证写入—读回尺寸不变。

## 验证

标准入口：

```bash
./init.sh
```

测试覆盖：

- 37–400px 多组垂直位移及水平位移 sanity check
- 端到端高度和内容一致性
- 重叠区校验与静止帧丢弃
- 底部静态边距、边距高估稳定化
- 固定左右栏裁剪、完整窗口宽度恢复及固定内容只保留一次
- 固定区超过窗口 1/3 的多栏页面与 macOS 圆角接缝
- 固定顶部、侧栏和页面背景锁零时的运动内容自举
- 剪贴板图像写入—读回及像素尺寸保持
- PNG 短写、新建与覆盖、替换失败保护、暂存清理及重试
- 保存进行中防重入、取消保留旧结果、保存/复制失败重试和成功元数据
- 捕获生命周期转换、重复操作幂等、完成/失败原因和窗口尺寸锁定
- 权限授权、拒绝、撤销、重检合并、真实枚举许可和普通错误分类
- 连续质量失败阈值、成功恢复、静止不误报和 95% 重叠边界
- 动态内容区域：视频带不阻断追加、至多一次冷启动校验失败、静态内容一致
- 大面积动态：持续观测推高冻结占比、静止立即解冻、全帧噪声不产出错误追加
- 通过环境变量启用的真实帧离线重放

## v1.0 状态与未实现能力

- v1.0 核心 Task 状态以 `feature_list.json` 为准：V1-T01/T02/T05/T06 done，
  V1-T03 partial（低纹理尾部内容被多裁为已知限制，用户拍板接受），V1-T04
  deferred（Developer ID 签名、公证和正式分发验证，留到分发阶段）
- 动态区域输出统一相位冻结仍为待确认候选能力
- 候选能力：OllamaClient / OllamaAssistant、自动滚动、快捷键和菜单栏模式
