# M6 治疗一键驱散（dispel）设计说明

| 项目 | 内容 |
| --- | --- |
| 分支 | `m6/dispel`（自 `d445091` 起） |
| 实现文件 | [Core/Dispel.lua](../../Core/Dispel.lua)、[Core/Compat.lua](../../Core/Compat.lua)（§4b 法术矩阵 + `UnitVisible`） |
| 接线点 | [Core/Executor.lua](../../Core/Executor.lua) `updateRecommend` 的决策层钩子（APLEditor/Mechanism 同位置） |
| 设置/面板 | [UI/UI.lua](../../UI/UI.lua) `dispelEnabled`（默认 false） |
| 契约 | [contracts/engine_api.md](../../contracts/engine_api.md) §8 |
| 默认状态 | 关闭。关闭时不注入、不接管推荐、不改按键与 HUD |

## 1. 需求边界与实现结论（先给结论）

用户要求"从只提示扩展到代施法"，但同时要求先验证 3.3.5（38002）安全模板能否在战斗中动态换目标 + 换法术。
验证结论如下（依据为本仓库已验证的释放层实现 + 四端 API 事实，不是猜测）：

| 能力 | 3.3.5/四端是否可行 | 本模块采用的方式 |
| --- | --- | --- |
| 战斗中动态换**法术** | 可行 | 沿既有 `bindMsgr` GAP 扫掠 + `HEADER:Run(bindAction)`：硬件按下时由受信任片段把 `CastBtn` 的 `type/spell`（或 `type/macrotext`）写成当前动作行。这是本仓库 4.4 起在真机验证过的唯一写按钮路径（Executor 顶部禁区第 5 条） |
| 战斗中动态换**目标** | 可行，但不是 `SetAttribute("unit", ...)` | 目标写属性属受保护帧改动，本模块**不碰**。改为：每个（驱散法术 × 单位）预生成一行 `"/cast [@partyN,help,nodead] 技能名"`，目标由客户端在施放瞬间按宏条件解析。与治疗 APL 已有的"单位宏"完全同范式（`APL/HGD_HealerCore.lua`） |
| 是否需要降级为"鼠标指向/当前目标" | 不需要 | 全自动一键可由"宏行换目标 + 受信任片段换法术"实现，因此没有采用降级方案 |

因此本模块**没有**使用任何不安全直调：`CastSpellByName` / `CastSpellByID` / `RunMacro` / `UseAction`
在 `Core/Dispel.lua` 内 **0 处**（纪律检查 `tools/check_flavor_discipline.js` 可直接复核，本模块不在任何白名单里）。

> 关于"只推荐不代打"红线（engine_api §7.1 R4）：本模块仍然只在玩家硬件按键时施放，
> 不自动按键、不自动移动、不自动选敌对目标；它改变的是"下一个推荐动作及其目标单位"。
> 这一扩展是用户显式要求的（开关默认关闭、需手动打开），契约 §8 已同步登记。

## 2. 四端 × 专精 驱散法术矩阵

来源：各端 APL 数据里已实机校准的驱散技能（`APL/<flavor>/APL_*.lua`），
外加同专精的候选驱散法术（运行时用"名字 + 已学"双门过滤，本端没有就跳过）。
矩阵落在 [Core/Compat.lua](../../Core/Compat.lua) `DISPEL_MATRIX`，`types` 与客户端 `dispelType` 同字面量。

| 端（Interface） | 专精 | 法术（ID） | 可驱散类型 |
| --- | --- | --- | --- |
| 泰坦 38002 | 戒律牧 / 神圣牧 | 驱散魔法（527） | 魔法 |
| | | 祛病术（552） | 疾病 |
| | 神圣骑 | 清洁术（4987） | 魔法 + 疾病 + 中毒 |
| | 恢复萨 | 净化灵魂（51886） | 诅咒 + 疾病 + 中毒 |
| | 恢复德 | 解除诅咒（2782） | 诅咒 |
| | | 消除中毒（2893） | 中毒 |
| 熊猫人 50504 | 戒律牧 / 神圣牧 | 驱散魔法（528） | 魔法 |
| | | 祛病术（552） | 疾病 |
| | 神圣骑 | 清洁术（4987） | 魔法 + 疾病 + 中毒 |
| | 恢复萨 | 净化灵魂（77130） | 诅咒 + 疾病 + 中毒 |
| | 恢复德 | 解除诅咒（2782） | 诅咒 + 中毒（MoP 合并到同一法术） |
| | 织雾武僧 | 解毒（Detox，115450） | 中毒 + 疾病 + 魔法 |
| 燃烧远征 20506 | 戒律牧 / 神圣牧 | 驱散魔法（527） | 魔法 |
| | | 祛病术（552） | 疾病 |
| | 神圣骑 | 清洁术（4987） | 魔法 + 疾病 + 中毒 |
| | 恢复萨 | 消毒术（526） | 中毒 |
| | | 祛病术（2870） | 疾病 |
| | 恢复德 | 解除诅咒（2782） | 诅咒 |
| | | 驱毒术（8946） | 中毒 |
| 经典旧世 11509 | —— | 空矩阵 | —— |

**经典旧世为什么是空矩阵（如实记录，不是遗漏）**：本仓库 `APL/vanilla/` 只有 20 个 DPS 专精 APL，
没有戒律/神圣牧、神圣骑、恢复萨、恢复德的可挂载 APL，驱散动作没有任何推荐链路可插入。
模块在该端 `DispelSpells` 返回 `nil` → `Install` 直接拒绝，`/hgd dispel` 会打印"无(本端未登记/未学会)"。
若要支持，需先补 vanilla 四个治疗专精的 APL（属另一个任务，不在本轮范围）。

多类型法术（清洁术/净化灵魂/解毒）用一条 `types` 表覆盖多个可驱散类型；
同一单位身上有多类型 debuff 时，只要求"任一类型命中"即可推荐，符合"每次按键处理一个目标"的语义。

## 3. 目标优先级与去重规则

### 3.1 优先级

| 场景 | 顺序 |
| --- | --- |
| 角色 API 可靠（`UnitGroupRolesAssigned` 对本队伍给出 `TANK/HEALER/DAMAGER`） | 坦克 → 治疗（含自己） → 其他 |
| 角色 API 不可靠（接口缺失，或全返回 `NONE`——非随机队伍里很常见） | 自己 → 友方当前目标（`target`） → 焦点（`focus`） → `party1..4` / `raid1..40` 顺序 |

补充规则：

- 兜底顺序是**明确可复现**的：同一局面每次求值结论相同（稳定插入排序 + 固定单位表）。
- 同一角色按 `UnitGUID` 去重：`target` 与 `party1` 指向同一个人时只保留优先级更高的那条。
- 只有通过 §5 全部安全检查的目标才会被选中；没有候选时 `Override` 返回 `nil`（推荐完全交还 APL）。

### 3.2 "一次一个目标"与去重

1. 每次求值只选**一个**目标，动作行按（法术, 单位）定位（`spellID:unit` → rowID）。
2. 施放确认后才记账：执行器在施放事件里写 `_justCastID/_justCastAt`，模块比对"这个名字是否本专精登记的驱散法术"，
   命中才把该目标记进 `processed[key]`，避免把玩家手动放的其它技能误当驱散成功。
3. 已处理目标在 `Dispel.DEDUPE = 1.5s` 内不再被选中；连续按键自然推进到下一个目标。
4. 清理时机：脱战（`PLAYER_REGEN_ENABLED`）、进战（`PLAYER_REGEN_DISABLED`）、换目标（`PLAYER_TARGET_CHANGED`）、
   目标死亡（`UNIT_DIED`）、`Dispel.Sync()` 之后。清理同时丢弃选目标缓存。

### 3.3 缓存（性能）

单次选目标要扫全队光环（每人最多 40 条），每帧全扫会成为新热点。因此：

- 选目标结果缓存 `Dispel.CACHE_TTL = 0.15s`；
- `UNIT_AURA`、施放确认、队列清理都会立刻让缓存失效（不牺牲时效）；
- 隐藏/无候选时 `Override` 只做一次表查找就返回 `nil`。

## 4. 施法方案（安全按钮链路）

```
玩家按下 F8（硬件点击）
   └─ 执行器 GAP 扫掠选中当前推荐位置 → HEADER:Run(bindAction)（受信任片段）
        └─ CastBtn:SetAttribute("type","macro") + ("macrotext","/cast [@party1,help,nodead] 清洁术")
             └─ 客户端解析 @party1 并把清洁术放给该队友
```

- 行注入：`Dispel.Install(apl)` 在 `APL.ActionList` **末尾**追加 `法术数 × 47` 行（单位表：player/target/focus + party1..4 + raid1..40），
  不改任何既有行的位置与内容；回收时精确截断这一段。
- 注入/回收必须紧跟 `Executor.reinject()`：否则安全片段里的 `ActionList` 与 Lua 侧行数不一致（"推荐了但按不出"）。
- 战斗中绝不注入：`Install` 检测 `InCombatLockdown()` 直接拒绝并置 `_deferred`，`Override` 在 `_deferred` 期间返回 `nil`；
  脱战事件里 `Sync()` 补做并重注入。
- 行 ID 段：`8900000+`。执行器对 `id >= 8000000` 的合成行走"宏行只看行文本"的宽松判定，
  与既有治疗单位宏（`8380000+`）同档；不与 APL 数据行（< 8000000）冲突。

## 5. GCD / 距离 / 视线 / 目标检查

| 检查项 | 做法 | 说明 |
| --- | --- | --- |
| GCD / 技能冷却 / 充能 | 选中前的 `Compat.SpellInRange`/宏可施放检查 + 执行器 `rowCastable`（宏内首技能按名查 CD，与 GCD 比较） | 双击/连点在 GCD 内不会重复投递 |
| 施法 / 引导中 | 钩子只挂在 `updateRecommend` 的非施法分支；施法分支（读条预读）不经过本模块 | 不会抢占读条预读显示 |
| 距离 | `Compat.SpellInRange(spellID, unit) == 0` → 跳过该目标 | `nil`（该端查不到）按"不拦"处理，交给宏条件与客户端 |
| 视线 | `Compat.UnitVisible(unit) == false` → 跳过 | `UnitIsVisible` 只是近似（受遮挡/地形仍可能失败），见 §6 |
| 目标有效/存活/可协助 | `UnitExists` + 非 `UnitIsDeadOrGhost` + `UnitIsConnected` + `UnitCanAssist("player", unit)` | 死亡/断线/敌对目标一律不选 |
| 法术已知/可用 | 矩阵双门（`Compat.SpellName` 非空 + `Compat.SpellIsKnown`） | 本端没有该法术/没学会 → 不生成行、不推荐 |
| 移动中读条 | 驱散全部为瞬发法术；`rowCastable` 仍会拦"需要站定"的行 | 不影响位移判定 |
| 失败点击 | 只有 `rowCastable` 通过才接管推荐；否则保留 APL 原推荐 | 宁可不提示，也不做按不出的推荐 |

## 6. taint 风险与已知限制（如实记录）

| 项 | 结论 |
| --- | --- |
| 受保护帧写属性 | 0 处。目标走宏条件、法术走既有受信任片段；`Core/Dispel.lua` 内没有任何 `SetAttribute` |
| 不安全直调 | 0 处（`CastSpellByName/CastSpellByID/RunMacro/UseAction`） |
| 战斗中注入 | 明确拒绝；注入/回收全部脱战完成，并伴随执行器重注入 |
| 视线 | 客户端没有"施放前可查询"的视线 API；`UnitIsVisible` 属近似。遮挡失败会以施放失败回执体现，本模块**不重试**（避免刷失败点击） |
| 角色 API 可靠性 | 非随机队伍里 `UnitGroupRolesAssigned` 常见返回 `NONE` → 走 §3.1 兜底顺序；这一点在文档与 `/hgd dispel` 输出里都可复现 |
| 距离查询精度 | 依赖 `IsSpellInRange`（按 ID，查不到再按名字）；个别端对部分法术返回 `nil` → 按"不拦"处理，最坏情况是选中了超距目标后由宏条件拦下 |
| 已有 APL 自带驱散 | 泰坦/熊猫人治疗 APL 由 `HGD_HealerCore` 生成，`autoDispel` 默认开启；TBC 各治疗 APL 自己也有驱散段。本模块是**独立开关**的更高优先级层，关闭时这些既有行为完全不变 |
| 群驱 | 只做单体驱散；群体驱散（群体驱散/净化）不在本轮范围 |

## 7. 与 APL 的关系

- 只在"治疗专精 + `dispelEnabled = true`"时插入高优先级动作；不修改任何 `APL_*.lua` 数据文件。
- 不覆盖用户自定义 APL：开关关闭时 `Override` 首行 `Enabled()` 即返回 `nil`，用户导入的 APL 行为完全不变。
- 关闭时逐拍 diff = 0 是结构性保证：不注入行 → `ActionList` 长度/内容不变 → `Executor` 的 ID→位置映射、
  `BuildCount`、GAP 扫掠、推荐全部与改动前一致。
- 开关切换需要"脱战 + 一次重注入"：面板切换在脱战即时生效；战斗中切换会推迟到脱战（`/hgd dispel` 会显示"注入被推迟"）。

## 8. 测试项

### 8.1 已离线覆盖（`tools/ui_smoke.lua` §9，四端 TOC 各跑一遍）

| 断言 | 结果 |
| --- | --- |
| `dispelEnabled` 默认 false；`applyDefaults` 补默认且保留显式 true | 通过 |
| 关闭时：`Override` 返回 nil、`Install` 拒绝、`ActionList` 行数不变 | 通过 |
| 开启但非治疗专精：不注入、`Override` 仍 nil | 通过 |
| 治疗专精 + 开启：注入 `单位数(47)` 行，全部是 `8900000+` 的 `/cast [@unit,help,nodead]` 宏行，原行位置不变 | 通过 |
| 矩阵/法术表：泰坦神圣骑=清洁术；vanilla 端矩阵为空 | 通过 |
| 优先级：角色可靠 → 坦克 > 治疗 > 自己 > 其他；角色不可靠 → 自己 > 目标 > party 顺序 | 通过 |
| 射程 / 可见性 / 存在性：不满足则不选该目标 | 通过 |
| 去重：施放确认后同目标 1.5s 内不再选，改选下一个 | 通过 |
| 清理：换目标 / 脱战清空记账 | 通过 |
| 关闭后回收注入行、`ActionList` 回到注入前行数 | 通过 |
| 设置全链路：面板勾选写入、导出串含 `dispelEnabled`、`/hgd dispel` 可读 | 通过（2026-12-30 P0-04 起导入串不再接受 `dispelEnabled`，只能设置页手动开启） |

### 8.2 需要真机/队友的测试项（离线无法覆盖，交付运维排期）

| 编号 | 场景 | 期望 |
| --- | --- | --- |
| T1 | 泰坦端神圣骑，队伍 5 人，队友中魔法/疾病/中毒 debuff | 按下 F8 只对优先级最高者施放清洁术，一次一个；连续按依次推进 |
| T2 | 同 T1，坦克与治疗同时带 debuff | 先坦克，再治疗，最后其他 |
| T3 | 非随机队伍（角色返回 `NONE`） | 按兜底顺序：自己 → 队友顺序 |
| T4 | 驱散目标超距 / 卡视野 | 不推荐该目标（不出现"亮了按不出"）；走出遮挡后恢复 |
| T5 | 战斗中切开关 | 战斗中不生效、不报"界面行为失效"；脱战后自动生效 |
| T6 | 关闭开关 | 推荐、按键、HUD、朗读与改动前逐拍一致（含泰坦/熊猫人自带的 `autoDispel` 行为） |
| T7 | 群驱/多人同时中毒 | 每次只处理一个目标，1.5s 内不重复同一人 |
| T8 | 换专精（治疗→DPS） | 注入行被回收，推荐回到原 APL |
| T9 | 战斗中 Zoom/掉帧 | 无 `ADDON_ACTION_BLOCKED`，无 `Call failed` |

### 8.3 离线无法覆盖的原因

- 安全按钮的真实拦截只发生在客户端的受保护环境里，离线只能验证"调用路径与代码事实"，不能验证客户端是否拦截。
- 视线、遮挡、服务端拒绝（免疫/抵抗）只有真机回执。
- 角色 API（`UnitGroupRolesAssigned`）的真实返回值随队伍类型变化，离线只能覆盖两种分支。

## 9. 诊断

- `/hgd dispel`：开关 / 专精 / 是否治疗专精 / 本端驱散法术（名字+ID+类型）/ 动作行数 / 已记账目标数 /
  当前选择 / 是否"注入被推迟"。
- `/hgd hudstats`：HUD 调度统计（与本模块无关，但同一轮回归一并看）。

## 10. 变更文件一览

| 文件 | 变更 |
| --- | --- |
| `Core/Compat.lua` | 新增 §4b 驱散法术矩阵、`DispelSpells/DispelMatrix/UnitVisible`；`VERSION` 3 → 4 |
| `Core/Dispel.lua` | 新增模块（注入/选目标/去重/事件/诊断） |
| `Core/Executor.lua` | 决策层加 6 行钩子（`pcall` + `rowCastable` 双门，默认关闭时 nil） |
| `UI/UI.lua` | `dispelEnabled` 默认值、设置页开关、恢复默认、导出串、`syncUI`、`/hgd dispel`（导入串不接受该键，见 P0-04 安全隔离） |
| 五个 TOC | 共享段登记 `Core\Dispel.lua`（Executor 之后、HudData 之前） |
| `tools/check_toc.py` | 新增顺序不变量（Dispel 在 Executor 之后、UI 之前） |
| `tools/ui_smoke.lua` | 新增 §9 一键驱散断言（45 条） |
| `contracts/engine_api.md` | 新增 §8 驱散契约，版本 c1.0 → c1.1 |
