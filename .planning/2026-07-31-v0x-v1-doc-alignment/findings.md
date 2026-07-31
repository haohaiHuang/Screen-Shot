# Findings & Decisions

## Requirements
- M 系列对应 v0.x 开发序列。
- M9 必须用于 v0.8.0 产品化收尾，不能继续代表动态内容。
- v1.0 从最终 v0.x 标签创建干净分支，Task 从 `V1-T01` 重新编号。
- 所有相关文档和状态源必须保持一致。

## Research Findings
- 当前 `feature_list.json` 把 `feat-010` 定义为 M9 动态内容稳定截取。
- `AGENTS.md`、README、PLAN、ARCHITECTURE、M8_TASKS、CHANGELOG、progress 和
  session-handoff 都沿用了“M9=动态内容”的旧口径。
- 当前没有标准 `.app` 资源、Info.plist 或应用图标；M9/v0.8.0 应聚焦产品化壳层。
- M5 Ollama 是 v0.x 中途延后的可选项，不应继续显示为当前 v0.x 未完成工作；保留
  历史编号，但状态应明确为移出 v0.x，并在 v1 规划中作为候选而非阻塞项。

## Technical Decisions
| Decision | Rationale |
|----------|-----------|
| 新建 `docs/V1_PLAN.md` | 将未来分支的能力范围与当前 v0.x source of truth 分离 |
| `feature_list.json` 仅保留 M9 作为当前未完成项 | 确保“一次一个 Feature”规则有唯一下一项 |
| M9 本地使用 ad-hoc 签名，正式签名/公证留给 v1 发布 | 当前尚无 Developer ID，且 v0.8 目标是稳定本地应用身份 |

## Issues Encountered
| Issue | Resolution |
|-------|------------|
| CHANGELOG 和 M8 记录属于历史，但包含现已失效编号 | 保留功能决策，改写为“移入 v1.0 能力清单”，不篡改验收事实 |

## Resources
- `feature_list.json`
- `docs/PLAN.md`
- `docs/V1_PLAN.md`
- `session-handoff.md`
