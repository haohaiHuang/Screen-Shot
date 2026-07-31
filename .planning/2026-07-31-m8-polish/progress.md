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

### Phase 4: M8-T2 屏幕录制权限预检与恢复

- **Status:** complete
- Actions:
  - 用户要求继续下一项，范围锁定为权限预检与恢复。
  - 审计 `WindowCatalog`、窗口选择器和系统 CoreGraphics 权限 API。
  - 确认现有实现没有 preflight，且普通枚举/缩略图错误被权限猜测覆盖。
  - 新增独立权限状态核心与无框架测试 runner。
  - 窗口枚举前接入 preflight，权限请求改为显式用户动作。
  - 从系统设置返回应用时自动检查；权限撤销会清空窗口和过期选择。
  - 普通枚举和缩略图失败保留独立错误，不再猜测为权限问题。
  - 真机节点发现 `swift run` 没有独立 `.app`/bundle 身份，系统设置不会稳定显示
    Screen-Shot；当前进程由 ChatGPT/Codex host 启动，不能要求用户撤销宿主权限。
  - 经用户同意，在 `.build/m8-permission-test-v1/` 生成并打开隔离的
    `Screen-Shot Dev.app`；稳定 Bundle ID 和 ad-hoc bundle 签名校验通过，不进入 Git。
  - 用户真机发现授权通过后 UI 不会自动恢复，进入授权后状态同步修复。
  - 新增权限重检协调器：运行中到达的重检合并到下一轮，并保留一次性授权提示。
  - 权限请求结束后无条件重新检查；系统允许结果可直接驱动一次真实窗口枚举，
    枚举失败时仍以最新 preflight 区分权限与普通错误。
  - 权限 runner 扩展到 24 项断言并通过。
  - 重建 `.build/m8-permission-test-v2/Screen-Shot Dev.app`，使用固定
    designated requirement；签名严格校验通过并已打开供复测。
  - 用户复测确认请求按钮是一次性且授权后仍不刷新。
  - 首次请求后按钮改为“重新检查权限”；合并重检不再丢弃当前批次的授权提示。
  - 临时加入 `[DEBUG-permission-f47a]` 定点日志，第三版仅记录 request、preflight
    和 ScreenCaptureKit 枚举成败，复测后必须移除。
  - v3 自动与手工重检均失败；退出后读取日志，确认 request/preflight 始终为 false，
    ScreenCaptureKit 未执行，问题定位为旧 TCC 记录与后续测试签名身份不匹配。
  - 下一轮改用首次即固定签名要求的全新 Bundle ID，不重置现有 TCC。
  - v4 用户反馈点击无可见反应；实时日志证明动作已执行，但系统 request/preflight
    均返回 false。下一步检查系统设置是否新增 `Screen-Shot Permission Test` 条目。
  - 不重置权限，关闭并重开同一 v4 后 preflight=true、窗口枚举成功；确认该系统
    必须重启应用进程才能让屏幕录制授权生效。
  - T2 恢复交互改为真实系统行为：请求后提示在设置中允许，再“退出并重新打开”；
    删除无效的同进程“重新检查权限”路径。
  - 新增 `.app` 自重启入口和重启失败错误；非 `.app` 开发运行方式会提示手动重启。
  - 移除 `[DEBUG-permission-f47a]` 临时定点日志。
  - v5 真机验证“退出并重新打开”成功，重启后授权和窗口列表恢复。
  - 明确选择“以后”不做定时轮询；保留启动、scene active 和显式操作三类检查触发。
  - 根据用户反馈补回“重新检查状态”按钮；未授权时显示明确结果，同时保留
    “退出并重新打开”和系统设置入口。
  - 用户要求清理 v1–v5 测试实例和既有测试授权，重新验证手工刷新；已核对目标目录、
    当前运行进程和两个测试 Bundle ID，待执行精确清理。
  - 关闭全部旧测试进程，精确重置两个测试 Bundle ID；v1–v5 目录已用系统 `trash`
    移入废纸篓，可恢复，项目源码和 ChatGPT 权限未受影响。
  - 完整 `./init.sh` 和差异检查通过。
  - 仅创建并打开全新的 `.build/m8-permission-manual-refresh/` 测试包，使用未注册过的
    Bundle ID `com.huanghaohai.screenshot.manualrefreshtest.20260731`，严格签名校验通过。
  - 用户真机确认重启恢复有效，但“重新检查状态”没有可见反馈。
  - 新增回归断言后 `CapturePermissionTests` 按预期 RED：缺少
    `ScreenCapturePermissionFeedback`；随后实现同步 preflight 反馈，并让异步目录刷新
    只负责后续枚举，不再决定手工反馈是否出现。
  - 权限 runner 增至 30 项并全绿；旧手工刷新测试实例及其独立授权已清理。
  - 创建并打开修复版 `.build/m8-permission-manual-refresh-v2/`，使用全新 Bundle ID
    `com.huanghaohai.screenshot.manualrefreshtest.20260731v2`，等待最终真机复测。
  - 用户复测仍认为“重新检查状态”无效；Computer Use 确认当前运行的确是 v2 测试包，
    按钮可点击，且点击前后均显示相同的未授权说明。根因从“动作未执行”收敛为
    “相同检查结果没有新的可见反馈”。
  - 继续复核发现手工检查仍被进程内旧 preflight 拦截；改为用户点击时允许一次真实
    ScreenCaptureKit 枚举，枚举成功直接恢复，失败才维持拒绝并提示重启。
  - 将协调器语义从 `authorizationHint` 收紧为 `enumerationAllowed`，权限 runner
    30 项断言全部通过，差异格式检查通过。
  - `./init.sh` 完整通过。
  - 创建固定 designated requirement 的全新 v3 测试包；授权后未重启进程，手工真实
    枚举成功，Computer Use 确认界面直接恢复为窗口列表。重启路径降级为枚举失败兜底。
  - 用户确认 M8-T2 真机测试通过。
  - 精确撤销 v2 ScreenCapture 授权并将 v2 测试 App 移入废纸篓；Computer Use 检查
    系统设置授权列表，确认仅保留必要的 v3 Screen-Shot 测试实例，其他应用权限未改动。
  - 同步 `feature_list.json`、正式进度、架构、README、交接和项目状态，M8-T2 准备提交。
  - 最终差异审查修复失败兜底提示过早清空：仅在真实枚举成功并保持 authorized 后
    清除手工反馈，枚举失败继续显示重启说明。
  - 用户确认重开后 v4 已是授权状态，并明确要求清理后重测首次授权。
  - 校验目标 Bundle ID 后，仅对
    `com.huanghaohai.screenshot.permissiontest` 执行 `tccutil reset ScreenCapture`；
    重启同一测试包，日志确认 preflight=false，当前已回到真实未授权初始状态。

### Phase 4: M8-T3 拼接质量与动态内容告警

- **Status:** complete
- Actions:
  - 用户要求继续，范围锁定为连续配准失败的质量告警。
  - 启动基线 `./init.sh` 全绿；Git 工作区干净，最近提交为 M8-T2。
  - `feature_list.json` 的 M8-T3 已切换为 `in-progress`，T4/T5 保持未开始。
  - 先添加连续失败、恢复追加和静止不误报断言；目标测试因质量跟踪器与重叠不足
    事件尚未实现而按预期 RED。
  - 实现 `StitchQualityTracker`、`insufficientOverlap`、会话统计和橙色恢复建议；
    状态测试转绿，应用构建通过。
  - 把 95% 重叠门禁提取为 `StitchQualityRules`，确定性验证 569/600 可继续、
    570/600 判定重叠不足；全部拼接回归转绿，差异格式检查通过。
  - 增加 `unexpectedMotion` 覆盖大幅反向误匹配，普通静止保持 discarded。
  - 完整 `./init.sh` 全绿：应用构建、拼接、导出、生命周期和权限 runner 均通过。
  - 使用相同 v3 Bundle ID 和固定 designated requirement 更新已授权测试 App；
    签名严格校验通过并已重新打开，未新增系统授权实例，等待真机质量告警验收。
  - 用户反馈未出现告警；读取结束页确认只有 appended/discarded，所有明确质量失败
    计数均为 0。进入定点事件转储诊断，不先调整阈值。
  - 启用既有 `SCREENSHOT_DEBUG_DUMP=1` 并完成第二轮真机复现；171 帧日志显示
    frame 117–170 连续 verification failure，检测路径实际已触发，下一步定位 UI。
  - 精确统计最大连续失败为 56 帧；结束页 AX 显示累计失败 70，但 banner 因
    捕获结束条件被隐藏。诊断收敛到告警展示生命周期，而不是检测阈值。
  - 移除 banner 的 capturing-only 条件；未恢复告警在结束页继续显示，并追加
    “当前结果可能不完整，建议重新截取”。tracker 新增结束事件不清除告警断言。
  - 目标测试和应用构建通过；更新同一 v3 App 并开启第二轮事件转储，等待 AX 绿检。
  - 用户完成复测；新日志最大连续失败 79 帧，结束页 AX 成功读到持久质量告警，
    原始“似乎没有出现告警”反馈环由红转绿。
  - 两个临时 `ScreenShot-Debug-*` 目录已移入废纸篓；测试 App 已恢复为无转储环境
    的正常启动，未新增授权身份。

### Phase 4: M8-T4 导出操作状态与错误反馈

- **Status:** complete
- Actions:
  - 用户要求继续下一项，范围锁定为保存/复制的进行中、成功、取消、失败与重试状态。
  - 启动基线 `./init.sh` 全绿；Git 工作区干净，最近提交为 M8-T3。
  - `feature_list.json` 的 M8-T4 已切换为 `in-progress`，M8-T5 保持未开始。
  - 审计确认保存路径没有进行中门禁，快速连点可并发打开多个 `NSSavePanel`；
    取消语义虽正确但未测试，失败和重试只有字符串反馈。
  - 决定在 `ImageExport` 增加纯导出状态核心，由会话和无框架 runner 共同使用。
  - 先增加 17 项导出状态断言；`ExportTests` 因 `ExportOperationState` 尚未实现而
    按预期 RED。
  - 实现纯 `ExportOperationState`，覆盖保存中锁定、成功、取消保留旧结果、失败重试
    以及复制失败重试；目标 runner 转绿。
  - 会话改用纯状态核心，保存中的重复调用在创建面板前被拒绝；结束页同步禁用保存和
    复制按钮、显示进度及带成功/失败图标的反馈。
  - `swift build`、`ExportTests`、JSON 解析和差异格式检查通过。
  - 复用唯一保留的 v3 已授权测试 App，替换为当前构建并按原 Bundle ID 和固定
    designated requirement 重签；严格签名校验通过，未创建新授权实例，已重新打开。
  - 集成后的完整 `./init.sh` 全绿；等待 M8-T4 保存/取消/重复点击和剪贴板粘贴真机验收。
  - 用户真机确认保存、取消、重复点击及剪贴板粘贴路径全部通过；M8-T4 验收完成。

### Phase 5: M8-T5 总验收与 v0.7.0 收尾

- **Status:** in_progress
- Actions:
  - 用户要求开始下一项，范围锁定为跨 Task 验证、文档同步和版本收尾，不新增功能。
  - 启动基线 `./init.sh` 全绿；Git 工作区干净，最近提交为 M8-T4。
  - `feature_list.json` 的 M8-T5 已切换为 `in-progress`，T1–T4 均保持完成。
  - 当前最高版本和标签为 `v0.6.1`；`CHANGELOG.md` 尚无 0.7.0 条目。
  - v3 真机测试 App 仍在运行，固定 designated requirement 与严格签名校验通过，
    未创建新的系统授权身份。
  - 复核既有真机证据：权限、生命周期、半屏/大屏、普通长文、多栏、播放动态内容、
    PNG 与剪贴板均已覆盖；最终矩阵只需补小窗口与暂停动态内容的组合冒烟。
  - 最终冒烟发现：捕获中缩小目标窗会正确报尺寸变化，但返回后不刷新窗口快照，
    重新开始仍可能无法捕获；暂停 T5 版本收尾，进入诊断与修复。
  - Computer Use 已把 v3 测试 App 的“返回后再次开始”路径纳入真机反馈环；目标
    Tabbit 的实际 Bundle ID 为 `com.tab-browser.Tabbit`。
  - 真机最小复现已跑红：目标窗实际缩为约 1201×656，首次会话正确报告
    `1621×823 → 1201×656`；返回后不刷新直接开始，状态仍显示旧画布高度 891px、
    追加段数为 0，证明恢复会话继续消费旧窗口快照/输出配置。
  - 代码审计确认根因不是 refresh 缺失，而是 refresh 后只保留旧 selection ID、
    没有换成新 `WindowInfo`；返回页先于异步刷新出现还存在快速重试竞态。
  - 对缩小后的目标滚动一页，旧会话累计丢弃 1,259 帧仍为 0 个追加段，确认不是
    短暂启动延迟，而是稳定的旧画布恢复失败。
  - 返回页手工“刷新”后再次开始仍为 891px/0 追加，排除 refresh 未执行，锁定为
    同 windowID 的新 `WindowInfo` 未回写 selection。
  - 实施局部修复：返回动作等待 `catalog.refresh()` 完成并映射最新同 ID 窗口后
    才退出会话页；任意目录更新均替换 selection 对象，加载期间禁用开始按钮。
  - `swift build` 和差异格式检查通过；下一步更新同一 v3 真机 App 并重跑原复现环。
  - 同一 v3 Bundle ID 重签和严格校验通过；选择当前小窗口后首次会话画布为 656px，
    已从修复前错误的 891px 转绿，证明新枚举快照进入 `FrameCapture`。
  - 原始真机复现环转绿：捕获中再次缩放从 1201×656 到 1003×552 后正确失败；
    点击返回等待刷新，再次开始的画布为 552px，不再复用旧尺寸。
  - Computer Use 的整页跳转已确认目标页面实际移动，但当前会话仍只记录 discarded；
    该操作可能超过小窗口可靠重叠范围，下一步改用连续小步滚动区分恢复问题与过快滚动。
  - 进一步将目录变化监听从基于 Equatable 的 `onChange` 改为每次发布都触发的
    `onReceive`，覆盖手工刷新与前台刷新；应用构建和格式检查通过。
  - 最终修复版已更新到同一 v3 真机 App，固定签名校验通过并重新打开，等待用户按
    原始操作路径确认慢速滚动可继续拼接。
  - 修复后的完整 `./init.sh` 全绿；版本收尾继续暂停，直到用户确认原始真机路径恢复。
  - 用户复测确认返回后再次开始仍不能正常截屏；前一修复只解决最新尺寸进入会话，
    未解决新会话 0 追加/持续 discarded。继续诊断，不提交或打版本标签。
  - 以 `SCREENSHOT_DEBUG_DUMP=1` 重启同一签名测试 App，环境变量在进程启动后立即
    清除；准备对第二次会话滚动前后帧 PNG 做哈希比较。
  - 新建 `ScreenShot-Debug-144324`：连续帧均为 1409×611 且 PNG 哈希持续变化，
    排除第二次 SCStream 冻结；事件仍为 `discarded(dy: -0.0)`，转向配准输入诊断。
  - 对目标发出 12 次小步向下滚动后，转储增至 580 帧但 540–579 仍全部
    `discarded(dy: -0.0)`；需直接比对滚动前后帧确认目标内容是否进入捕获图。
  - 视觉比对 frame-0113/0579 确认主内容大幅滚动、固定浏览器侧栏和顶部导航不动；
    定位为首接缝全窗配准被固定区域锁零的自举问题，而不是第二次会话流故障。
  - 建立 agent 可运行的 RED 回归：
    `STITCH_REPLAY_DIR=~/Desktop/ScreenShot-Debug-144324 swift run StitchingTests`。
    重放 1,453 帧仅输出 1409×611 首屏，明确失败于“真机重放产出长图”断言。
  - 已返回选择页停止转储，完整样本稳定为 3,528 帧；此前 1,453 是采集中间值。
  - 对 100–650 帧按 5 帧窗口计算图像差异并视觉复核，选定
    `frame-0490` → `frame-0495` 作为真实垂直滚动探针；下一步先验证局部候选
    配准，再添加固定顶部+侧栏的确定性 RED 回归。
  - 探针进一步收敛：相邻 `frame-0493` → `frame-0494` 的区域裁剪仍全部锁零，
    运动像素掩码在 4–20 阈值范围均测得 `dy=222、dx=5`；较远帧会失真，因此实现
    需要“最近帧运动参考 + 水平漂移门禁”，并在成功追加后同步参考。
  - 新增固定顶部+侧栏的确定性回归；测试先因缺少
    `TranslationMeasurer.measureMovingContent` 按预期编译 RED。
  - 实现运动像素配准、运动包围盒、独立近邻参考和 1% 水平漂移门禁；几何校准使用
    近邻帧对，但画布仍从原始首帧重建。
  - 合成自举回归与全部既有 `StitchingTests` 已转绿；下一步运行停止增长后的
    3,528 帧真机目录重放。
  - 首版全分辨率运动掩码重放持续满核超过 3 分钟，主动中止；改为 128px 快速探测、
    320px 精确复核的两阶段路径，普通帧不进入第二级。
  - 首轮低分辨率完整重放仍只有首屏；定点探针确认 128px 的 dx 不可靠，而 320px
    对真实滚动测得 `dy≈224/dx≈0`，纯横向轮播仍为 `dy=0`。
  - 短段事件诊断定位旧侧栏检测把右侧 704px 正文误裁；运动路径改用按列变化率，
    真机边界恢复为 left 241/right 6（加内容回退后 217/0）。
  - 旧逐像素重叠校验继续否决正确 `dy≈224`；改为 128px/320px 两级位移一致性
    门禁后，80 帧短段连续追加 34px 和 223px，输出 1409×774。
  - 完整 3,528 帧真机回放最终全绿：宽度保留 1409px，输出 1409×774，
    高于 611px 首屏；所有合成与既有拼接回归同时通过。
  - 视觉复核回放输出：固定 Tabbit 侧栏和顶部仅保留一次；诊断期间长时间等待造成
    横向轮播卡片在接缝处出现动态叠影，属于既有动态内容质量边界。
  - `./init.sh` 完整通过：应用构建、拼接、导出、生命周期和权限 runner 全绿。
  - 用当前构建原位更新唯一 v3 已授权测试 App，固定 designated requirement 与
    严格签名校验通过；`SCREENSHOT_DEBUG_DUMP` 为空，已退出旧进程并重新打开新版本，
    未创建新的系统授权实例，等待用户按“缩放失败→返回→再次开始→慢速滚动”复测。
  - 用户真机确认窗口缩放恢复路径通过；M8 最后一个异常恢复阻塞解除。
  - 用户决定把视频、GIF 和窗口动画的稳定帧采样/动态区域冻结放到 M9；M8 保持
    “检测并告警、建议暂停”的既定边界，开始 v0.7.0 文档、状态、提交和标签收尾。
  - `feature_list.json` 已将 `feat-009` 和 M8-T5 标为 done，并新增
    `feat-010 / M9 动态内容稳定截取`。
  - README、架构、路线、M8 Task、CHANGELOG、正式进度、交接和 AGENTS 状态已同步
    到 v0.7.0；动态内容边界和 M9 验收目标均已明确记录。
  - M8 计划 Phase 5 完成，下一步只做最终校验、提交和 `v0.7.0` 标签。

## Test Results

| Check | Expected | Actual | Status |
|---|---|---|---|
| 计划隔离 | 不覆盖项目根 `progress.md` | 使用 `.planning/2026-07-31-m8-polish/` | PASS |
| JSON 任务追踪 | `feature_list.json` 可解析 | T1–T4 done，T5 not-started | PASS |
| 差异格式 | 无空白或补丁格式错误 | `git diff --check` 通过 | PASS |
| 生命周期 runner | 状态、幂等、失败和尺寸锁定通过 | 21 项断言全部 PASS | PASS |
| 权限 runner | 授权、拒绝、撤销和普通错误分类通过 | 30 项断言全部 PASS | PASS |
| 质量告警 runner | 连续失败触发、恢复清除、静止不误报 | 全部断言 PASS | PASS |
| 完整基线 | 所有产品与回归测试通过 | `./init.sh` PASS | PASS |
| T1 真机异常矩阵 | 返回、目标窗关闭、窗口缩放均可恢复 | 用户确认三项均通过 | PASS |
| T2 真机权限矩阵 | 未授权、手工恢复、自重启兜底 | 用户确认通过 | PASS |
| T3 真机动态内容 | 连续失败后告警可见且结束页保留 | 最大连续 79 帧失败，AX 告警可见 | PASS |
| T4 导出状态 runner | 保存锁定、取消、失败重试与复制反馈 | 17 项状态断言和 2 项剪贴板断言全部 PASS | PASS |
| T4 真机导出 | 保存/取消/重复点击与剪贴板真实粘贴 | 用户确认全部通过 | PASS |
| 固定背景真机重放 | 3,528 帧可突破首屏且保持完整宽度 | 1409×611 → 1409×774 | PASS |
| 尺寸变化恢复 | 返回后使用最新窗口尺寸并可继续拼接 | 用户最终确认通过 | PASS |

## Error Log

| Timestamp | Error | Attempt | Resolution |
|---|---|---:|---|
| 2026-07-31 | `CaptureLifecycleTests` 的全局失败计数受 MainActor 隔离，断言函数非隔离 | 1 | 给 `check` 添加 `@MainActor` |
| 2026-07-31 | Swift 6 禁止对 `Any` 直接做总会成功的 `CFDictionary` 条件桥接 | 1 | 先解码为 `NSDictionary`，再显式桥接给 `CGRect` |
| 2026-07-31 | 系统设置中没有 Screen-Shot 权限项 | 1 | 确认 `swift run` 仅产出无 bundle 身份的裸可执行文件；需独立测试 `.app` 才能完成 T2 权限切换真机验收 |
| 2026-07-31 | 临时 `.app` 构建命令因包含删除旧目录被安全策略拒绝 | 1 | 不做覆盖或删除，改用新的版本化 `.build/m8-permission-test-v1/` 目录 |
| 2026-07-31 | 统一日志无 TCC 返回值，LLDB 附加测试进程受调试权限限制 | 1 | 停止运行时探测，改在纯状态核心建立“加载中重检不可丢失”的回归测试 |
| 2026-07-31 | 记录 v4 结果时误把两个计划文件的补丁上下文混用 | 1 | 分别读取 findings/progress 末尾后拆分更新 |
| 2026-07-31 | 自重启交互的跨文件补丁分段格式无效 | 1 | 拆分为权限模块、目录、界面和文档四个独立补丁 |
| 2026-07-31 | 手工检查入口补丁的目录上下文位置不匹配 | 1 | 读取当前文件后按实际顺序添加 published 状态、方法和界面 |
| 2026-07-31 | 手工检查反馈回归测试找不到 `ScreenCapturePermissionFeedback` | 1 | 预期 RED；新增纯反馈逻辑并接入目录手工检查 |
| 2026-07-31 | Computer Use 首次点击参数误放在 `target.element_index` | 1 | 按技能接口改为顶层 `element_index`，点击成功 |
| 2026-07-31 | 三个已删除测试 App 的 Bundle ID 无法被 `tccutil` 解析 | 1 | 不做全局 reset；通过系统设置授权列表确认无残留，仅精确撤销仍可解析的 v2 |
| 2026-07-31 | 当前进程没有权限只读打开用户 TCC 数据库 | 1 | 改用 Computer Use 读取系统设置中的实际授权列表 |
| 2026-07-31 | `StitchingTests` 找不到 `StitchQualityTracker` 和 `insufficientOverlap` | 1 | 预期 RED；下一步实现最小质量状态核心和明确事件 |
| 2026-07-31 | 仅剩 20px 重叠的合成帧被 Vision 锁为 `dy=-298`，未进入大位移门禁 | 1 | 不重复调图；把 95% 重叠规则提取为纯边界规则并直接测试 |
| 2026-07-31 | `ExportTests` 找不到 `ExportOperationState` 及保存/复制结果类型 | 1 | 预期 RED；实现 `ImageExport` 内的纯导出状态核心 |
| 2026-07-31 | `git status` 瞬时显示计划签名 `.attestation.tmp.*` | 1 | 复查时原子替换已完成、临时文件已自行清理；正式签名有效 |
| 2026-07-31 | Computer Use 用显示名 `Tabbit浏览器` 定位目标失败 | 1 | 用 `list_apps()` 解析为 Bundle ID `com.tab-browser.Tabbit`，后续固定使用该标识 |
| 2026-07-31 | Computer Use 截图输出复用了未持久化的 `fs1` 变量 | 1 | 窗口拖拽动作已执行；后续重新导入文件模块并读取最新状态，不重复拖拽 |
| 2026-07-31 | 尺寸恢复真机重放只产出 1409×611 首屏 | 1 | 预期 RED；停止采集后用同一完整 3,528 帧目录作为拼接自举修复回归 |
| 2026-07-31 | 首版合成自举模型的固定顶部占比过高，导致固定栏检测也把正文判为静态 | 1 | 将模型顶部从 250px 收敛到仍可锁零但正文运动占优的 180px；回归验证完整链路而非制造不可能几何 |
| 2026-07-31 | 全分辨率运动掩码重放持续满核超过 3 分钟 | 1 | 中止该轮，改为 128px 快筛 + 320px 精测的两阶段探测 |
| 2026-07-31 | 运动配准正确但旧侧栏检测误裁右侧 704px 正文 | 1 | 仅运动路径改用列变化率检测，普通路径保留原算法 |
| 2026-07-31 | 正确的动态页面位移被逐像素重叠校验拒绝 | 1 | 用两级分辨率位移一致性替代运动路径像素校验，保留其他质量门禁 |

## 5-Question Reboot Check

| Question | Answer |
|---|---|
| Where am I? | Phase 5 完成：M8 自动化、真机与文档均已闭环 |
| Where am I going? | 提交并标记 v0.7.0；下一里程碑为 feat-010 / M9 |
| What's the goal? | 以可重启、证据完整的状态完成 M8 |
| What have I learned? | 见 `findings.md` |
| What have I done? | M8-T1~T5、固定背景恢复修复、全量验证和版本文档均完成 |
