# Session Handoff

## Current Objective

- Product: macOS 任意窗口长截屏工具（v0.x 路线见 `docs/PLAN.md`，v1.0 规划见 `docs/V1_PLAN.md`）
- Current status: v0.x 已冻结于 `v0.8.0` 标签；v1.0 已发布（`v1.0.0` 标签，2026-08-08）
- Branch: `main`（`v1.0` 已合回；后续开发从 main 建分支，v1.0 分支保留历史）
- State: `feature_list.json` v1.0 独立状态表，V1-T01/T05/T02/T06 done，V1-T03 partial（用户拍板接受已知限制，真机低纹理样本未收集），V1-T04 deferred（延后至分发阶段）
- Recommended next task: v1.0 已发布（v1.0.0 标签）；下一步为 V1-T04 正式发布链路（Developer ID 签名/公证/分发包，分发阶段）或 v1.x 候选能力评估

## M6–M9 Delivered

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
- `Packaging/Info.plist` 与 `scripts/package-app.sh`：固定 v0.8.0 应用身份、Release
  `.app` 组装、正式图标、ad-hoc 签名和自检
- 正式 Bundle ID 权限及核心真机回归通过；旧 v3 测试身份已撤销并移入废纸篓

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
| 历史 125 帧重放 | PASS，1569×1889，与保存图逐像素一致；原始调试目录已清理 |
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
| v0.8.0 标准 `.app` 重复打包 | PASS，固定产物路径和正式 Bundle ID |
| ad-hoc 签名与 designated requirement | PASS，`com.huanghaohai.screenshot` |
| Finder 等价启动 | PASS，`open -n` 后正式包内进程存活 |
| 正式图标 16px/32px | PASS，开放交叠双轮廓与接缝可辨 |
| Finder/Dock 图标解析 | PASS，NSWorkspace 返回正式图标并带系统外缘材质 |
| 正式 Bundle ID 权限恢复 | 用户真机 PASS，请求、手工检查和重新打开均正常 |
| 正式应用核心回归 | 用户真机 PASS，窗口选择、长截图、PNG 保存和复制均正常 |
| v0.8.0 最终打包 | PASS，版本 0.8.0 (8)、唯一正式 App、签名和启动均正确 |
| V1-T01 动态内容稳定截取 | PASS，合成+真机 Tabbit GitHub 页 72 帧无叠影 |
| V1-T05 iPhone 镜像重采样流通道 | PASS，合成 RED→GREEN，真机逐帧 appended |
| V1-T05 周期锁探针 | PASS，合成 RED→GREEN，083213 重放无重复 |
| V1-T05 真机多场景复验 | PASS（内容正确、无重复、周期锁修复），已知限制：CTA 栏动态 UI 不兼容、重采样流接缝横纹为视频流固有限制 |
| V1-T06 引擎 top inset / includeFixedRegions | PASS，合成 RED→GREEN（测试 18/19），既有测试无回归 |
| V1-T06 真机验证 | PASS，框选拖拽落点准确；包含/不包含两种模式输出正确；返回按钮位置修正 |
| 保存面板文件名编辑 | PASS，激活策略修复后打包版与 swift run 版均可编辑 |
| v1.0 总验收真机回归 | PASS，权限/窗口选择/框选固定栏两种模式/保存（文件名可键入）/复制到剪贴板 |

## Decisions

- M5 Ollama 未实施且已移出 v0.x；作为未来候选能力，不阻塞 M6~M9。
- 长图保留完整窗口宽度；顶部浏览器栏和左右固定栏只出现一次，其下延展背景。
- M7 使用独立 `ImageExport` 模块封装 NSPasteboard，现有 PNG 保存路径保持不变。
- 权限手工重检使用真实 ScreenCaptureKit 枚举，不依赖同进程内可能滞后的 preflight；
  自重启仅作为真实枚举失败后的兜底。
- 连续 3 帧明确质量失败触发告警；静止帧不误报，成功追加解除，未恢复风险保留到
  结束页。
- 保存面板出现前同步锁定导出；用户取消不覆盖旧反馈，失败恢复按钮供直接重试。
- M 系列只用于 v0.x；M9 对应 v0.8.0 产品化收尾。
- 正式显示名称为 `Screen-Shot`，Bundle ID 为 `com.huanghaohai.screenshot`；
  `.build/app/Screen-Shot.app` 是本地标准产物。
- 正式图标采用暖灰低对比玻璃材质和开放交叠线框，SVG 是唯一源文件，由脚本生成
  PNG 与 `.icns`。
- v1.0 从最终 v0.x 标签创建干净分支，Task 从 `V1-T01` 重新编号。
- 视频、GIF 和窗口动画的稳定帧采样与动态区域冻结列为 v1.0 `V1-T01` 草案。

## Known Risks

- 捕获会话额外 72px 底部安全区会牺牲最后约 72px 的可见尾部；通用恢复风险较高，
  已从 M8 排除并保留为独立研究项。
- 固定侧栏检测在首次累计滚动达到 8px 后锁定，极端低纹理窗口仍需更多真机样本。
- 播放中的视频、GIF 或大面积动画会破坏刚性平移假设，当前可能造成局部叠影或
  帧丢弃；M8 只检测并告警，后续由 v1.0 `V1-T01` 处理。
- iPhone 镜像窗口已基本兼容（V1-T05），但存在已知限制：(1) App 底部 CTA 悬浮栏
  动态出现/消失导致内容跳变错位，通用适配 ROI 低；(2) 重采样视频流帧间缩放
  插值噪声在接缝处产生可见水平横纹，为视频流压缩固有限制。

## Next Session Startup

1. 确认当前分支为 `v1.0`（`git branch --show-current`），运行 `./init.sh` 确认基线全绿。
2. 读取 `feature_list.json`，按依赖顺序选取下一个 `not-started` Task（v1.0 核心 Task 已全部完成，剩余为总验收与 V1-T04 发布链路）。
3. 遵守 TDD 纪律：先写失败断言并在 `progress.md` 记录 RED 证据，再实现到全绿。
4. 每个 Task 完成 = `./init.sh` 全绿 + 证据写入状态表和 `progress.md` + 独立中文 conventional commit。
5. v0.x 已冻结于 `v0.8.0` 标签；不在 v1.0 分支上夹带 v0.x 功能变更，不改动任何已有标签。
