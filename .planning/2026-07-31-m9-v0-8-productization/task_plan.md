# Task Plan: M9 v0.8.0 产品化收尾

## Goal
把已经通过功能验收的 Screen-Shot 固化为具有稳定应用身份、正式图标、可重复打包和可回归验证的 v0.8.0 `.app`，并留下可供 v1.0 创建干净分支的冻结基线。

## Current Phase
M9 / v0.8.0 — completed

## Tasks

### M9-T1：稳定应用身份与标准 `.app` 打包
- [x] 冻结显示名称 `Screen-Shot` 与 Bundle ID `com.huanghaohai.screenshot`
- [x] 补齐 Info.plist 与 v0.8.0 版本元数据
- [x] 提供可重复执行的 Release `.app` 打包脚本
- [x] 对产物执行本地 ad-hoc 签名和结构校验
- [x] 验证 Finder 等价路径可启动
- **Status:** completed

### M9-T2：正式应用图标与展示元数据
- [x] 设计并确认正式图标
- [x] 生成 `.icns` 资源并接入应用包
- [x] 验证 Finder、Dock 与应用窗口展示
- **Status:** completed

### M9-T3：稳定权限身份与真机回归
- [x] 用正式 Bundle ID 回归权限申请、手工检查和重新打开
- [x] 回归窗口选择、长截图、保存与复制
- [x] 精确清理旧的临时测试应用和非必要 TCC 身份
- **Status:** completed

### M9-T4：v0.8.0 总验收与冻结
- [x] 运行完整 `./init.sh`、打包校验和差异检查
- [x] 更新 README、架构、路线、CHANGELOG、进度与交接文档
- [x] 完成中文提交并创建 v0.8.0 标签
- [x] 确认工作树干净，记录 v1.0 分支起点
- **Status:** completed

## Decisions Made
| Decision | Rationale |
|----------|-----------|
| M9 是 v0.x 的最后一个里程碑 | 用户已确认 M 系列仅用于 v0.x，v1.0 将从 V1-T01 重新编号 |
| Bundle ID 使用 `com.huanghaohai.screenshot` | 与既有 M8 权限测试身份命名一致，去掉测试后缀后可形成稳定正式身份 |
| v0.8.0 仅做本地 ad-hoc 签名 | Developer ID 签名和公证不属于当前本地版本收尾范围 |
| 图标独立为 M9-T2 | 先锁定可重复打包和身份，再接入视觉资产，便于分别验收 |
| 一次只推进一个 M9 Task | 遵守仓库“一次一个 feature/task”的工作约束 |

## Errors Encountered
| Error | Resolution |
|-------|------------|
| 首次任务清单补丁未匹配规划进度模板 | 读取实际模板后按现有字段重新写入，首次尝试未改动文件 |
