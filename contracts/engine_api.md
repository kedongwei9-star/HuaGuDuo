# 引擎对外接口契约（engine_api）

| 项目 | 内容 |
| --- | --- |
| 契约版本 | c1.2 |
| 状态 | 生效 |
| 适用版本 | HuaGuDuo 5.0.0+，Interface 11509/20506/38002/50504 |
| Owner | 系统架构师（@architect） |
| 实现方 | 引擎工程师（@engine） |
| 消费方 | UI 框架工程师、数据采集工程师、QA、专精开发 |
| 最后更新 | 2026-12-30 |

## 0. 范围与实现映射

本契约约束「决策引擎 → UI / 采集 / QA」的只读接口与事件通知，不约束受保护帧释放路径（见 §7）。

| 逻辑模块 | 真实实现路径 |
| --- | --- |
| 状态读取与缓存 | `Core/Engine.lua` |
| 求值、推荐快照、队列 | `Core/Executor.lua` |
| 光环索引与查询 | `Core/AuraQuery.lua` |
| APL 装载与专精切换 | `APL/APL_Loader.lua` |
| 爆发策略 | `Data/BurstPolicy.lua` |
| 首领 / 机制数据 | `Data/BossLibrary.lua`、`Data/Mechanism.lua` |
| 治疗一键驱散（动作注入 / 选目标） | `Core/Dispel.lua`、`Core/Compat.lua`（§4b 法术矩阵） |
| 对外命名空间 | `HuaGuDuo.Engine`、`HuaGuDuo.Executor`、`HuaGuDuo.APL` |

约定：

- 所有跨模块调用走 `HuaGuDuo.*` 命名空间，禁止新增裸全局。
- 引擎内部字段（下划线开头，如 `_lastEvalSpell`、`_justCastID`）不属于稳定契约，UI 不得直接读写。
- 新增对外接口必须先改本契约，再实现。

## 1. 获取当前推荐技能

### 1.1 `Executor.getNextSpell()`

```lua
local spellID, icon = Executor.getNextSpell()
```

- 语义：以当前推荐为基准，屏蔽该行后重新求值，返回「下一个该按的技能」。
- 实现路径：[Core/Executor.lua](../Core/Executor.lua) `getNextSpell`。
- 返回 `nil` 表示无后继或 APL 未就绪，调用方不得视为错误。

| 返回值 | 类型 | 说明 |
| --- | --- | --- |
| spellID | number \| nil | 真实法术 ID（已经过 `Engine.resolveID` 归一） |
| icon | string \| nil | 图标路径，取不到时回退 ActionList 行图标 |

约束：

- 只读，不写决策状态；内部会重算一次，调用方必须节流（建议 ≥ 0.5s）。
- 不得在事件回调里逐帧调用。

### 1.2 `Executor.getRecommendationChain(maxN)`

```lua
local chain = Executor.getRecommendationChain(3)
-- chain = { { id = 116, icon = "...", name = "寒冰箭" }, ... }
```

- 语义：从当前推荐开始的连续推荐链，逐项累积屏蔽后重新求值，与 `getNextSpell` 同源。
- `maxN` 会被钳制到 1..6；无数据返回空表。
- 代价高于单项接口，调用方必须自行节流（建议 ≥ 0.5s），HUD 队列轨即以此为准。

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| id | number | 法术 ID；宏行为负 ID 或虚拟 ID |
| icon | string | 图标路径 |
| name | string | 技能名；宏行取首个 `/cast` 后的技能名 |

### 1.3 推荐快照字段（只读）

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `Executor.lastSpellID` | number | 当前展示技能 ID，0 表示无 |
| `Executor.lastIcon` | string \| nil | 当前图标路径 |
| `Executor.lastMacro` | string \| nil | 当前宏体，非宏行为空 |
| `Executor.lastItemSlot` | number \| nil | 当前推荐为物品时的装备槽 |
| `Executor.enabled` | boolean | 引擎是否完成初始化 |

快照在每次求值结束时整体更新；UI 必须整组读取，不得跨帧拼装。

### 1.4 求值入口（内部）

`updateRecommend(force)` 为 Executor 内部函数，不对外暴露。它的触发条件由 §4 定义。`force = true` 表示跳过节流立即求值。

## 2. 战斗状态读取

所有接口位于 `HuaGuDuo.Engine`，路径 [Core/Engine.lua](../Core/Engine.lua)。

### 2.1 冷却与公共 CD

| 接口 | 返回 | 约定 |
| --- | --- | --- |
| `Engine.getSpellCD(spellID)` | number，剩余秒，0 表示可用 | 负值/未知 ID 一律返回 0；帧内缓存 |
| `Engine.getGCD()` | number，剩余秒 | 客户端 GCD 不可靠时按 `lastGCDStart` 推算 |
| `Engine.getGCDLock()` | number | 推荐切换的最小锁定余量 |
| `Engine.getEffectiveGCD(specKey)` | number | 按专精攻速/急速修正后的 GCD |
| `Engine.getSpellQueueWindow()` | number，秒 | 施法队列窗口，默认 0.4 |
| `Engine.getCastTime(id)` | number，秒 | 读条时间；瞬发返回 0 |
| `Engine.getItemCD(itemID)` | number，秒 | 物品冷却 |
| `Engine.isOffGCD(id)` | boolean | 是否脱离 GCD |
| `Engine.getReadyIn(id)` | number | 距离可用还需秒数 |

### 2.2 光环

| 接口 | 返回 | 约定 |
| --- | --- | --- |
| `Engine.getBuff(unit, auraID, filter)` | `remain, stacks` | `unit` 默认 `"player"`；`filter` 默认 `HELPFUL` |
| `Engine.getDebuff(unit, auraID, filter)` | `remain, stacks` | 默认 `HARMFUL` |
| `Engine.hasDispellableDebuff(unit, types)` | boolean | `types` 为 debuff 类型串 |

- 返回的 `remain` 为剩余秒；永久光环返回 `999` 量级哨兵值。
- 缓存只在同一 `Engine.getCacheEpoch()` 内有效；跨帧必须等事件 `invalidate`。

### 2.3 资源与目标

| 接口 | 返回 | 约定 |
| --- | --- | --- |
| `Engine.targetHpPct(unit)` | number 0–100，1 位小数 | 无目标返回 100 |
| `Engine.manaPct(powerType)` | number 0–100 | `powerType` 默认 0（法力） |
| `Engine.powerRegen(powerType)` | number / 秒 | 估算回复 |
| `Engine.predictedPowerPct(powerType, sec)` | number | 预测值 |
| `Engine.getRange(unit)` | 10 / 11 / 28 / 30 / 999 | 档位近似值，999 表示无目标/超距 |
| `Engine.isMoving()` | boolean | 是否移动中 |
| `Engine.getTargetDeadTime(hpPct)` | number，秒 | 目标预计死亡时间估算 |

### 2.4 战斗 / 专精 / 属性

| 接口 | 返回 | 约定 |
| --- | --- | --- |
| `Engine.inEncounter()` | boolean | 客户端缺 API 时返回 false，禁止注入 `_G` 兜底 |
| `Engine.inBossFight()` | boolean | 首领战 |
| `Engine.isHealerSpec(specKey)` | boolean | `specKey` 形如 `PRIEST:HOLY` |
| `Engine.getHastePercent()` | number | 急速百分比 |
| `Engine.getCritPercent()` | number | 暴击百分比 |
| `Engine.getSpellPower()` / `getAttackPower()` | number | 法强 / 攻强 |
| `Engine.getMainhandSpeed()` | number | 主手攻速 |
| `Engine.getGearScore()` | number | 装备评分，用于自适应阈值 |
| `Engine.resolveID(id)` | number | 等级/别名归一为当前客户端 ID |
| `Engine.resolveIDByName(name)` | number \| nil | 按名解析 |
| `Engine.isKnownSpell(id)` / `Engine.isAnyKnown(idList)` | boolean | 是否已学 |
| `Engine.canUse(id, APL)` | boolean | 当前可施放判定（含目标/资源/姿势） |

### 2.5 缓存语义（强制）

- `Engine.beginFrame()` 自增 `cacheEpoch`，每次 `updateRecommend` 只调用一次。
- 同一帧内重复读取同一 key 必须命中缓存，禁止重复扫光环。
- `Engine.invalidate(kind, key)` 由事件驱动；UI 不得主动调用。
- 缓存清理只在脱战进行，战斗中禁止重建大表。

## 3. 事件回调契约

| 事件 | 注册方式 | 语义 | 契约要求 |
| --- | --- | --- | --- |
| `UNIT_AURA` | `RegisterUnitEvent`，仅 `player/target/targettarget` | 光环内容变化 | 回调内只 `invalidate("buff", unit)`，禁止重算 |
| `SPELL_UPDATE_COOLDOWN` | 全局 | 冷却变化 | 只 `invalidate("cd")` |
| `PLAYER_TARGET_CHANGED` | 全局 | 换目标 | 同时失效 buff 与 cd |
| `UNIT_MANA`（player） | `RegisterUnitEvent` | 法力变化 | 置脏，合并到下一拍求值 |
| `UNIT_HEALTH`（target） | `RegisterUnitEvent` | 目标血量变化 | 置脏，用于斩杀/恳求判定 |
| `COMBAT_LOG_EVENT_UNFILTERED` | 全局 | 施法成功/失败 | 只做轻量配对与 `lastCastTrackers` 记录 |
| `ENCOUNTER_START` / `ENCOUNTER_END` | 全局 | 首领战边界 | 更新战斗标记，不清 APL 状态机以外的缓存 |
| `PLAYER_REGEN_DISABLED` / `ENABLED` | 全局 | 进出战斗 | 脱战才允许重建/回收，事件内只置标记 |
| `PLAYER_LOGIN` / `PLAYER_ENTERING_WORLD` / `SPELLS_CHANGED` / `PLAYER_TALENT_UPDATE` / `ACTIVE_TALENT_GROUP_CHANGED` | 全局 | 技能书/专精变化 | 重建别名索引、重挂 APL |

强制约定：

1. 新增事件订阅必须写明「注册方 / 单位过滤 / 失效的缓存 / 是否置脏」，先改本契约。
2. 回调内禁止：完整 APL 求值、遍历全量池帧、写受保护帧属性、`SetAttribute`。
3. 回调整体 `pcall` 隔离；单事件报错不得中断后续事件。
4. 禁止新增每帧全局事件监听；能用 `RegisterUnitEvent` 的不许用 `RegisterEvent`。

## 4. 推荐队列刷新时机

刷新由「脏标记 + 节流」合并，单帧最多一次完整求值。

```text
游戏事件(光环/CD/目标/资源)
        │  Engine.invalidate / 置脏
        ▼
Executor OnUpdate  ── throttleInterval / idleEvalFloor ──► updateRecommend(force)
        │
        ├─ Engine.beginFrame()        -- cacheEpoch + 1
        ├─ APL.Callback()             -- pcall，返回候选 spellID
        ├─ Engine.canUse / pickFallback / pickByScore
        ├─ 写推荐快照(lastSpellID/lastIcon/lastMacro/lastItemSlot)
        └─ 同步安全按钮载荷(受保护帧路径，见 §7)
        │
        ├─► HUD 模块宿主 0.08s 节拍读快照
        └─► 玩家硬件点击 → CLEU 成功 → postCastMask → 下一拍切换
```

| 时机 | 触发源 | 时延承诺 |
| --- | --- | --- |
| 状态变化 | 上述事件 | 下一拍内生效（≤ 1 帧 + 节流配置） |
| 节流 | `HuaGuDuoDB.throttleInterval` | 默认 0；旧存档的 0.1/0.05 会被迁移清零 |
| 空闲降频 | `HuaGuDuoDB.idleEvalFloor` | 可选，单位秒 |
| 施法结束 | CLEU | ≤ 1 帧内强制同步一次 |
| 切换专精 | `ACTIVE_TALENT_GROUP_CHANGED` | 非战斗路径重建，战斗内只更新载荷 |
| HUD 展示 | 模块宿主 | 0.08s 节拍 |
| 队列轨 | `getRecommendationChain` | 消费者自行 ≥ 0.5s |
| 显示与载荷一致性 | 点击链路 | 同一拍内，禁止「显示 A 实际放 B」 |

## 5. 调用时序（点击一次）

```text
玩家点击安全按钮
  1. chanSend: 读取当前快照 → 判定(可用/非空)
  2. 靶帧 disarm → markDeleted
  3. 受信任片段内 Run(bindAction) 写入施法属性
  4. 客户端施放 → CLEU SPELL_CAST_SUCCESS
  5. Executor 记录 lastCastTrackers / postCastMask
  6. 下一拍 updateRecommend 屏蔽已放技能，刷新推荐
  7. UI 在 0.08s 节拍内更新图标、CD、队列轨
```

失败分支：

- 第 1 步判定不通过 → 不点击，保持当前推荐，记录 `invalid_click`。
- 第 3 步受保护调用被拒 → 不重试、不回写，记录 `protected_blocked`。
- 第 4 步 500ms 内无成功 → 按「无效点击」上报，不得反复直投。

## 6. 错误与兼容约定

| 场景 | 行为 |
| --- | --- |
| APL 未挂载 / 未启用 | `getNextSpell` 返回 nil，`getRecommendationChain` 返回空表，不报错 |
| APL 回调抛错 | `pcall` 捕获，`Executor.cbErrors` 自增，走 `Engine.pickFallback` |
| 未知技能 ID | `Engine.resolveID` 归一；仍未知则跳过该行，继续下一优先级 |
| 宏行 | 按负 ID / 行图标处理，名称取首个 `/cast` 目标 |
| 客户端缺 API | 特性探测后降级，禁止向 `_G` 注入同名兜底（taint 教训） |
| nil 入参 | 所有对外读接口必须宽容（`unit` 默认 `"target"` 等） |
| 战斗内切换布局 | 允许 `Layout`，禁止创建/销毁受保护帧 |

版本规则：

- 新增字段/函数为向后兼容，记 minor 版本。
- 修改返回结构或语义为破坏性变更，必须 RFC + 架构师批准，并保留旧入口至少 2 个小版本。
- 本契约版本与 `HuaGuDuo.toc` 的 `Version` 同步发布说明。

## 7. 四条红线与禁区

### 7.1 四条红线（全仓强制）

| 编号 | 红线 | 判定方式 |
| --- | --- | --- |
| R1 | 四专精冻结 | `APL_FrostMage.lua`、`APL_BalanceDruid.lua`、`APL_RetPaladin.lua`、`APL_BMHunter.lua` 变更需 RFC + 双签 |
| R2 | 禁区注释 | [Core/Executor.lua](../Core/Executor.lua) 顶部 1–5 条禁区不得改动 |
| R3 | 性能预算 | 见 §7.2，QA 每轮回归 |
| R4 | 只推荐不代打 | 禁止自动施法、自动选目标、自动移动；施放必须由玩家硬件点击触发 |

### 7.2 性能预算

| 项目 | 预算 | 备注 |
| --- | --- | --- |
| 单次 `updateRecommend` | P95 ≤ 0.3 ms | 以 QA 在基准机上采集的基线为准；首轮基线未出前按 ≤ 0.5 ms 卡 |
| 单次引擎读接口 | ≤ 0.01 ms | 命中帧内缓存 |
| HUD 0.08s 节拍总耗时 | ≤ 0.5 ms | 全部模块合计 |
| 缓存规模 | ≤ 500 key / 类 | 超限脱战清空重建 |
| 内存增量 | ≤ 2 MB | 相对上一发布版本 |
| 新增每帧全局遍历 | 0 | 禁止 |

### 7.3 释放层禁区（引用 Executor 顶部注释，不得重写）

1. `bindMsgr` 的 A 槽 `fA:SetAttribute("spell", 6603)` 必须保留。
2. 靶帧 `disarm` 无条件执行，禁止加 `InCombatLockdown()` 守卫。
3. 严禁恢复 `directDispatch` / `directSafe` 从普通 Lua 回写受保护帧。
4. `chanSend` 只做「判定 → 靶帧 disarm → markDeleted」。
5. 写按钮唯一路径为 `bindMsgr` 的 GAP 扫掠 + `HEADER:Run(bindAction)`。

## 8. 治疗一键驱散契约（M6）

适用范围：`Core/Dispel.lua`（实现）↔ `Core/Executor.lua`（决策层钩子）↔ `UI/UI.lua`（设置页/诊断）。
设计依据见 [docs/design/m6-dispel.md](../docs/design/m6-dispel.md)。

### 8.1 总原则

- 默认关闭（`HuaGuDuoDB.dispelEnabled = false`）：不注入任何动作行、不改推荐、不改按键、不改 HUD，
  逐拍 diff 必须为 0。
- 只对治疗专精生效（`PRIEST:DISCIPLINE`、`PRIEST:HOLY`、`PALADIN:HOLY`、`SHAMAN:RESTORATION`、
  `DRUID:RESTORATION`，熊猫人端另有 `MONK:MISTWEAVER`）。
- 施放仍由玩家按键触发：模块只改变「下一个推荐动作及其目标单位」，不自动按键、不自动移动、不自动选敌对目标。
- 不修改 APL 数据文件：动作行只在内存里追加到当前 APL 的 `ActionList` 末尾，可完整回收。

### 8.2 驱散法术来源

| 接口 | 返回 | 说明 |
| --- | --- | --- |
| `Compat.DispelSpells(aplKey)` | `{ {id, types}, ... }` 或 `nil` | 本端该专精登记的驱散法术；`types` 为 `Magic/Curse/Disease/Poison` |
| `Compat.DispelMatrix()` | 四端整张矩阵 | 只读，供 `/hgd dispel` 与文档对拍 |

运行时二次过滤：`Compat.SpellName(id)` 取不到名字或 `Compat.SpellIsKnown(id)` 为假 → 该条跳过。

### 8.3 对外接口

| 接口 | 说明 |
| --- | --- |
| `Dispel.Override(APL)` | 决策层钩子；返回注入行的 ID 或 `nil`。**唯一**被 Executor 调用的入口 |
| `Dispel.Install(APL)` / `Dispel.Uninstall(APL)` | 追加/回收动作行；战斗中拒绝安装并置 `_deferred` |
| `Dispel.Sync()` | 按「开关 + 专精」把状态落到当前 APL，必要时调用 `Executor.reinject()` |
| `Dispel.Pick(APL)` | 返回 `unit, spellID, rowID, key`（0.15s 缓存） |
| `Dispel.Reset(reason)` | 清空去重与缓存（脱战/进战/换目标/死亡/sync） |
| `Dispel.Status()` | 只读诊断文本（`/hgd dispel`） |
| `Dispel.API` | 单位探测入口表（默认即四端旧全局）；离线冒烟可替换 |

### 8.4 目标优先级与去重

1. 角色 API 可靠（`UnitGroupRolesAssigned` 给出 `TANK/HEALER/DAMAGER`）：坦克 → 治疗（含自己） → 其他。
2. 角色 API 不可靠（接口缺失或全 `NONE`）：自己 → 友方当前目标 → 焦点 → `party1..4` / `raid1..40` 顺序。
3. 同一角色按 `UnitGUID` 去重（`target` 与 `partyN` 指向同一人只处理一次）。
4. 已施放目标在 `Dispel.DEDUPE`（1.5s）内不再被选中；记账只在「确认施放的是本条驱散技能」时发生。
5. 脱战 / 进战 / 换目标 / `UNIT_DIED` 清空队列。

### 8.5 安全检查（每一条都必须在选中前通过）

| 检查 | 实现 |
| --- | --- |
| GCD / 技能 CD / 充能 | 执行器 `rowCastable` + 宏内技能名的 `Compat.SpellCooldown` |
| 施法 / 引导中 | 钩子只挂在非施法分支（`updateRecommend` 的施法分支不经过本模块） |
| 距离 | `Compat.SpellInRange(id, unit) == 0` 直接跳过 |
| 视线 | `Compat.UnitVisible(unit) == false` 跳过；真机遮挡只能靠施放回执（见报告 §6） |
| 目标有效/存活/可协助 | `UnitExists` / `UnitIsDeadOrGhost` / `UnitIsConnected` / `UnitCanAssist` |
| 法术已知/可用 | §8.2 双门过滤 + 宏文本级 `IsUsableSpell` |

### 8.6 安全边界（与 §7.3 一致）

- 不调用 `CastSpellByName` / `CastSpellByID` / `RunMacro` / `UseAction`，不写任何受保护帧属性。
- 目标切换由宏条件 `[@unit,help,nodead]` 在施放时解析；法术切换沿用 `bindMsgr` + `bindAction` 受信任片段。
- 行注入/回收必然伴随 `Executor.reinject()`；战斗中推迟到脱战，推迟期间 `Override` 一律返回 `nil`（不做按不出的推荐）。

## 9. 治疗状态读取（heal watch，版本隔离 A01）

用途：治疗 APL 判断"目标是否已经被别人治疗"，避免重复治疗 / 顶掉大治疗。只读，不代打。

| 接口 | 语义 |
| --- | --- |
| `Engine.registerHealSpell(id)` | 把某法术 ID 登记为"治疗技能"。由 `Data/HealSpells.lua` 在各端加载期按 flavor 逐条调用，业务文件不再直接登记 |
| `Engine.isTargetBeingHealed(guid)` | 该 GUID 在本次治疗读条窗口内（读条时间 + 0.4s）返回 true，否则 false；`guid` 为 nil 时 false |
| `Engine.isHealSpellRegistered(id)` | 只读查询：该 ID 是否已按本端登记（离线测试与 `/hgd diag` 用） |

约束：

- 治疗技能表按 flavor 分键保存在 `Data/HealSpells.lua`（`TITAN/MOP/TBC/VANILLA`），引擎内不持有端专属 ID。
- 监听只统计 `SPELL_CAST_START` 且施法者不是玩家本人、目标属于小队/团队的治疗技能；
  未登记的治疗技能不会命中，因此**新增治疗法术必须同时登记**，否则退化为恒 false。
- Vanilla 池没有治疗专精 APL，该端表为空（不登记、不报错），调用恒 false 属预期。
- 该接口不影响推荐序列，也不参与施法；仅 APL 的 `beingHealed()` 判定使用。

## 10. 变更流程

1. 提 RFC（流程见 [PROCESS.md](../PROCESS.md) 与仓库 Issues）。
2. 影响面必须列出：契约章节、实现文件、消费方、性能影响、红线触碰情况。
3. 架构师 + 受影响 Owner 会签。
4. 实现后由 QA 按 §7.2 回归，验收数据随提交说明附上。
5. 合并前回填本契约的版本与变更记录。

### 变更记录

| 版本 | 日期 | 变更 | 作者 |
| --- | --- | --- | --- |
| c1.0 | 2026-12-07 | 首版，冻结现有只读接口与事件口径 | 系统架构师 |
| c1.1 | 2026-12-30 | 增 §8 治疗一键驱散契约（默认关闭 / 仅治疗 / 动作行注入与回收 / 优先级与去重 / 安全检查 / 安全边界） | 开发工程师 |
| c1.2 | 2026-12-30 | 增 §9 治疗状态读取（`registerHealSpell` / `isTargetBeingHealed` / `isHealSpellRegistered`）与按 flavor 分键的 `Data/HealSpells.lua` 归属；§9 变更流程顺延为 §10 | 开发工程师 |
