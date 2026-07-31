# Progress Log: M8 打磨

## Session: 2026-07-31

### Phase 1–2: 现状审计与 Task 拆分

- **Status:** complete
- Actions taken:
  - 建立隔离计划目录和计划、发现、进度文件。
  - 确认 M8 目标是按 Task 执行，不立即进入实现。
  - 审计窗口枚举、权限提示、捕获流、会话状态机、捕获 UI 和导出路径。
  - 识别捕获中直接返回未 stop、流结束不改状态、失败不停止捕获、无图也进入
    finished、异常计数无恢复建议等具体缺口。
  - 将 M8 拆为 5 个顺序 Task，并为每项定义范围、验收、验证和计划提交。
  - 明确延后底部 72px 自动补回、动态区域分割、Ollama、自动滚动和发布签名。
- Files created:
  - `.planning/.active_plan`
  - `.planning/2026-07-31-m8-polish/task_plan.md`
  - `.planning/2026-07-31-m8-polish/findings.md`
  - `.planning/2026-07-31-m8-polish/progress.md`
  - `docs/M8_TASKS.md`
- Files modified:
  - `feature_list.json`
  - `.planning/2026-07-31-m8-polish/task_plan.md`
  - `.planning/2026-07-31-m8-polish/findings.md`

### Phase 3: 计划确认

- **Status:** complete
- Actions:
  - 用户确认 Task 顺序和边界没有问题。
  - 将 `feat-009` 与 `M8-T1` 标为 `in-progress`，其余 Task 保持未开始。

### Phase 4: M8-T1 捕获生命周期与流异常

- **Status:** complete
- Actions:
  - 锁定计划后，先提交规划基线。
  - 运行 `./init.sh`，再进入生命周期实现。
  - 新增 `CaptureLifecycle` 纯状态核心和 `CaptureLifecycleTests` runner。
  - `FrameCapture` 改为可抛错、最新 2 帧缓冲，并接入 `SCStreamDelegate`。
  - 会话新增 starting/finishing/带原因 finished/typed failed，异常时停止底层流。
  - 捕获中返回会先 cancel；无图不进入导出；窗口帧尺寸变化明确失败。
  - 尺寸锁定改为读取每帧 `SCStreamFrameInfo.contentRect`，避免固定输出画布掩盖窗口缩放。
  - 过滤 ScreenCaptureKit 的非完整帧，防止空白、暂停或停止事件进入拼接器。
  - 自动化和差异审查通过。
  - 用户真机验证捕获中返回、关闭目标窗口、改变窗口尺寸三条路径均通过。
  - 同步 `feature_list.json`、正式进度和当前架构，M8-T1 已具备独立提交条件。

## Test Results

| Check | Expected | Actual | Status |
|---|---|---|---|
| 计划隔离 | 不覆盖项目根 `progress.md` | 使用 `.planning/2026-07-31-m8-polish/` | PASS |
| JSON 任务追踪 | `feature_list.json` 可解析 | `jq empty` 通过，5 个 Task 均为 not-started | PASS |
| 差异格式 | 无空白或补丁格式错误 | `git diff --check` 通过 | PASS |
| 生命周期 runner | 状态、幂等、失败和尺寸锁定通过 | 21 项断言全部 PASS | PASS |
| 完整基线 | 所有产品与回归测试通过 | `./init.sh` PASS | PASS |
| T1 真机异常矩阵 | 返回、目标窗关闭、窗口缩放均可恢复 | 用户确认三项均通过 | PASS |

## Error Log

| Timestamp | Error | Attempt | Resolution |
|---|---|---:|---|
| 2026-07-31 | `CaptureLifecycleTests` 的全局失败计数受 MainActor 隔离，断言函数非隔离 | 1 | 给 `check` 添加 `@MainActor` |
| 2026-07-31 | Swift 6 禁止对 `Any` 直接做总会成功的 `CFDictionary` 条件桥接 | 1 | 先解码为 `NSDictionary`，再显式桥接给 `CGRect` |

## 5-Question Reboot Check

| Question | Answer |
|---|---|
| Where am I? | Phase 4：M8-T1 已完成，准备独立提交 |
| Where am I going? | 提交 M8-T1 后进入 M8-T2 |
| What's the goal? | M8 按独立 Task 实施和验收 |
| What have I learned? | 见 `findings.md` |
| What have I done? | M8-T1 实现、自动化、真机验收和状态同步均完成 |
