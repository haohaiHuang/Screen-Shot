# AGENTS.md

Project harness for reliable agent-assisted development.

## Project Context

- **Product**: macOS 长截屏（滚动截屏）工具 — Screen-Shot
- **Platform**: macOS 26+ 原生桌面应用（普通窗口形态，Liquid Glass 风格）
- **Tech stack**: Swift 6 + SwiftUI + ScreenCaptureKit；拼接 = Vision 配准主引擎；Ollama 仅为未来候选能力；SwiftPM 构建
- 使用方法见 [README.md](README.md)，现有行为见 [架构文档](docs/ARCHITECTURE.md)。
- 当前工作是 v1.0.1 稳定性修复，从 `main` 开展。选择、实现或验收 `V101-T*` 任务前，先读 [v1.0.1 修复规范与计划](docs/V1_0_1_PLAN.md) 和 [任务状态表](feature_list.json)。

## Startup Workflow

Before writing code:

1. **Confirm working directory** with `pwd`
2. **Read this file** completely
3. **Read the active plan** and the relevant section of [the architecture](docs/ARCHITECTURE.md). Use `docs/PLAN.md` and `docs/V1_PLAN.md` for release history.
4. **Run `./init.sh`** to verify environment is healthy
5. **Read `feature_list.json`** to see current feature state
6. **Review recent commits** with `git log --oneline -5`

If baseline verification is failing, repair that first before adding new scope.

## Working Rules

- **One feature at a time**: Follow the active plan order and pick the first eligible task in `feature_list.json` whose dependencies are done.
- **Deferred is not active**: `deferred` entries preserve history but are not selectable work; only `not-started` / `in-progress` entries belong to the current development sequence
- **Verification required**: Don't claim done without running verification commands
- **Update artifacts**: Record task state and evidence in `feature_list.json`. Update `progress.md` where the local log is available.
- **Stay in scope**: Don't modify files unrelated to the current feature
- **Leave clean state**: Next session must be able to run `./init.sh` immediately

## Required Artifacts

- `feature_list.json` — Feature state tracker (source of truth)
- `progress.md` — Optional local session log. Public clones use `feature_list.json` for durable evidence.
- `CHANGELOG.md` — 版本变更记录（Keep a Changelog 格式 + 语义化版本）
- `init.sh` — Standard startup and verification path
- `session-handoff.md` — Optional, for larger sessions

## Definition of Done

A feature is done only when ALL of the following are true:

- [ ] Target behavior is implemented
- [ ] Required verification actually ran (tests / lint / type-check)
- [ ] Evidence recorded in `feature_list.json` or `progress.md`
- [ ] Repository remains restartable from standard startup path

## End of Session

Before ending a session:

1. Update `feature_list.json` with task status and evidence
2. Update the local `progress.md` if present
3. 里程碑验收通过时更新 `CHANGELOG.md`。获得发布授权后打对应的 Git 标签。
4. Record any unresolved risks or blockers
5. Commit with descriptive message once work is in safe state（使用中文提交信息）
6. Leave repo clean enough for next session to run `./init.sh` immediately

## Verification Commands

```bash
# Full verification (recommended)
./init.sh
```

Required checks:
- `./init.sh`（技术栈确定后，在其中补充 build / test 命令）

## Escalation

If you encounter:
- **Architecture decisions**: Consult project architecture docs if present, otherwise ask user
- **Unclear requirements**: Check product/requirements docs if present, otherwise ask user
- **Repeated test failures**: Update progress, flag for human review
- **Scope ambiguity**: Re-read `feature_list.json` for definition of done
