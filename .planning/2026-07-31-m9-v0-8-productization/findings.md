# Findings & Decisions

## Requirements
- v0.x 收尾必须覆盖正式图标、稳定应用名称与 Bundle ID、版本元数据、标准 `.app`、本地签名和真机回归。
- v0.8.0 完成后冻结基线；v1.0 使用新分支和 `V1-Txx` 编号，不延续 M 系列。
- 不把已延期的 Ollama 可选增强重新纳入 v0.x。

## Research Findings
- 当前 SwiftPM 仅声明 executable target，仓库内没有 Info.plist、图标资源或标准 `.app` 打包脚本。
- `./init.sh` 在 macOS 26.6、Swift 6.3.3 下全绿；完整 Xcode 未安装，但当前收尾所需 SwiftPM 构建工具可用。
- M8 真机测试留下的 v3 权限测试应用位于忽略目录 `.build/`；应等正式 Bundle ID 的权限回归通过后再精确清理。
- 当前应用可执行文件名为 `ScreenShot`，面向用户的稳定显示名称可保持 `Screen-Shot`，两者无需强制相同。
- Release 应用包已通过重复生成测试；第二次构建复用缓存后 0.09 秒完成，并安全替换固定产物路径。
- 正式包签名为 ad-hoc，designated requirement 为 `identifier "com.huanghaohai.screenshot"`。
- `open -n .build/app/Screen-Shot.app` 成功启动包内进程，确认 Finder 等价启动路径有效。
- 图标方向采用蓝色 Liquid Glass 圆角方块、三段连续页面和顶部取景角标；不使用文字或相机镜头，核心语义是“多屏拼成长图”。
- 色键移除后母版为带 alpha 的 1024×1024 PNG，透明像素约占 45%，边缘仅有少量半透明像素用于抗锯齿。
- `.icns` 已包含 16～1024px 标准尺寸；16px 仍保留蓝色方块和白色长页主轮廓，32px 可辨认三段页面，满足小尺寸识别要求。
- LaunchServices 运行时登记显示名 `Screen-Shot`、Bundle ID `com.huanghaohai.screenshot`，正式应用已在 Finder 中定位并保持运行，等待用户完成主观视觉确认。
- 用户否决首版图标：高饱和蓝色不够素雅，玻璃高光和三段页面/取景框表达过度直白，整体 AI 生成感太强。
- 第二版不再以功能图解为中心，也不继续用生成式位图微调；改用可审查的确定性矢量几何、低彩度中性色和单一抽象关系。
- 第二版骨架使用暖灰、灰绿、石色和炭灰四色以内的扁平色板；首轮 A 仍略像窗口叠放，C 的圆点装饰偏强，B 改为单一连续折叠笔画以降低功能图解感。
- 经 AI-slop 复核继续移除叠窗、数字和字母联想，当前候选收敛为暖灰底、深炭色纵向圆石和一条斜向负形缝；无渐变、高光、描边、装饰点或功能图标。
- 32px 下候选仍保留完整深色轮廓和中央缝，但语义已退到抽象层；在用户确认前不覆盖正式资源。
- 用户确认第二版低饱和色板方向正确，但要求补回克制的光影/玻璃质感；抽象主体应改为线条，并在抽象层面表达产品的捕获、延展和拼接。
- Apple 当前图标语言以 1024px 统一画布、分层前景、圆润粗线、留白和小尺寸辨识为基础；建议源图保持扁平、简单、可分层，再由材质系统添加 translucency、blur、shadow 和 specular，而不是在源图中堆砌复杂 3D 效果。
- 对当前 v0.8.0 的静态 `.icns`，设计策略应模拟“扁平线性源图 + 克制材质层”，而不是回到首版的高饱和玻璃插画。
- Apple 2026 的 Icon Composer 更新强调更锐利的玻璃渲染、降低过度透明，并把 refraction 作为选择性特征；官方实验室指出复杂形状、尺寸和重叠会放大折射问题，必须在最小尺寸和真实系统环境检查。
- 当前机器只有 Command Line Tools，没有 Xcode 或 Icon Composer；M9-T2 先交付分层 SVG 源图和静态 `.icns`，动态 `.icon` 材质文件留到未来完整 Xcode 发布链路。
- macOS 原生 ImageIO 能正确渲染 SVG 渐变和透明度；后续图标脚本应使用 `sips`，不再用 ImageMagick 直接栅格化 SVG。
- 第三版连续流方案仍产生数字“3”联想，淘汰；柔性缝合方案形成一条主轴和三条交替接线，开放交叠方案形成两帧在接缝处交错，两者均符合“线条主体、材质辅助、功能抽象”。
- 32px 检查中，两款候选的主体和交叠关系均保持可辨；开放交叠在小尺寸仍能读出两段轮廓合并，柔性缝合更容易被理解为调节/分支符号，因此继续首选开放交叠。
- 用户确认按开放交叠方案执行；正式源文件固定为 `Resources/AppIcon.svg`，由系统原生 `sips` 生成 PNG 母版和全尺寸 `.icns`。
- 最终图标审查：代表性前景/背景对比度 4.22:1；16px 保留双轮廓主形，32px 可辨接缝交叠。色板只有暖灰、灰绿和炭灰，不依赖颜色传达功能。
- AI-slop 审查未发现高饱和、多色渐变、装饰性高光或功能插画；玻璃效果仅由同色系低对比渐变、细高光和层间阴影构成。
- 层级审查中，交叠线框是唯一主元素，外框高光为三级细节；交互状态审查不适用于静态应用图标。
- `NSWorkspace.shared.icon(forFile:)` 读取正式 `.app` 后得到正确的开放交叠图标，系统额外应用了 macOS 外缘高光和圆角材质；Finder/Dock 实际解析路径验证通过。
- 正式 Bundle ID 的权限申请、手工检查和重新打开已通过真机回归；窗口选择、长截图、PNG 保存与剪贴板复制也全部通过。
- 旧 v3 测试身份的 ScreenCapture 授权已精确撤销，对应测试 App 已移入废纸篓；`.build` 中只剩 `com.huanghaohai.screenshot` 正式应用。
- M9-T4 最终重建确认 Info.plist 版本为 0.8.0 (8)，designated requirement 为 `identifier "com.huanghaohai.screenshot"`，`.build` 中 App 数量为 1，Finder 等价启动后正式进程存活。
- 冻结前状态漂移集中在 README、架构/路线、AGENTS 和 session-handoff；已统一更新为 v0.8.0 完成，并把 `v0.8.0` 标签记录为唯一 v1.0 分支起点。

## Technical Decisions
| Decision | Rationale |
|----------|-----------|
| Info.plist 作为受版本控制的打包输入 | 避免每次打包动态拼接元数据，便于审查和复现 |
| 打包产物放在 `.build/app/Screen-Shot.app` | 保持生成物不进入 Git，同时提供固定真机测试路径 |
| 打包脚本负责 Release 构建、组装、签名和自检 | 单一入口降低手工步骤和应用身份漂移 |
| 先支持可选图标资源，M9-T2 再补正式 `.icns` | T1 不预设未确认的视觉方案 |
| 第二版采用代码生成的扁平矢量母版 | 用户反馈的核心是生成感和过度解释；确定性几何更易控制克制程度、比例和小尺寸表现 |
| 第三版采用粗圆角线条与两层玻璃关系 | Apple 当前材质体系要求粗线、圆角、分层和简化源图；用户也明确要求线条抽象及功能含义 |
| refraction 只用于线条交叠处 | 2026 官方建议选择性使用折射并减少过度透明，保证小尺寸锐度 |
| 开放交叠方案作为当前首选 | 两个非闭合圆角轮廓在接缝处交错，既能联想到多帧拼接，又不会画出真实窗口内容 |

## Issues Encountered
| Issue | Resolution |
|-------|------------|
| 完整 Xcode 未安装 | 当前 SwiftPM 构建和无框架测试可运行；若图标工具链受限，在 M9-T2 单独处理 |
| 首次色键移除调用 `python` 失败 | 当前系统只有 `python3`；改用 `python3` 后成功生成透明母版，失败尝试没有产生项目资源 |
| `qlmanage` 命令行缩略图服务无输出且持续运行 | 约 10 秒后中止，改用真实 Finder 定位、LaunchServices 登记和应用启动验证 |
| B 方案 SVG 描边未被 ImageMagick 输出 | 用同色圆角矩形并集构成连续笔画，避免依赖 SVG stroke 渲染 |
| 第三版首轮 SVG filter 被 ImageMagick 渲染为黑底 | 移除滤镜，改用低对比渐变、外层阴影形和多层描边模拟静态材质 |
| ImageMagick 继续把 SVG gradient 渲染为黑色 | 改用 macOS 原生 `sips` 栅格化，同一 SVG 的暖灰渐变和透明玻璃均正确输出 |

## Resources
- `AGENTS.md`
- `feature_list.json`
- `docs/PLAN.md`
- `docs/V1_PLAN.md`
- `Package.swift`
