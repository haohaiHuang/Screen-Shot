# AGENTS.md

Project harness for reliable agent-assisted development.

## Project Context

- **Product**: macOS 长截屏（滚动截屏）工具 — Screen-Shot
- **Platform**: macOS 26+ 原生桌面应用（普通窗口形态，Liquid Glass 风格）
- **Tech stack**: Swift 6 + SwiftUI + ScreenCaptureKit；拼接 = Vision 配准主引擎；Ollama 仅为未来候选能力；SwiftPM 构建
- **文档**: `README.md`（使用）· `docs/PLAN.md`（v0.x 路线）· `docs/V1_PLAN.md`（v1.0 草案）· `docs/ARCHITECTURE.md`（当前实现）
- **Current phase**: v1.0 总验收中（分支 `v1.0`，从 `v0.8.0` 标签创建）；执行状态以 `feature_list.json` v1.0 独立状态表为准，核心 Task T01/T02/T05/T06 done、T03 partial（用户拍板接受低纹理已知限制）、T04 延后至分发阶段，总验收通过后合回 main 并打 v1.0.0 标签；v0.x 已冻结，不在本分支夹带 v0.x 功能变更

## Startup Workflow

Before writing code:

1. **Confirm working directory** with `pwd`
2. **Read this file** completely
3. **Read project docs** (`README.md`, `docs/ARCHITECTURE.md`, `docs/PLAN.md`, and `docs/V1_PLAN.md` when planning v1.0)
4. **Run `./init.sh`** to verify environment is healthy
5. **Read `feature_list.json`** to see current feature state
6. **Review recent commits** with `git log --oneline -5`

If baseline verification is failing, repair that first before adding new scope.

## Working Rules

- **One feature at a time**: Pick exactly one unfinished feature from `feature_list.json`
- **Deferred is not active**: `deferred` entries preserve history but are not selectable work; only `not-started` / `in-progress` entries belong to the current development sequence
- **Verification required**: Don't claim done without running verification commands
- **Update artifacts**: Before ending session, update `progress.md` and `feature_list.json`
- **Stay in scope**: Don't modify files unrelated to the current feature
- **Leave clean state**: Next session must be able to run `./init.sh` immediately

## Required Artifacts

- `feature_list.json` — Feature state tracker (source of truth)
- `progress.md` — Session continuity log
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

1. Update `progress.md` with current state
2. Update `feature_list.json` with new feature status
3. 完成里程碑时在 `CHANGELOG.md` 追加版本条目，并打对应 git tag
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
