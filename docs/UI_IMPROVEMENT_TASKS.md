# Screen-Shot 界面一致性任务（TASK）

[PLAN](UI_IMPROVEMENT_PLAN.md) · [SPEC](UI_IMPROVEMENT_SPEC.md)

## 候选状态与设计门槛

**涉及设计的任务需要有设计样式供我确认，并将确认后的形成文档交付开发。** UI-T01 至 UI-T07 均为候选，当前待出样稿和用户确认。每项任务按「提交可查看的样稿 → 用户确认指定版本 → 整理确认后的设计文档并交付开发 → 实施 → 真机复验」推进。以下 `docs/ui-design/` 路径为确认后应创建的开发交付文档位置。任务证据记录确认版本、确认日期、交付文档和对应的复验结果。UI-T08 是回归验收任务，使用前序已确认的文档。

### UI-T01

**P1 · 操作角色与操作栏，5 个自有界面。** 可先行。规范见 [UI-S01](UI_IMPROVEMENT_SPEC.md#ui-s01)。

- 样稿覆盖选窗、框选、实时捕获、结果和失败恢复。标注主次动作、默认与禁用、等待中、返回位置和紧凑工具动作。用户确认后交付 `docs/ui-design/UI-T01.md`。
- 落点为 [ContentView](../Sources/ScreenShot/ContentView.swift)、[WindowPickerView](../Sources/ScreenShot/WindowPicker/WindowPickerView.swift)、[InsetSetupView](../Sources/ScreenShot/CaptureSession/InsetSetupView.swift) 和 [CaptureSessionView](../Sources/ScreenShot/CaptureSession/CaptureSessionView.swift) 的按钮与页脚。先统一有限的按钮角色和常规操作栏，按钮的状态和调用逻辑由当前界面提供。
- 验收常规页脚主次关系和返回位置一致，居中失败页返回可用。验证未选禁用，等待首帧时确认禁用而跳过可用，返回取消与结束操作原有门控生效。

### UI-T02

**P1 · 窗口留白与内容边线，5 个自有界面。** 依赖 UI-T01。规范见 [UI-S02](UI_IMPROVEMENT_SPEC.md#ui-s02)。

- 样稿给出两种窗口尺寸下的五个界面，标注外壳留白、内容边线、预览区和页脚。包含带长标题或多行错误的样稿。用户确认后交付 `docs/ui-design/UI-T02.md`。
- 落点为 [ContentView](../Sources/ScreenShot/ContentView.swift)、[CaptureSessionView](../Sources/ScreenShot/CaptureSession/CaptureSessionView.swift) 和使用外壳的选窗、框选子视图。统一外壳承担的内边距，局部组件只保留与自身布局相关的间距。
- 验收 720×560 与 640×480 pt 下边线一致、预览比例正确且仍能滚动、页脚按钮可操作，失败文案可读。

### UI-T03

**P1 · 状态消息与导出反馈，4 个自有界面，另验系统保存面板。** 依赖 UI-T02。规范见 [UI-S03](UI_IMPROVEMENT_SPEC.md#ui-s03)。

- 样稿包含选窗的权限与目录反馈、实时捕获告警、结果的成功和失败、终态失败，并标注严重程度、长文案、换行及操作位置。覆盖长文件名和高度上限叠加尾段告警。用户确认后交付 `docs/ui-design/UI-T03.md`。
- 落点为 [WindowPickerView](../Sources/ScreenShot/WindowPicker/WindowPickerView.swift) 和 [CaptureSessionView](../Sources/ScreenShot/CaptureSession/CaptureSessionView.swift)。共用行内消息的语义与排版。让结果反馈有独立可读空间，保留权限恢复操作组、整页失败和系统保存面板。
- 验收长文件名、错误原因和结果提示能完整读取，保存中两种导出动作禁用，取消保留此前反馈，失败能重试。复跑原生文件名输入与覆盖，并核对 PNG 的实际写入结果。

### UI-T04

**P2 · 会话统计可读性，框选、捕获、结果 3 个界面。** 依赖 UI-T02。规范见 [UI-S04](UI_IMPROVEMENT_SPEC.md#ui-s04)。

- 样稿包含最少指标、全部指标和长标题，显示紧凑窗口里的排布，并标注读屏名称与值。用户确认后交付 `docs/ui-design/UI-T04.md`。
- 落点为 [CaptureSessionView 的统计栏](../Sources/ScreenShot/CaptureSession/CaptureSessionView.swift)。在会话内部复用统计项呈现，沿用既有统计来源与显示门控。
- 验收高位数、8 个计数或尺寸指标、置信度与阶段文字同时存在时仍可读。VoiceOver 读出指标名与值，实时更新不会抢走当前焦点。

### UI-T05

**P2 · 选窗卡片与键盘选择，1 个界面。** 依赖 UI-T02。规范见 [UI-S05](UI_IMPROVEMENT_SPEC.md#ui-s05)。

- 样稿覆盖不同尺寸及缺图卡片、无标题、默认/悬停/按压/选中/焦点状态，给出列表键盘操作示意。用户确认后交付 `docs/ui-design/UI-T05.md`。
- 落点为 [WindowPickerView 与 WindowCard](../Sources/ScreenShot/WindowPicker/WindowPickerView.swift)。让外框和选中描边占满网格单元，引入可聚焦并有选择语义的系统控件，保留鼠标选择与窗口身份匹配。
- 验收 Tab/Shift-Tab、网格方向导航和选择，可在纯键盘流程中继续。VoiceOver 能读出有意义的标题与选中状态。刷新后有效选择保留，目标窗口关闭后过期选择清除。目录刷新去重由独立待办处理。

### UI-T06

**P2 · 四边框选反馈与键盘调整，1 个界面。** 依赖 UI-T02。规范见 [UI-S06](UI_IMPROVEMENT_SPEC.md#ui-s06)。

- 样稿覆盖四边的默认、悬停、焦点、拖动中状态，以及等待首帧、清除、保留复选框和跳过。给出键盘顺序、调整方式和数值变化。用户确认后交付 `docs/ui-design/UI-T06.md`。
- 落点为 [InsetSetupView 与 InsetSelectionCanvas](../Sources/ScreenShot/CaptureSession/InsetSetupView.swift)。键盘和拖拽共用边界约束，保持源像素存储和视图换算。
- 验收四边分别可操作，拖动或键盘调整等价，最小活动区仍为 20 源像素。用不同宽高比及 1×、2× 样本校验数值和实际裁切，验证清除、保留或排除与跳过的成品行为。

### UI-T07

**P2 · 捕获阶段与结束忙态，框选和实时捕获 2 个界面。** 依赖 UI-T03、UI-T04。规范见 [UI-S07](UI_IMPROVEMENT_SPEC.md#ui-s07)。

- 样稿展示等待首帧、正在框选、正式拼接、已有预览时的生成结果，以及完成或失败后的衔接。标注阶段文案、忙态位置和可用动作。用户确认后交付 `docs/ui-design/UI-T07.md`。
- 落点为 [CaptureSessionView](../Sources/ScreenShot/CaptureSession/CaptureSessionView.swift)，使用 [StitchSession](../Sources/ScreenShot/CaptureSession/StitchSession.swift) 已有的生命周期和框选状态派生界面呈现。
- 验收等首帧和框选时状态准确，确认或跳过后进入拼接。快速结束、已有预览、失败返回均能复现正确的进度和动作切换，等待过程中不会重复结束。

### UI-T08

**整合验收 · 5 个自有界面和 1 个原生保存面板。** 依赖 UI-T01 至 UI-T07。规范见 [UI-S08](UI_IMPROVEMENT_SPEC.md#ui-s08)。

- 按前序交付稿执行下方矩阵，记录基线和新构建的同状态截图或交互证据。当前仍未实测的状态补真机证据。对照已确认稿核对全部受影响界面。
- 运行 `./init.sh`，对照候选基线复核捕获、固定区域和 PNG/剪贴板输出。用同一受控输入比较结果，确认输出尺寸和像素。记录异常或缺失覆盖，逐项通过后关闭任务。

## 视觉回归矩阵

| 界面 | 必验场景与判定 |
| --- | --- |
| 选窗 | 权限检查、拒绝及恢复、目录加载或失败、空目录、缺图、长标题。默认、悬停、按压、焦点、选中分别可辨，未选禁用。刷新和关闭目标窗口后选择状态正确。 |
| 框选 | 等首帧、确认禁用、跳过可用、四边拖动和键盘调整、清除归零、保留开关、返回。比较 1× / 2× 源像素裁切，固定区保留一次或排除。 |
| 实时捕获 | 首帧、真实追加、静止及丢弃、全部统计项可读。连续质量失败显示告警，成功追加后解除。快速结束时已有预览与忙态同时可见。 |
| 结果 | 正常完成、高度上限、尾段不全、长文件名、保存中、取消保留上次反馈、导出失败及重试、成功与文件尺寸。剪贴板读回与 PNG 的尺寸和像素一致。 |
| 捕获失败 | 窗口缩放或关闭、无首帧、流中断。失败原因完整，无导出入口；返回且稳定源窗口后能重新捕获。 |
| 系统保存面板 | 文件名初始焦点、键盘编辑、路径选择、取消、PNG 新建与覆盖。实际写入失败时保留原目标文件，结果页显示失败和重试。 |
| 各受影响界面 | 720×560 与 640×480 pt，浅色与深色。抽验系统强调色、增强对比度、减少透明度、窗口非活动态和 VoiceOver。核对文本与材质可读性、键盘顺序及焦点可见性。 |
