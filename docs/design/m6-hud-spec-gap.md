# M6 阶段1/阶段3 HUD 差距报告（AdaptiveHUD 规范 v1.0 §11）

> 里程碑：M6（`m6/hud-spec` 分支，基线 `c029de1`）。范围：规范**阶段 1（统一调度层 + 只读数据接口）**
> 与**阶段 3 中与当前 HUD 直接相关的部分**（P0–P3 分级、密度预设、场景显隐、临时提示自动消退）。
> 阶段 2（职责模板）与阶段 4（完整配置档案导入导出）按用户边界**只评估、不实现**。
> 本文只写"已核实"的结论：拿不到的接口、不成立的推断一律标 **不可靠未做**，不写猜测。

---

## 1. 当前版本与目录

| 项目 | 事实 |
| --- | --- |
| 插件版本 | `5.0.0`（五个 TOC 一致，未升版；本次为 HUD 内部行为，不改分发契约） |
| TOC | `HuaGuDuo.toc`（兜底 11509,20506,38002,50504）+ `_Vanilla 11509` / `_TBC 20506` / `_Wrath 38002` / `_Mists 50504` |
| 循环数据 | `APL/<titan|mop|tbc|vanilla>/APL_*.lua`，四端 111 专精 |
| 本次新增 | `Core/HudData.lua`（只读数据层）、`UI/HudManager.lua`（统一调度层） |
| 本次改动 | `UI/UI.lua`（模块注册、密度设置、场景清理、`/hgd hudstats`）、5 个 TOC、`tools/check_toc.py`（加载顺序不变量）、`tools/ui_smoke.lua`（新增 §8 断言）、`contracts/ui_api.md` §9、`DEVELOPMENT.md` §3 |
| 未动 | `Libs/`、`APL/`（循环数据零改动）、`Core/Engine.lua`、`Core/Executor.lua`（施法禁区）、版本号 |

目录职责（与方案 §8.1 分层对应）：

```text
Core/Compat.lua      跨端能力（唯一允许写 flavor 差异的地方）
Core/Engine.lua      冷却/光环/资源/目标读取（帧内缓存）
Core/Executor.lua    求值 + 推荐快照 + 安全按钮载荷（施法禁区）
Core/HudData.lua     只读数据层：场景快照 / 推荐快照 / 能力探测        ← 新增
UI/HudManager.lua    调度层：模块注册 / P0–P3 / 密度 / 场景 / 临时提示 / 账本  ← 新增
UI/UI.lua            信息带 3 槽、角标与菜单、渐隐、设置页、斜杠命令
```

---

## 2. 四端 API 差异（HUD 实际依赖的接口）

| HUD 用到的数据 | 取法 | 四端差异与风险 | 结论 |
| --- | --- | --- | --- |
| 战斗状态 | `InCombatLockdown()` / `UnitAffectingCombat("player")` | 四端均为原生全局；`InCombatLockdown` 只在"锁定中"返回 true，故两者取或 | 已实现（可靠） |
| 有效目标 | `UnitExists` / `UnitCanAttack` / `UnitIsDeadOrGhost`（缺失回落 `UnitIsDead`）/ `UnitGUID` | 原生全局，四端一致；`UnitIsDeadOrGhost` 老端可能缺失 → 已做回落 | 已实现（可靠） |
| 队伍规模 | `GetNumGroupMembers`，缺失/为 0 时 `GetNumPartyMembers + 1` | 各端实现细节（是否含自己）未在实机逐一验证 → 只用于"独狼/小队/团队"三分类，不做战术推断 | 已实现（分类口径保守） |
| 单/多目标 | `Engine.getAOECount(9.9)`（nameplate 计数 + `Compat.CheckInteractDistance` 距离档位，含 `targetMode`/`disableAOE` 口径） | 依赖 nameplate 可见性与交互距离近似；服务器裁剪 nameplate 或自定义距离会导致计数偏低；该端无 `CheckInteractDistance` 时返回"不在范围" | 已实现（与 APL 同源；标注为"近似"） |
| 移动 | `Engine.isMoving()`（内部优先 `GetUnitSpeed`） | 个别端无 `GetUnitSpeed` → 返回 false；HUD 侧把"取不到"记为 `moving=nil`（未知）而非 false | 已实现（可用性按端） |
| 危险 | `Engine.targetHpPct("player")` | `UnitHealth/UnitHealthMax` 原生全局，四端一致 | 已实现（仅自身生命，见 §6） |
| 首领战 | `Engine.inEncounter()` | 引擎已有判定（`IsEncounterInProgress` 等），HUD 只读 | 已实现（仅用于统计/后续） |
| 施法/引导 | `Compat.CastInfo` / `Compat.ChannelInfo` | 版本差异（起始/结束时间字段位置）只在 Compat 处理 | 沿用既有实现 |

> 说明：`compat_smoke.lua` 的四档桩只能证明"代码在四套 API 形态下不报错"，**不能替代实机**。
> 上表"可靠"指"接口在本仓库既有兼容层里已被统一"，不代表已在四个客户端逐一实测。

---

## 3. 现有 HUD 的 Frame / 事件 / 更新机制

### 3.1 Frame（创建一次，复用；不随推荐重建）

| 元素 | 数量 | 备注 |
| --- | --- | --- |
| `HuaGuDuoPanel` | 1 | 信息带主面板（含点击热区，EnableMouse 常开） |
| 信息带槽位 | 3 | 每个 1 张图标贴图；中心=当前推荐，左=已释放，右=后继 |
| `HuaGuDuoCooldown` | 1 | GCD 转圈，锚中心槽 |
| 施法条 | 3 | 轨道 + 填充 + 剩余秒数文字 |
| 资源带 | 12 | 6 符文灯（DK）+ 5 连击星（盗贼/德鲁伊）+ 1 轨道 |
| 待机文字 | 1 | "待机"/"无残血目标" |
| 角标 | 7 | 底 + 朝内箭头 4 段 + 模式字符 + 菜单（5 项）+ 全屏 catcher |
| 调度层文本区 | 2 | 辅助信息（P2）与临时提示（P0/P3），贴信息带上方 |
| 安全点击按钮 | 1 | `HuaGuDuoCastButton`，由 Executor 创建（本次未动） |

### 3.2 事件

| 事件 | 归属 | 用途 |
| --- | --- | --- |
| `PLAYER_REGEN_DISABLED/ENABLED` | `Core/HudData.lua` + 角标帧 | 战斗态即时提交、角标禁用鼠标 |
| `PLAYER_TARGET_CHANGED` | `Core/HudData.lua` | 目标变化（0.15s 去抖） |
| `GROUP_ROSTER_UPDATE` | `Core/HudData.lua` | 队伍规模（0.30s 去抖） |
| `PLAYER_ENTERING_WORLD` / `PLAYER_DEAD` / `PLAYER_ALIVE` | `Core/HudData.lua` | 进出世界/生死，清动态量 |
| `ADDON_LOADED` / `VARIABLES_LOADED` / `PLAYER_LOGIN` | `UI/UI.lua` | 存档回绑、迁移、syncUI |

### 3.3 更新频率

| 驱动 | 周期 | 何时运行 |
| --- | --- | --- |
| `UI` 主 updater | 每帧（内部 0.05s 节流 `updateDisplay`） | 插件启用时；渐隐/角标插值逐帧 |
| 资源/施法 ticker | 0.08s | 仅信息带可见时（`OnShow/OnHide` 挂起） |
| 调度层场景采样 | 0.5s | **仅"战斗中 + 信息带可见"**，其余时刻自停 |
| 临时提示到期检查 | 仅存在临时提示时 | 队列清空立即停 |
| 目标/队伍去抖帧 | 一次性 | 事件后 0.15/0.30s 自行停止 |

> 本次没有新增"每帧 OnUpdate"，也没有全量技能扫描；`HudManager.refresh` 在签名未变时直接返回。

---

## 4. APL 输出结构与可复用接口（HUD 只读消费）

| 接口 | 形态 | HUD 用途 |
| --- | --- | --- |
| `Executor.getLastSpell()` | `spellID, macro`（读条期优先 `_displayPos`） | 当前推荐 |
| `Executor.getRecommendationChain(maxN)` | `{ {id, icon, name}, ... }`，首项=当前 | 右槽"将释放" |
| `Executor.getNextSpell()` | 单个后继 | 未直接使用（链式已覆盖） |
| `Executor.lastIcon` / `lastMacro` / `lastItemSlot` | 标量 | 图标、待机判定、物品行冷却 |
| `HuaGuDuo.APL.ActionList` | 行表（`[1]`=spellID，`[3]`=宏/名称） | 仅 `Executor`/UI 既有逻辑读；调度层不直接解析 |
| `Engine.getAOECount / isMoving / targetHpPct / inEncounter` | 标量 | 场景识别（多目标/移动/危险/首领战） |
| `UI.hudBand`（§8.1 既有） | `current()/slotAlpha(i)/historyCount()/chainCount()` | 调度层只读"已释放/后继"计数 |

结论：HUD **没有**重复计算 APL、**没有**调用 APL 回调、**没有**新增职业判断；所有展示内容都来自上述快照。

---

## 5. 阶段1/阶段3 落地清单（逐项"已实现 / 不可靠未做 / 原因"）

| 规范要求 | 状态 | 实现位置 / 原因 |
| --- | --- | --- |
| 统一调度层（模块注册、排序、限额、生命周期） | 已实现 | `UI/HudManager.lua`；5 个模块（信息带/资源/施法条/辅助/临时） |
| 只读数据接口（快照/查询/缓存） | 已实现 | `Core/HudData.lua`；`sceneRef`、`recommend()`、`capabilities()` |
| 元素创建一次、复用、不重建 | 已实现 | 槽位/文本区在首帧创建后恒定；冒烟断言 `Frame` 数不随刷新/密度增长 |
| 事件驱动 + 低频、可停止的轮询 | 已实现 | 事件即时/去抖；0.5s 采样仅战斗中运行，隐藏/脱战自停 |
| 隐藏元素不继续做无用更新 | 已实现 | 暂停态全部 `Hide` 且不跑 `cond/Refresh`；资源带/施法条关闭即不读 `CastInfo`/连击点 |
| 场景：战斗/非战斗 | 已实现 | `PLAYER_REGEN_*` + `InCombatLockdown`；战斗中信息带锁定可见 |
| 场景：有效目标/无有效目标 | 已实现 | 无有效目标→目标依赖模块（连击点、P2 状态）隐藏；不显示过期目标信息 |
| 场景：队伍规模 | 已实现 | `GetNumGroupMembers`（独狼/小队/团队），仅用于 P2 文案与后续布局 |
| 场景：单/多目标 | 已实现（近似） | `Engine.getAOECount`；受 nameplate 可见性影响，**不承诺精确计数** |
| 场景：移动 | 已实现（按端可用） | `Engine.isMoving`；取不到记"未知"，不当作静止 |
| 场景：危险 | 已实现（仅生命） | 自身 <35% 进 / ≥45% 出；不做机制预测 |
| 场景变化去抖/滞回 | 已实现 | 目标 0.15s / 队伍 0.30s 去抖；多目标 3 进 2 出、危险 35/45 滞回 |
| 脱战/换目标清理旧信息 | 已实现 | 场景回调清空"已释放/后继"并作废上一拍显示缓存（避免把旧技能推进历史槽） |
| P0 紧急 / P1 核心 / P2 次要 / P3 辅助 | 已实现 | P0=临时提示（血量偏低/目标死亡）；P1=信息带+资源+施法条；P2=一行关键状态；P3=诊断摘要（仅辅助密度，3s 消退） |
| P3 不进战斗 HUD（默认关闭） | 已实现 | 默认极简密度不含 P2/P3；不存在常驻 P3 模块 |
| 临时提示"随信息带出现、自动消退、不新增常驻面板" | 已实现 | 同一文本区复用；同时最多 2 条；最后 0.3s 淡出 |
| 三种密度预设（极简/标准/辅助） | 已实现 | `hudDensity`；限额 3/4/5；密度只改显示组合 |
| 自动适配开关 | 已实现 | `hudAutoAdapt`（默认 true）；关闭后仍保留"不显示过期信息"硬规则 |
| 性能账本 + 可读口 | 已实现 | `HudManager.stats` + `/hgd hudstats`（刷新/应用/跳过/布局/采样/错误/活跃模块/Frame/限额/接口） |
| 错误模块隔离 | 已实现 | 每个模块回调 `pcall`；报错只计数+节流打印，HUD 与推荐继续 |
| 配置读写（密度/自动适配） | 已实现 | `applyDefaults` / 设置页 / 恢复默认 / 导出 / 导入白名单 / `syncUI` |
| 视角/缩放/拖动/锁定（§10 阶段1 余项） | 已实现（沿用既有） | 主面板拖动 + 角标四角吸附；`db.scale` 重排；`db.lockPos` 锁定 |
| 职责模板（阶段2） | **未实现（只评估）** | 用户边界：不实现大改。现有 HUD 不含治疗/坦克/远程/近战差异化信息组合 |
| 完整配置档案导入导出（阶段4） | **未实现（只评估）** | 用户边界：只接现有标量导出/导入，档案系统未扩展 |
| 技能解释 / 循环说明文本（P3 原文） | **不可靠未做** | 引擎/APL 不输出"为什么推荐这个技能"的结构化原因；P3 改为"诊断摘要"（推荐/已释放/后继计数），不含编造的解释 |
| 治疗紧急目标 / 谁需要治疗 | **不可靠未做** | 需要职业级治疗判定与团队框体；规范要求区分"数据可确认/推断"，当前无可靠来源，宁可不做 |
| 坦克仇恨 / 换坦 / 首领技能预测 | **不可靠未做** | 四端均无封装的仇恨读数，机制预测无可靠数据源；规范明确不得作为通用能力承诺 |
| 精确距离（码）/ 背后位置 / 目标机制 | **不可靠未做** | 无精确距离 API；`CheckInteractDistance` 只是交互档位近似，仅用于推荐内部，不进 HUD |
| 危险机制预警（可驱散/易伤等） | **不可靠未做** | `Engine.hasDispellableDebuff` 需要各职业传入可驱散类型表——属职业判断，HUD 不复制 |
| PVE/PVP 配置档案 | **未实现（只评估）** | 依赖阶段4 的档案系统 |

---

## 6. 各职责数据可靠性（按规范 §5 逐项）

| 职责 | 规范重点关注 | 结论 |
| --- | --- | --- |
| 治疗 | 治疗决策、团队生命、驱散、法力 | 自身/目标生命百分比可读（`UnitHealth`）；**"该治疗谁"无可靠来源**→ 只显示引擎推荐；驱散提示需职业类型表→ 未做；法力百分比可读（`Engine.manaPct`）但未进 HUD（避免变成资源条） |
| 坦克 | 自身生命、仇恨、防御技能、目标危险 | 自身生命→P0 临时提示（可靠）；仇恨/换坦→**不可靠未做**；可用防御技能=APL 推荐本身（不重复展示） |
| 远程 DPS | 推荐、资源、BUFF/DEBUFF、移动 | 推荐（P1）+ 职业资源（P1）+ 移动（P2，按端可用）；关键 BUFF/DEBUFF 未进 HUD（需职业判断） |
| 近战 DPS | 推荐、连击/符文、目标状态、距离 | 连击点/符文（P1，无目标时连击点隐藏）；距离=交互档位近似，**不进 HUD** |

---

## 7. 配置兼容

| 项 | 结论 |
| --- | --- |
| 新增 `hudDensity` | 默认 `minimal`；非法值回落 `minimal`；旧档缺键自动补默认（幂等） |
| 新增 `hudAutoAdapt` | 默认 `true`；显式 `false` 保留（不被默认值重置） |
| 旧设置 | `hudFade` / `hideHud` / `hudSideScale` / `tts*` / `hudCorner` 语义不变；`showName`/`showBorder`/`alpha`/`hud` 残键继续在 `applyDefaults` 清理 |
| 导出/导入 | 标量白名单新增 `hudDensity`、`hudAutoAdapt`；导入后立即 `applyBrandScale` + `applyHudVisibility` + 调度层 `refresh(true)` |
| 恢复默认 | 密度回 `minimal`、自动适配回 `true`，控件同步刷新 |
| 版本 | 仍为 `5.0.0`（旧存档无迁移断层） |
| 隐藏/关闭 HUD | 只影响显示：推荐计算、按键施法、模式切换、朗读全部继续（冒烟断言） |

---

## 8. 已知风险与后续

1. **多目标计数是近似值**：依赖 nameplate 可见性与交互距离档位。HUD 只在 P2 文案里显示"多目标 N"，不据此改推荐；若实机发现噪声大，可把该文案从标准密度移除。
2. **`GetUnitSpeed` 按端可用性未逐一实机验证**：不可用时"移动"显示为未知，不影响推荐。
3. **战斗/目标切换的去抖是"提交延迟"而非"平滑动画"**：0.15s 内连续切目标只提交最后一次，避免 HUD 抖动；实机若感觉目标信息晚 0.15s，可下调到 0.10s（常量在 `Core/HudData.lua` 顶部）。
4. **临时提示只做了两条内置规则**（血量偏低/目标死亡）：数据可靠优先，未加入职业级紧急提示；后续接入须先确认数据来源，不接受推断。
5. **阶段2/阶段4 未做**：职责模板与完整档案系统仍为空白，本报告只给结论，不给半成品。
6. **门禁口径**：`ui_smoke` 的桩能挡住 nil 调用/字段错位/状态机错，但挡不住像素级视觉问题；HUD 实际观感仍需四端实机确认。
