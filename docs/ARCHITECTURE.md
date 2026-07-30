# Screen-Shot 当前架构

本文描述 `v0.6.0` 已实现的系统。未来路线与尚未落地的 Ollama 增强见
[`PLAN.md`](PLAN.md)。

## 组件

| 组件 | 位置 | 职责 |
|---|---|---|
| 应用入口 | `Sources/ScreenShot/ScreenShotApp.swift` | 创建 SwiftUI 主窗口 |
| 窗口目录 | `WindowPicker/WindowCatalog.swift` | 枚举可见窗口并生成缩略图 |
| 窗口选择器 | `WindowPicker/WindowPickerView.swift` | 展示、刷新和选择目标窗口 |
| 静态捕获/保存 | `Capture/WindowCapture.swift` | Retina 静态截图、NSSavePanel、PNG 编码 |
| 剪贴板导出 | `Sources/ImageExport/ImageClipboard.swift` | 将最终 CGImage 写入 macOS 系统剪贴板 |
| 帧流 | `CaptureEngine/FrameCapture.swift` | 以约 10fps 从 SCStream 产出有序 CGImage |
| 会话状态机 | `CaptureSession/StitchSession.swift` | 消费帧、维护统计、结束、保存和复制 |
| 会话 UI | `CaptureSession/CaptureSessionView.swift` | 实时预览、状态和操作按钮 |
| 拼接引擎 | `Sources/Stitching/VisionStitcher.swift` | 位移测量、校验、裁边与增量画布 |

## 数据流

```text
SCShareableContent
  → WindowInfo
  → SCContentFilter
  → SCStream / CMSampleBuffer
  → FrameCapture (AsyncStream<CGImage>)
  → StitchSession
  → VisionStitcher.appendFrame
  → previewImage / stitchedImage
  → SwiftUI 预览 / PNG 保存 / NSPasteboard
```

`FrameCapture` 的 ScreenCaptureKit 回调运行在专用串行队列。帧在该队列中直接
写入 `AsyncStream`，避免切换到 MainActor 后乱序。`StitchSession` 在 MainActor
上串行消费帧并更新 UI 状态。

## 拼接算法

### 位移测量

`TranslationMeasurer` 使用 `VNTranslationalImageRegistrationRequest` 测量相邻帧
的平移。约定正 `dy` 表示用户向下滚动、当前帧底部出现新内容。

- `dy < 1px`：视为静止、向上滚动或到底，丢弃。
- 置信度低于 `0.5`：不追加，保留基准帧等待下一帧。
- `dy` 接近整帧高度：两帧缺少可靠重叠，丢弃。
- 有效结果还要通过重叠区像素校验，防止周期内容锁到错误位移。

### 几何锁定与固定界面裁剪

首次累计滚动达到 `8px` 后，引擎锁定本次会话的几何：

1. 比较同屏坐标误差与按 `dy` 对齐后的误差。
2. 从左右边缘识别不随页面滚动的连续静态列。
3. 用同一裁剪口径重建首帧，后续帧保持固定宽度。
4. 测量并移除底部静态边距。

应用会话额外设置 `32px` 底部安全区，用于避开浏览器左下链接预览等只覆盖局部
宽度的临时固定层。核心 `VisionStitcher` 默认安全区为 0，合成测试可保持完整视口。

### 长图画布

全分辨率画布使用容量倍增策略，追加 strip 的摊销成本为 O(1)。画布高度上限为
40,000px。UI 使用独立的 480px 宽预览画布，避免每帧复制完整长图。

亚像素位移先累计再取整，因此总高度误差不会随接缝数量随机游走。结束捕获时才从
全分辨率画布生成最终 `CGImage`。

## 会话状态与事件

`StitchSession.State`：

- `capturing`
- `finished`
- `failed(message)`

`VisionStitcher.appendFrame` 返回：

- `firstFrame`
- `appended`
- `discarded`
- `lowConfidence`
- `verificationFailed`
- `limitReached`

会话将这些事件映射为追加、丢弃、低置信度和校验失败计数，并在达到高度上限时自动
结束捕获。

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
- 固定左右栏裁剪
- 剪贴板图像写入—读回及像素尺寸保持
- 通过环境变量启用的真实帧离线重放

## 尚未实现

- OllamaClient / OllamaAssistant（可选语义增强）
- 自动滚动
- 发布用 `.app` 打包、签名和公证
- 结束时安全追加底部安全区内的最后页面内容
