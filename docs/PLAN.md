# Screen-Shot 项目规划

> macOS 任意应用窗口长截屏（滚动截屏）工具
> 版本：v0.x 路线基准 · 2026-07-31
>
> 本文是产品与路线规划；`v0.8.0` 的已实现架构见 [`ARCHITECTURE.md`](ARCHITECTURE.md)，
> 构建与使用方式见项目根 [`README.md`](../README.md)。

## 1. 产品定义

一款 macOS 桌面应用（普通窗口形态），能对**任意应用的可滚动窗口**进行长截屏：
用户选定目标窗口后，应用捕获滚动过程中的连续画面，智能拼接为一张完整长图，支持保存与复制。

### 核心用户流程

1. 打开应用 → 窗口选择器列出当前所有可见窗口
2. 用户点击目标窗口 → 进入捕获会话
3. 应用开始捕获帧流，用户滚动目标窗口（v0.x 为手动滚动；自动滚动仅是未来候选）
4. 拼接引擎实时对齐、去重、拼接，并显示长图预览
5. 用户点击结束 → 导出 PNG / 复制到剪贴板

### 非目标（v0.x 不做）

- 网页整页截图（WebView 注入路线）
- 区域自由框选长截屏
- 标注、编辑、OCR
- 自动滚动

## 2. 技术选型

| 项 | 决策 | 理由 |
|---|---|---|
| 语言/UI | Swift 6 + SwiftUI | 原生性能与系统 API 完整性 |
| UI 风格 | **Liquid Glass（macOS 26 最新设计语言）** | 玻璃质感材质、`glassEffect` 系列 API、圆角与光影新规范 |
| 最低系统 | **macOS 26 (Tahoe)** | Liquid Glass API 仅在此版本可用；目标用户即本机（26.6） |
| 屏幕捕获 | **ScreenCaptureKit** | 官方现代 API，支持单窗口捕获、帧流、排除自身窗口 |
| 拼接主引擎 | **Vision**（`VNTranslationalImageRegistrationRequest`） | 像素级几何测量是它的设计场景：亚像素精度、毫秒级、确定性、零外部依赖 |
| 语义增强（未来候选） | **本地 Ollama 视觉模型** | 不属于 v0.x；若未来启用，仅做重复纹理歧义、到底检测等语义校验 |
| 滚动注入（未来候选） | CGEvent（需要辅助功能权限） | 自动滚动的通用手段，不属于当前核心范围 |
| 构建 | **SwiftPM**（开发期）→ .app 打包脚本（发布期） | 本机无完整 Xcode；SwiftPM + CLT 即可 `swift build` / `swift run` |

### 拼接架构：Vision 主引擎 + Ollama 未来候选

拼接的本质是「相邻两帧垂直位移多少像素」的**精确几何测量**问题，专用算法优于通用模型：

- **VisionStitcher（主引擎，始终可用）**：Vision 平移配准计算相邻帧 dy，亚像素级精度，
  毫秒级逐帧实时，输出自带置信度。系统框架必然存在，无降级路径。
- **OllamaAssistant（未来候选，不属于 v0.x）**：可探测 `http://localhost:11434` 的视觉模型
  （如 qwen2.5vl）时可在设置中开启。只在 Vision 置信度低或疑似到底时介入，
  做语义校验（重复纹理是否误匹配、内容是否已到底），输出建议供主引擎参考；
  **精确裁切像素永远以 Vision 的 dy 为准**。
- 若未来实施，Ollama 只通过独立策略提供建议；缺席时不影响 Vision 核心功能。

设计依据（v0.2 → v0.3 的决策修正）：VLM 的 dy 是估算式输出，误差可达数十像素且
逐帧秒级延迟，而拼接错几像素就有可见横纹；Vision 配准是专用算法，同输入同输出、
可单元测试。AI 的价值在语义歧义兜底，不在像素测量。

### 关键权限

- **屏幕录制**（Screen Recording，TCC）：ScreenCaptureKit 必需。开发期对 SwiftPM 二进制逐次授权；v0.8.0 使用稳定 Bundle ID 的 `.app` 和 Info.plist `NSScreenCaptureUsageDescription`。
- **辅助功能**（Accessibility）：仅自动滚动（CGEvent）需要，MVP 暂缓。
- 若未来实施 Ollama 候选能力，仅访问 `localhost`，无需网络权限声明。

## 3. 架构

```text
ScreenShot (SwiftPM package)
├── Sources/ScreenShot/
│   ├── ScreenShotApp.swift   # SwiftUI 入口
│   ├── WindowPicker/         # 窗口枚举、缩略图和权限入口
│   ├── Capture/              # 单窗口静态截图
│   ├── CaptureEngine/        # SCStream 帧流
│   └── CaptureSession/       # 会话状态、实时预览和导出入口
├── Sources/Stitching/        # Vision 配准、质量跟踪和长图画布
├── Sources/CaptureLifecycle/ # 捕获生命周期纯状态核心
├── Sources/CapturePermission/# 屏幕录制权限纯状态核心
└── Sources/ImageExport/      # PNG 保存状态与 NSPasteboard
```

Ollama 语义增强和 CGEvent 自动滚动目前都只是候选能力，不属于现有源码结构。

### 拼接核心流程

1. SCStream 只保留最新 2 帧，相邻帧送入 `VisionStitcher`。
2. `appendFrame` 返回首帧、追加、静止丢弃、低置信度、校验失败、重叠不足、
   异常反向位移或高度上限事件。
3. 正 `dy` 通过重叠和质量门禁后，只把当前帧底部新增区域追加到长图；非正位移丢弃。
4. 连续明确质量失败会提示用户放慢滚动或暂停动画；达到 40,000px 上限时自动结束。
5. 全链路处理 Retina 的 point 与 pixel 换算；未来语义候选也不得替代 Vision 的精确 dy。

## 4. 里程碑（对应 feature_list.json）

| 里程碑 | 内容 | 验收 |
|---|---|---|
| M1 骨架 | SwiftPM 工程，Liquid Glass 风格空白窗口可运行 | `swift build` 通过，`swift run` 起窗口 |
| M2 窗口选择 | 枚举可见窗口，缩略图选择器 | 能看到并选中目标窗口 |
| M3 单张截图 | 对选中窗口静态捕获并保存 PNG | 保存图与窗口内容一致（含 Retina） |
| M4 VisionStitcher 主引擎 | SCStream 帧流 + Vision 配准拼接 | 合成滚动序列单测位移误差 < 2px |
| M5 OllamaClient + OllamaAssistant（已移出 v0.x） | 原可选增强提案；保留历史编号，不再实施 | 不阻塞 M6~M9，未来仅作为候选能力重新评估 |
| M6 拼接预览 | 手动滚动，实时拼接预览，增强状态可见 | 浏览器/文档窗口滚出正确长图 |
| M7 导出 | 保存 PNG、复制剪贴板 | 导出文件可打开，剪贴板可粘贴 |
| M8 打磨 | 权限引导、错误处理、状态机完善 | 无权限/异常场景均有明确提示 |
| M9 v0.8.0 产品化收尾（已完成） | 正式图标、稳定应用身份、Info.plist、标准 `.app` 打包、本地签名与启动回归 | Finder 可启动固定身份的应用；权限、截图和导出回归通过；形成最终 v0.x 标签 |

### 版本序列与编号边界

- M 系列只用于 v0.x 开发；M9 / v0.8.0 已完成，当前没有未完成的 v0.x 任务。
- `v0.8.0` 是最终 v0.x 标签；启动 v1.0 时从该标签创建干净开发分支。
- v1.0 不继承 M 编号，Task 从 `V1-T01` 重新开始；能力范围见
  [`V1_PLAN.md`](V1_PLAN.md)。
- v1.0 尚未创建分支前，其待办不进入当前 `feature_list.json`。

## 5. 风险与对策

| 风险 | 等级 | 对策 |
|---|---|---|
| 拼接在重复纹理/动态内容上出错 | 高 | M8 提供 Vision 质量门槛与失败告警；v1.0 的 `V1-T01` 规划稳定帧采样和动态区域冻结 |
| TCC 权限在无签名二进制下体验差 | 中 | 权限引导页 + 一键跳转系统设置；发布期打包 .app 解决 |
| 目标窗口被遮挡/最小化导致帧异常 | 中 | 捕获前检查窗口状态，SCStream 内容与窗口尺寸校验 |
| 未来候选依赖本机 Ollama 视觉模型 | 低 | 不进入 v0.x 或 v1.0 核心范围；若重新立项再提供安装与降级设计 |
| Liquid Glass API 在 macOS 26 上的兼容性变动 | 低 | 仅使用正式 API，编译期即可发现 |

## 6. 验证约定

- 每次会话开始运行 `./init.sh`（含 `swift build` / `swift run StitchingTests`）
- 拼接正确性以合成图像序列的单元测试为主要证据，真机手动验证为辅
- 若未来重新启用 Ollama 候选能力，测试须覆盖「服务可达」与「服务不可达」两种路径
- 完成功能必须更新 `feature_list.json` 的 evidence 字段

## 7. v2.x 后续方向

v1.x 完成核心能力后，v2.x 重点关注智能化和通用性提升：

### 7.1 智能检测（替代像素级静态检测）

当前 `measureStaticSides` / `measureStaticBottom` 基于像素级静态假设，对半透明栏、
动态内容栏、渐变背景等复杂页面通用性差。v2.x 方向：

- **特征级检测**：使用 ORB/SIFT 等特征点匹配，而非逐像素比较。特征点在半透明、
  渐变等场景下更稳定
- **运动流分析（Optical Flow）**：稠密光流场判断哪些区域在运动、哪些静止，
  不依赖像素值而是运动模式
- **UI 元素分类**：识别导航栏、侧栏、内容区、浮动按钮等 UI 组件类型，
  按类型决定裁剪策略（可能需要本地 ML 模型）

### 7.2 手动控制（v1.x 已规划 V1-T06）

自动检测的 fallback：用户可手动指定固定栏区域。

### 7.3 其他候选

- Ollama 可选语义增强
- 自动滚动（CGEvent + 辅助功能权限）
- 全局快捷键
- 菜单栏模式
- 浏览器脚本注入
