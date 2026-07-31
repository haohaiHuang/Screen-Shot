# Session Handoff

## Current Objective

- Product: macOS 任意窗口长截屏工具（规划见 `docs/PLAN.md` v0.3）
- Current status: M1~M4、M6~M8 已完成；M5 Ollama 可选增强延后
- Latest milestone: v0.7.0 / M8 稳定性打磨
- Recommended next task: `feat-010` / M9 动态内容稳定截取

## M6–M8 Delivered

- `FrameCapture`：ScreenCaptureKit 单窗口帧流，Retina 全分辨率、串行保序
- `StitchSession` / `CaptureSessionView`：捕获状态机、实时小图预览、统计、结束与保存 PNG
- `VisionStitcher`：增量画布、亚像素累计、重叠区校验、底部静态边距补偿与稳定化
- 固定浏览器 UI 处理：中间区域单独拼接，恢复完整窗口宽度，固定侧栏只保留一次
- 捕获会话使用“实测静态底栏 + 72px”安全区，并给正文左右各保留 24px 余量
- 调试重放：`STITCH_REPLAY_DIR=<debug-dir> swift run StitchingTests`
- `ImageClipboard`：通过 NSPasteboard 复制最终长图，捕获结束页保留 PNG 保存并新增
  “复制到剪贴板”
- `ExportOperationState`：保存防重入、取消保留旧结果、保存/复制失败重试和成功元数据
- 窗口尺寸异常恢复：返回前刷新并替换最新 `WindowInfo`，避免重试复用旧画布
- 固定背景配准兜底：128px 快筛 + 320px 精测，以运动像素完成首接缝自举

## Verification Evidence

| Check | Result |
|---|---|
| `./init.sh` | PASS |
| 合成位移与内容一致性 | PASS |
| 底部静态边距及高估稳定化 | PASS |
| 固定左右栏裁剪 | PASS |
| 完整宽度恢复／多栏固定区／macOS 圆角 | PASS |
| `ExportTests` 剪贴板写入—读回 | PASS，37×61px 像素尺寸不变 |
| Tabbit 用户真机长图 | PASS，1569×1889 |
| `ScreenShot-Debug-135316` 125 帧重放 | PASS，1569×1889，与保存图逐像素一致 |
| ChatGPT／QMReader 半屏／大屏窗口 | 用户真机 PASS |
| QMReader 111 帧重放 | PASS，1721×2458，重复纹理行 17 → 0 |
| `CaptureLifecycleTests` | PASS，21 项断言 |
| `CapturePermissionTests` | PASS，30 项断言 |
| 权限真机矩阵 | PASS，未授权、授权后手工恢复、自重启兜底 |
| 动态内容质量告警 | PASS，最大连续失败 79 帧，结束页 AX 告警可见 |
| `ExportTests` 导出状态 | PASS，17 项状态断言 |
| 导出真机矩阵 | PASS，保存/取消/重复点击/再次保存/剪贴板粘贴 |
| Tabbit 3,528 帧固定背景重放 | PASS，1409×611 → 1409×774 |
| 窗口缩放失败后返回重试 | 用户真机 PASS |

## Decisions

- M5 Ollama 是默认关闭的可选增强，不阻塞核心 MVP；M6 直接依赖 M4。
- 长图保留完整窗口宽度；顶部浏览器栏和左右固定栏只出现一次，其下延展背景。
- M7 使用独立 `ImageExport` 模块封装 NSPasteboard，现有 PNG 保存路径保持不变。
- 权限手工重检使用真实 ScreenCaptureKit 枚举，不依赖同进程内可能滞后的 preflight；
  自重启仅作为真实枚举失败后的兜底。
- 连续 3 帧明确质量失败触发告警；静止帧不误报，成功追加解除，未恢复风险保留到
  结束页。
- 保存面板出现前同步锁定导出；用户取消不覆盖旧反馈，失败恢复按钮供直接重试。
- 视频、GIF 和窗口动画的稳定帧采样与动态区域冻结不扩入 M8，独立列为 M9。

## Known Risks

- 捕获会话额外 72px 底部安全区会牺牲最后约 72px 的可见尾部；通用恢复风险较高，
  已从 M8 排除并保留为独立研究项。
- 固定侧栏检测在首次累计滚动达到 8px 后锁定，极端低纹理窗口仍需更多真机样本。
- 播放中的视频、GIF 或大面积动画会破坏刚性平移假设，当前可能造成局部叠影或
  帧丢弃；M8 只检测并告警，M9 负责稳定帧采样和动态区域单帧冻结。

## Next Session Startup

1. 运行 `./init.sh`。
2. 读取 `feature_list.json`，选择且只实现 `feat-010`。
3. 先拆分 M9 Task 与验收矩阵，再实现稳定帧采样、动态区域检测和单帧冻结。
4. 保持普通静态页面、固定栏和多栏页面的既有回归不变。
