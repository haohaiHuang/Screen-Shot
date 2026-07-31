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

## Technical Decisions
| Decision | Rationale |
|----------|-----------|
| Info.plist 作为受版本控制的打包输入 | 避免每次打包动态拼接元数据，便于审查和复现 |
| 打包产物放在 `.build/app/Screen-Shot.app` | 保持生成物不进入 Git，同时提供固定真机测试路径 |
| 打包脚本负责 Release 构建、组装、签名和自检 | 单一入口降低手工步骤和应用身份漂移 |
| 先支持可选图标资源，M9-T2 再补正式 `.icns` | T1 不预设未确认的视觉方案 |

## Issues Encountered
| Issue | Resolution |
|-------|------------|
| 完整 Xcode 未安装 | 当前 SwiftPM 构建和无框架测试可运行；若图标工具链受限，在 M9-T2 单独处理 |

## Resources
- `AGENTS.md`
- `feature_list.json`
- `docs/PLAN.md`
- `docs/V1_PLAN.md`
- `Package.swift`
