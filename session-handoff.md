# Session Handoff

## Current Objective

- Product: macOS 任意窗口长截屏工具（规划见 `docs/PLAN.md` v0.3）
- Current status: M1~M4、M6~M7 已完成；M5 Ollama 可选增强延后
- Latest milestone: v0.6.0 M7 导出
- Recommended next feature: feat-009 M8 打磨

## M6–M7 Delivered

- `FrameCapture`：ScreenCaptureKit 单窗口帧流，Retina 全分辨率、串行保序
- `StitchSession` / `CaptureSessionView`：捕获状态机、实时小图预览、统计、结束与保存 PNG
- `VisionStitcher`：增量画布、亚像素累计、重叠区校验、底部静态边距补偿与稳定化
- 固定浏览器 UI 处理：自动裁左右侧栏，捕获会话使用 32px 底部安全区
- 调试重放：`STITCH_REPLAY_DIR=<debug-dir> swift run StitchingTests`
- `ImageClipboard`：通过 NSPasteboard 复制最终长图，捕获结束页保留 PNG 保存并新增
  “复制到剪贴板”

## Verification Evidence

| Check | Result |
|---|---|
| `./init.sh` | PASS |
| 合成位移与内容一致性 | PASS |
| 底部静态边距及高估稳定化 | PASS |
| 固定左右栏裁剪 | PASS |
| `ExportTests` 剪贴板写入—读回 | PASS，37×61px 像素尺寸不变 |
| Tabbit 用户真机长图 | PASS，1569×1889 |
| `ScreenShot-Debug-135316` 125 帧重放 | PASS，1569×1889，与保存图逐像素一致 |

## Decisions

- M5 Ollama 是默认关闭的可选增强，不阻塞核心 MVP；M6 直接依赖 M4。
- 长图保留一次顶部浏览器栏，但裁掉不滚动的左右侧栏和底部固定层。
- M7 使用独立 `ImageExport` 模块封装 NSPasteboard，现有 PNG 保存路径保持不变。

## Known Risks

- 捕获会话底部安全区会牺牲最后约 32px 的可见尾部；M8 可评估在结束时安全追加最后帧尾部。
- 固定侧栏检测在首次累计滚动达到 8px 后锁定，极端低纹理窗口仍需更多真机样本。

## Next Session Startup

1. 运行 `./init.sh`。
2. 读取 `feature_list.json`，选择且只实现 feat-009。
3. 按 M8 范围完善权限引导、错误处理与状态机。
4. 更新进度、CHANGELOG，并保持仓库可由 `./init.sh` 重启。
