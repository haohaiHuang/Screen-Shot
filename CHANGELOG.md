# Changelog

本项目的所有重要变更都会记录在此文件。

格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，
版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased] - v1.0 开发中（分支 v1.0）

### 新增（V1-T01）

- 持续动态区域检测 `DynamicRegionTracker`：32px 图块对齐比较，连续动态冻结、
  静止立即解冻；重叠校验跳过冻结图块，视频/GIF 不再反复触发误判丢帧
- 动态占比过高时返回 `.unstableContent` 并告警，不产出错图，画面稳定后自动恢复
- 捕获状态栏新增动态内容帧数统计

### 新增（V1-T05）

- iPhone 镜像（iPhone Mirroring）重采样流验收通道：高置信度 + 小水平漂移 +
  对齐误差有界且空间均匀时信任 Vision dy 追加，解决缩放插值+压缩噪声导致的
  逐像素校验失败
- 周期锁定探针：自相似页面（门店卡片列表等）Vision 锁到周期倍数时，扫描
  [1,dy) 候选位移识别真实小位移并拒绝误匹配；含锁定记忆防止同基准重测放行
- 已知限制：(1) App 底部 CTA 悬浮栏动态出现/消失导致内容跳变，通用适配 ROI 低；
  (2) 重采样视频流帧间缩放插值噪声在接缝处产生可见水平横纹，为视频流固有限制

### 修复（V1-T02）

- 底部安全区内容补回：捕获结束时检测底部区域稳定性，若无浮动元素则补回
  被 bottomSafetyInset 排除的页面尾部内容

## [0.8.0] - 2026-07-31

### 新增

- 正式应用名称 `Screen-Shot`、稳定 Bundle ID `com.huanghaohai.screenshot` 及
  v0.8.0 Info.plist 元数据
- 暖灰低饱和玻璃材质“开放交叠”正式图标，以及可重复生成 PNG / `.icns` 的矢量源
- 标准 Release `.app` 打包脚本，固定输出 `.build/app/Screen-Shot.app`
- 本地 ad-hoc 签名、designated requirement、plist 和应用包结构自检

### 验证

- `./init.sh` 全绿：拼接、导出、捕获生命周期和权限 runner 全部通过
- 标准应用包重复生成、plist、`codesign --verify --deep --strict` 与 Finder 等价
  启动通过
- 正式 Bundle ID 下的权限申请、手工检查、重新打开、窗口选择、长截图、PNG 保存
  和剪贴板复制均通过真机验收
- Finder/Dock 正确解析正式图标，16px / 32px 小尺寸保持主形可辨
- 旧 M8 权限测试身份已精确撤销并清理，构建目录仅保留正式应用

## [0.7.0] - 2026-07-31

### 新增

- 完整捕获生命周期：启动、捕获、结束、自动完成、取消和结构化失败状态
- 屏幕录制权限预检、真实窗口枚举手工恢复及必要时退出重开兜底
- 连续拼接失败质量告警，并在结束页保留未恢复风险
- 保存/复制的进行中、成功、取消、失败与重试状态

### 修正

- 捕获期间窗口尺寸变化后，返回会刷新并替换同一窗口的最新 `WindowInfo`，再次开始
  不再复用旧画布尺寸
- 固定顶部、侧栏及页面背景占比较高时，以两级运动像素配准完成首接缝自举，避免
  全窗配准长期锁在零位移
- 运动配准路径按列变化率识别固定侧栏，并限制水平漂移；普通拼接路径保持原校验
- 捕获异常和返回均停止底层流；无有效图像时不开放导出
- 保存面板防重复打开，取消不误报，保存或复制失败后可直接重试

### 验证

- `./init.sh` 全绿：应用构建及拼接、生命周期、权限和导出 runner 全部通过
- 3,528 帧 Tabbit 真机样本重放输出 1409×774，高于 1409×611 的首屏
- 用户真机确认权限恢复、质量告警、导出矩阵，以及窗口缩放失败后返回重试均通过
- 视频、GIF 和窗口动画的稳定帧采样与动态区域冻结移入后续 v1.0 能力规划

## [0.6.1] - 2026-07-30

### 修正

- 最终长图恢复目标窗口完整宽度，左右固定栏在顶部各保留一次，其余高度只延展背景
- 固定栏与中间首屏使用相同有效高度，消除 macOS 窗口底部圆角落入下一屏接缝的黑边
- 底部安全区改为叠加在实测静态底栏之上并增至 72px，过滤浏览器悬浮按钮及渐变残影
- 单侧固定区检测范围由窗口宽度的 1/3 放宽至 1/2，消除多栏阅读器局部固定栏横纹
- 固定栏边界保留 24px 内容余量，避免正文左右边缘被裁窄

### 验证

- 新增固定栏完整宽度恢复、只保留一次、多栏超 1/3、圆角黑边和局部浮层回归
- ChatGPT、Tabbit QMReader 半屏多栏及大屏幕窗口真机验收通过
- QMReader 111 帧离线重放输出 1721×2458，问题栏重复纹理行由 17 组降为 0
- `./init.sh` 全绿，ChatGPT 111 帧重放仍保持 1720px 完整窗口宽度

## [0.6.0] - 2026-07-30

### 新增

- M7 剪贴板导出：捕获结束后可将最终长图复制到 macOS 系统剪贴板
- 独立 `ImageExport` 模块和捕获结束页“复制到剪贴板”入口
- `ExportTests` 无框架断言 runner，验证剪贴板图像可写入、读回且像素尺寸不变

### 验证

- `./init.sh` 全绿：应用构建、原有 `StitchingTests` 和新增 `ExportTests` 全部通过

## [0.5.0] - 2026-07-30

### 新增

- M6 实时拼接预览：SCStream 窗口帧流、捕获会话状态机、实时小图预览、拼接统计与结束后 PNG 保存
- 真机帧离线重放入口：通过 `STITCH_REPLAY_DIR` 将调试帧重新送入拼接引擎并输出验证图
- 固定左右栏检测：比较同屏坐标误差与 dy 对齐误差，自动裁掉浏览器侧栏和窗口边框

### 修正

- 增量画布容量倍增与独立 480px 预览画布，避免长图随长度增长出现 O(n²) 卡死
- 首帧与后续 strip 使用一致的底边裁剪口径，并在几何锁定重建前清零旧画布高度，消除第一屏接缝跳切
- 底部静态边距测量、低位移裁边重测、历史最小值稳定化与重叠区校验，消除横纹和边距高估错缝
- 捕获会话启用 32px 底部安全区，避免浏览器左下链接预览等局部固定层被逐缝拼入

### 验证

- `./init.sh` 全绿：基础位移、端到端内容、底部边距、边距高估和固定左右栏用例全部通过
- 用户真机 Tabbit 长图验收通过；125 张原始帧离线重放结果与用户保存 PNG 尺寸相同且逐像素一致

## [0.4.0] - 2026-07-29

### 新增

- M4 VisionStitcher 主引擎：新 `Stitching` 库目标，`TranslationMeasurer`（VNTranslationalImageRegistrationRequest 平移配准）+ `VisionStitcher`（逐帧追加新区域拼长图，置信度门槛、静止帧丢弃）
- 无框架断言测试 runner：`StitchingTests` executable 目标（CLT 无 XCTest 的替代方案），`init.sh` 改为执行 `swift run StitchingTests`
- 合成滚动序列测试：11 组滚动步长（37~400px）位移误差全部 0.00px（验收 < 2px）、端到端长图高度精确、逐像素内容一致性抽样、水平位移 sanity、静止帧丢弃

### 修正

- 配准符号：`alignmentTransform` 将 previous 对齐到 current，dy 需对 ty 取负（实测确认）
- 长图合成：CGContext 默认坐标系原点在左下，strip 须从顶部向下堆放（原实现会倒序堆叠）

### 已知特性记录

- 水平等距周期结构（如等宽分栏线）可使 dx 锁定到相邻周期（误差为间距倍数）；dy 不受影响，拼接只消费 dy 故天然免疫
- SCStream 实时帧流接入随 M6 预览一并落地（M4 仅交付引擎与单测）

## [0.3.0] - 2026-07-29

### 新增

- M3 单窗口静态截图：`WindowCapture`（SCScreenshotManager 按 `pointPixelScale` 全分辨率捕获，Retina 正确）+ NSSavePanel 保存 PNG（ImageIO 编码，文件名自动清洗）
- ContentView「开始截屏」按钮启用：捕获状态防重入、成功后显示文件名与像素尺寸、失败显示错误信息

## [0.2.0] - 2026-07-28

### 新增

- M2 窗口枚举与选择：`WindowCatalog`（SCShareableContent 枚举可见窗口，过滤自身/小窗/非常规层）+ 缩略图选择器（SCScreenshotManager 逐窗口缩略图，LazyVGrid 卡片）
- 屏幕录制权限缺失时的橙色警告与「打开屏幕录制设置」跳转按钮
- 底部选中状态栏与「开始截屏」按钮占位（M3/M4 启用）

### 修正

- 选中态配色遵循 macOS 规范：硬编码 `.blue`/`.green` 改为系统强调色（`.tint` + `accentColor.opacity(0.2)` 玻璃着色）

## [0.1.0] - 2026-07-28

### 新增

- Harness 开发保障框架：`AGENTS.md`、`feature_list.json`、`progress.md`、`init.sh`、`session-handoff.md`
- 项目规划文档 `docs/PLAN.md` v0.3：Vision 主引擎 + Ollama 可选语义增强、Liquid Glass UI、SwiftPM 构建
- M1 工程骨架：SwiftPM executable（macOS 26），SwiftUI 入口与 Liquid Glass 风格空白窗口（`glassEffect` + `.glass` 按钮）

### 环境限制记录

- 本机仅 Command Line Tools（无完整 Xcode）：`#Preview` 宏、XCTest、swift-testing 均不可用；测试目标推迟至 M4，`init.sh` 检测到 Xcode 才执行 `swift test`

### 修复（V1-T05）

- iPhone 镜像窗口拼接错乱：新增重采样流验收通道，像素校验对插值+压缩内容失效时
  信任高置信度 Vision 位移；真动画与周期误匹配仍被拒绝
