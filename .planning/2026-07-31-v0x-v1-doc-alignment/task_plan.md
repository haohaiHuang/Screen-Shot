# Task Plan: v0.x / v1.0 文档编号对齐

## Goal
统一所有当前状态文档：M 系列只描述 v0.x，M9 对应 v0.8.0 产品化收尾；v1.0
从最终 v0.x 标签创建干净分支，并以 `V1-T01` 重新编号。

## Current Phase
Complete — v0.x / v1.0 文档编号已对齐

## Phases

### Phase 1: 需求与冲突盘点
- [x] 确认用户的版本与编号基准
- [x] 搜索所有 M9、v1.0、动态内容及遗留项引用
- [x] 记录当前冲突
- **Status:** complete

### Phase 2: 结构锁定
- [x] 定义 v0.x M 系列与 v1.0 Task 系列边界
- [x] 确定 M9 与 v1.0 待办的归属
- [x] 建立独立 v1.0 规划文档结构
- **Status:** complete

### Phase 3: 文档与状态同步
- [x] 更新 feature_list、路线、架构、README、交接和历史状态
- [x] 移除当前文档中“M9=动态内容”的过期口径
- [x] 更新规划进度文件
- **Status:** complete

### Phase 4: 验证
- [x] JSON、链接、关键词和差异格式检查
- [x] 运行 `./init.sh`
- [x] 对抗性检查是否存在编号或范围冲突
- **Status:** complete

### Phase 5: 交付
- [x] 更新正式进度
- [x] 提交文档一致性变更
- [x] 向用户报告新的唯一基准
- **Status:** complete

## Decisions Made
| Decision | Rationale |
|----------|-----------|
| M 系列仅属于 v0.x | 用户明确要求 v1.0 不继承历史 M 编号 |
| M9 对应 v0.8.0 产品化收尾 | 当前 v0.7.0 后的下一 v0.x 工作是应用图标、身份和标准 `.app` |
| v1.0 使用 `V1-T01` 起的新 Task 序列 | 干净分支应有独立状态与验收，不携带 v0.x 编号债务 |
| v1.0 待办不放入当前 v0.x feature 状态表 | 避免当前未完成 Feature 与未来分支计划混为一谈 |

## Errors Encountered
| Error | Resolution |
|-------|------------|
| 首个跨文件补丁因 `feature_list.json` 紧凑数组格式与 `jq` 展示格式不同而上下文不匹配 | 未产生部分写入；改为按源文件真实内容拆分小补丁 |
