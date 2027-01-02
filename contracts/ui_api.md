# UI 层与引擎数据契约（ui_api）

| 项目 | 内容 |
| --- | --- |
| 契约版本 | c1.0 |
| 状态 | 生效 |
| 适用版本 | HuaGuDuo 4.9.0+，Interface 38002 |
| Owner | 系统架构师（@architect） |
| 实现方 | UI 框架工程师（@ui-framework） |
| 消费方 | 视觉设计师、QA、专精开发（只读） |
| 最后更新 | 2026-12-30 |

## 0. 范围与实现映射

本契约约束「引擎 → UI」的数据供给、HUD 组件注册、刷新频率与状态位，不约束视觉细节。

| 逻辑模块 | 真实实现路径 |
| --- | --- |
| 面板、设置页、主图标、队列、资源条 | `UI/UI.lua` |
| HUD 调度层（模块注册/显隐/密度/临时提示） | `UI/HudManager.lua` |
| 贴图资源 | `Media/HGD_*.tga`、`Media/HuaGuDuo.tga` |
| 数据来源 | `Core/Executor.lua` 快照 + `Engine.*` 只读接口 |

约定：

- UI 只读引擎，不得调用 APL 回调、不得写 `Executor` 字段。
- UI 不得绕过模块宿主自行新增 `OnUpdate`。
- 新增 UI 数据字段先改本契约。

## 1. 组件注册（`HudManager`）

> [2026-12-30 5.0.1 P0-03] 旧模块宿主 `UI/HudModules.lua` 已停用：5 个 TOC 曾加载它，但全仓
> `Register` 调用点为 0，加载期照样建驱动帧 + 0.08s 空跑。现该文件已删除、5 个 TOC 摘除该行，
> 唯一宿主是 `UI/HudManager.lua`（接口见 §9.2）。历史实现可回溯 `ff58b02:UI/HudModules.lua`。

- 注册入口 `HudManager.register(id, def)`；`def` 必填 `Show` / `Hide`，可选 `priority`(P0–P3)、
  `densities`、`Ensure`、`Layout`、`Refresh`、`cond`、`autoCond`、`temp`。
- 元素创建一次复用，禁止「每拍重建 frame」；模块不做职业判断，只消费 `HudData` / `Executor` 快照。
- 每个模块回调独立 `pcall` 隔离，出错只计数（`HudManager.stats.errors`），不拖垮推荐链路。

## 2. 刷新频率

| 对象 | 频率 | 来源 | 约束 |
| --- | --- | --- | --- |
| HUD 模块 `Show`/`Hide`/`Refresh` | 场景/推荐变化（事件 + 0.5s 采样） | `HudManager.refresh` | 签名未变直接跳过；无常驻 0.08s 驱动帧 |
| 主图标 | 与推荐求值同步 + 0.08s 兜底 | `Executor` 快照 | 不得单独触发 APL 求值 |
| 队列轨 | ≥ 0.5s | `Executor.getRecommendationChain(3)` | 高开销，禁止每拍调用 |
| 资源条 | 面板显示时 `OnUpdate` + 0.08s 门控 | `Engine.manaPct/targetHpPct` | 隐藏时停表 |
| 状态文本（策略页） | 0.25s | 存档字段 | 独立轻量驱动帧 |
| CD 数字 | 0.08s | `GetSpellCooldown` + `Executor.SERVER_CD` | 客户断报时用服务端自跟踪表 |
| 面板布局 | 尺寸/缩放变化时 | `LayoutAll(scale)` | 幂等，战斗中允许 |

禁止：

- 新增常驻 0.08s 级驱动帧（旧 `HudModules` 宿主已停用，节拍统一由 `HudManager` 场景驱动）。
- 在 `OnUpdate` 中调用 `getRecommendationChain` 或完整 APL。
- 面板隐藏后继续空转。

## 3. 状态位

| 状态位 | 位置 | 类型 | 语义 |
| --- | --- | --- | --- |
| `HudManager.active` | 运行时 | table | 本拍活跃模块 id 列表（只读） |
| `HudManager.isSuspended()` | 运行时 | boolean | 暂停（隐藏/死亡）时不再跑任何模块回调 |
| `HudManager.stats` / `HudManager.lastError` | 运行时 | table / string \| nil | 性能账本与最近一次模块错误 |
| `Executor.lastSpellID` | 运行时快照 | number | 当前推荐，0 = 无 |
| `Executor.lastIcon` | 运行时快照 | string \| nil | 图标 |
| `Executor.lastMacro` | 运行时快照 | string \| nil | 宏体 |
| `Executor.lastItemSlot` | 运行时快照 | number \| nil | 物品槽 |
| `Executor._lastEvalSpell` | 引擎内部 | number | 最近求值，UI 只读不建议依赖 |
| `HuaGuDuoDB.throttleInterval` | SavedVariables | number，秒 | 求值节流，UI 设置页可写 |
| `HuaGuDuoDB.idleEvalFloor` | SavedVariables | number，秒 | 空闲降频下限 |

状态位变更规则：

- 开关类只经 `SetEnabled` / `UI.resetSettings()` 写入，禁止直接改表后不重放。
- 设置键的写入口径由设置键注册表 `UI.SETTINGS.keys` 统一定义（见 §10），"恢复默认/导出/导入/迁移"共用同一份清单。
- 引擎快照只读；UI 不得为了「让显示不闪」回写 `lastSpellID`。

## 4. 数据来源

### 4.1 主图标与技能名

| 展示项 | 数据源 | 回退 |
| --- | --- | --- |
| 图标 | `Executor.lastIcon` | `row[4]` → `Interface\Icons\INV_Misc_QuestionMark` |
| 技能 ID | `Executor.lastSpellID` | 无推荐则熄灭图标 |
| 技能名 | `APL.ActionList[idx][3]` | 宏行取首个 `/cast` 后的名字 |
| 物品名/冷却 | `Executor.lastItemSlot` + `GetItemInfo` / `GetItemCooldown` | 无则退回法术路径 |

### 4.2 队列轨

- 唯一来源 `Executor.getRecommendationChain(maxN)`，`maxN ≤ 6`。
- 每项直接使用 `{id, icon, name}`，UI 不做二次求值、不做优先级推断。
- 消费间隔 ≥ 0.5s；面板隐藏时停止。

### 4.3 资源条与状态

| 展示项 | 数据源 |
| --- | --- |
| 法力/能量/怒气/符文 | `Engine.manaPct(powerType)`、`Engine.powerRegen` |
| 目标血量 | `Engine.targetHpPct("target")` |
| 预测资源 | `Engine.predictedPowerPct(powerType, sec)` |
| 战斗/首领 | `Engine.inEncounter()`、`Engine.inBossFight()` |
| 移动中 | `Engine.isMoving()` |
| 施法条 | `UnitCastingInfo` / `UnitChannelInfo`（UI 自采，不入引擎缓存） |

### 4.4 跑马灯（术语映射）

- 历史：跑马灯为环绕主图标的霓虹巡边，已于 2026-11-04 整体移除，改为图标四边四向资源条（见 [UI/UI.lua](../UI/UI.lua) `layoutResBars` 注释）。
- 现行契约中「跑马灯」= 四边资源条轨道 + 高亮，数据源与 §4.3 相同。
- 如需恢复巡边效果：必须提 RFC，说明渲染开销与可关闭开关，且默认关闭。

## 5. 调用时序

```text
引擎求值完成
  │ 写 lastSpellID/lastIcon/lastMacro/lastItemSlot
  ▼
UI 主图标刷新(同拍或下一拍)
  │
  ├─ 场景/推荐变化 → HudManager.refresh → 各模块 Show/Hide/Refresh：
  │     · 主槽读快照
  │     · 资源条读 Engine（命中帧内缓存）
  │     · CD 读 GetSpellCooldown/SERVER_CD
  │
  ├─ ≥0.5s 队列轨 → getRecommendationChain(3)
  │
  └─ 点击 → 引擎释放链路（见 engine_api §5）→ 下一拍刷新
```

## 6. 错误与兼容约定

| 场景 | 行为 |
| --- | --- |
| 模块 `Ensure`/`Show` 抛错 | `HudManager` 的 `pcall` 捕获，写 `lastError` 并计数，其余模块继续 |
| 模块 `Refresh` 抛错 | 同上，单次报错不注销模块 |
| 缺贴图 | `probeFile` 探测后回退纯色/默认图标，不报错 |
| 存档缺 `hud` 表 | 惰性创建，不覆盖旧字段 |
| 战斗中开关受保护模块 | `HudManager.refresh` 只做 Hide/Show 与布局，不在战斗中重建受保护帧 |
| 缩放到极端值 | `Layout` 钳制最小/最大尺寸，保持可点击 |
| API 缺失（客户端差异） | 特性探测 + 降级，禁止写 `_G` 兜底 |

版本规则：

- 组件 id 一旦发布不得复用；废弃模块保留 `Disable` 兼容一个版本。
- 新增状态位只增不改；存档迁移集中在 `HuaGuDuo.migrateConfig`。
- 破坏性 UI 契约变更必须 RFC + 架构师批准。

## 7. 红线约束

1. 四专精冻结：UI 不得为「让某专精看起来更好」改动四个冻结 APL 文件。
2. 禁区注释：UI 不得触碰 [Core/Executor.lua](../Core/Executor.lua) 顶部 1–5 条释放层禁区。
3. 性能预算：单次 `refresh` 总耗时 ≤ 0.5 ms；面板隐藏/死亡必须暂停且停采样帧。
4. 只推荐不代打：UI 不得模拟点击、不得调用 `CastSpellByName`、不得自动选目标。

## 8. 变更记录

| 版本 | 日期 | 变更 | 作者 |
| --- | --- | --- | --- |
| c1.0 | 2026-12-07 | 首版，冻结模块宿主接口、刷新频率与快照字段 | 系统架构师 |
| c1.1 | 2026-12-30 | P0-03：停用并删除 `UI/HudModules.lua`（0 Register / 加载期建帧 + 0.08s 空跑），宿主统一为 `HudManager` | 系统架构师 |
| c1.2 | 2026-12-30 | 总览修复：设置键注册表（§10）、`showPage` 页号归位、删除死资产 `UI/Glow.lua` + `LibCustomGlow-1.0` | 开发工程师 |
| c1.3 | 2026-12-31 | 语音/朗读整体下线：删除音频目录、索引表与播放器模块，删 `tts*` 键/命令/面板页（六页→五页）；`CONFIG_VERSION` 保持 30 | 开发工程师 |

## 8. 2026-12-29 HUD 增强轮（信息带/角标/去主题）

本轮只动表现层与设置/音频，不改推荐逻辑与任何 APL 数据。

### 8.1 三槽信息带（替代原五槽）

| 项 | 契约 |
| --- | --- |
| 槽数 | `HUD_SLOTS = 3`，中心槽下标 `HUD_MID = 2`：左=已释放（上一推荐）、中=当前、右=将释放（后继） |
| 数据源 | 左来自 UI 侧历史（最多 1 项），中来自 `Executor.getLastSpell()`，右来自 `Executor.getRecommendationChain(2)` 的第 2 项（≥0.5s 节流） |
| 尺寸 | 中心槽 `40*scale`；两侧槽 `40*scale*hudSideScale`（默认 0.75，合法 0.5–1.0） |
| 整槽 alpha | `max(0.08, 1-0.46d)`，d=距中心格数：中心 1.00、两侧 0.54；落在**槽 frame**（图标/文字/边框整体继承），空槽 0 |
| 布局 | 三槽中心同一水平线，中心槽居中，两侧以中心槽左右边各留 `HUD_GAP` 锚定；面板宽 = 中心 + 2*(侧+gap) + 2*pad，随缩放与 `hudSideScale` 重算，不重叠 |
| GCD 圈 | 仍锚中心槽（`layoutHud`） |
| 对外审计口 | `UI.hudBand = { slots, mid=2, total=3, alphaAt(i), slotAlpha(i), current() }`；`UI.layoutHud()` 幂等重排 |

### 8.2 信息带渐隐 `hudFade`（只作用于信息带）

- `HuaGuDuoDB.hudFade`（默认 `true`）：非战斗且鼠标不在信息带热区 → 目标 alpha 0；鼠标移入或进战 → 1；`OnUpdate` 线性插值 0.25s，只 `SetAlpha` 不 `Hide`，`EnableMouse(true)` 全程保持（非点击穿透）。
- 热区 = 主面板整块（`OnEnter/OnLeave`）；拖动期间强制可见，松手按 `IsMouseOver` 复位。
- 角标**不参与**本状态机（见 8.3），`applyHudAlpha` 只写主面板。
- 对外审计口：`UI.hudFade = { state(), tick(dt), setHover(v), refreshHover() }`。

### 8.3 角标可见性与菜单

- 可见性：默认 alpha 0（frame 仍 Show，alpha 0 也能命中）；**仅非战斗且鼠标经过角标热区**时 alpha 1，离开淡出（0.15s）；战斗中强制 alpha 0 且 `EnableMouse(false)`，脱战后 `EnableMouse(true)` 并按 `IsMouseOver` 恢复；菜单打开期间保持可见。
- 交互：左键打开五项菜单（切换 APL / 自定义技能 / 切换模式 / 打开主界面 / 设置），右键直接开主界面；菜单点外部（全屏透明 catcher）或 Esc 关闭；不新增第二个常驻按钮；朝内箭头保留。
- 菜单复用现有入口：`UI.openAPLPicker`（基本页 APL 方案下拉）、`UI.openSpellList`（输出页技能自动释放列表）、`UI.openSettings`（显示页）。
- 对外审计口：`UI.badgeVis = { state(), tick(dt), refresh(), setHover(v) }`、`UI.badgeMenu = { count, labels, open/close/isOpen }`、`UI.cycleTargetMode()`。

### 8.4 `hideHud`（默认 false）

- 开启后只隐藏信息带（`Hide`，不占视觉），推荐计算、按键施放、模式切换全部继续；角标仍按 8.3 可访问菜单。
- 与 `showIcon` 并存：任一为关闭即不显示信息带；可见性统一走 `UI.applyHudVisibility()`。
- 存档键 `HuaGuDuoDB.hideHud`，参与设置页/恢复默认/导出导入/syncUI。

### 8.5 音频播报（2026-12-31 整体下线）

- 原子系统（构建期合成的技能名口播音频、索引表 `Data/VoiceIndex.lua`、播放器 `UI/Voice.lua`、
  `tts*` 存档键、设置页分区、`/hgd` 子命令）已整体删除，主包不再分发任何音频。
- 对外契约：`HuaGuDuo.Voice` / `HuaGuDuo.VoiceIndex` **不存在**；任何代码不得再引用，
  出现即被 `tools/check_toc.py`（TOC/源码/音频卫生）与 `tools/check_audio_removed.py`（含负向对照）判失败。
- 旧存档里的 `tts*` 键不迁移、不清理、不消费，`CONFIG_VERSION` 保持 30。

### 8.6 主题/皮肤下架（只保留默认外观）

- 删除：`UI.skins`（默认/暗夜/金辉）、`UI.applySkin`、`UI.skinWidgets`、`UI.skinAdd` 的"换肤重绘"语义、设置页"皮肤"选择行、`db.skin`/`db.skinCustom` 默认值与导出键。
- 保留：`UI.C` 默认配色表、`UI.paintDefault(fn)`（创建时按默认配色画一次）、`Media/HGD_*.tga` 浮雕素材、主面板/HUD 基础布局。
- 迁移：旧存档 `skin`/`skinCustom` 在 `applyDefaults` 中一次性清为 `nil`（幂等）。
- 结论：插件只有一套默认外观，不再有主题切换/预览/按主题重刷入口；`git grep -i skin` 不应命中活代码。

## 9. HUD 统一调度层（M6 阶段1，方案 §8.1/§8.2，2026-12-30）

> 本节只新增**只读消费接口**与调度规则，不改变既有推荐/施法链路；`UI.lua` 里已有的信息带/角标/渐隐接口（§8）不变。

### 9.1 数据层 `HuaGuDuo.HudData`（`Core/HudData.lua`）

只读快照，禁止写入；`UI`/`HudManager` 只能读。

| 接口 | 返回 | 说明 |
| --- | --- | --- |
| `HudData.sceneRef` | table | 场景快照（唯一实例，只读）：`combat / hasTarget / hostileTarget / targetDead / targetGUID / groupSize / groupKind / multi / multiCount / moving / danger / hpPct / dead / encounter / rev` |
| `HudData.sample(full)` | boolean | 采样并提交；`full=true` 同时采动态量（多目标/移动/危险）。返回"这一拍是否有变化" |
| `HudData.sampleNow()` | boolean | 跳过去抖，立即提交静态+动态（诊断/测试用） |
| `HudData.onChange(fn)` | number | 注册场景变化回调 `fn(kinds, scene)`；`kinds = {combat/target/group/dynamic/dead}` |
| `HudData.recommend()` | table | 推荐快照（复用实例）：`id / name / icon / isNoop / history / chain` |
| `HudData.capabilities()` | table | 本客户端接口可用性（供 `/hgd hudstats` 与差距报告引用，不写猜的） |
| `HudData.clearDynamic()` | — | 脱战/进出世界时把多目标/移动/危险归零 |

数据来源与可信度：

- 战斗：`InCombatLockdown()` / `UnitAffectingCombat("player")`；目标：`UnitExists/UnitCanAttack/UnitIsDeadOrGhost/UnitGUID`；队伍：`GetNumGroupMembers`（缺失回落 `GetNumPartyMembers+1`）。
- 单/多目标：`Engine.getAOECount(9.9)`（与 APL 同一数据源，自带 `targetMode`/`disableAOE` 口径）；取不到则 `multiCount=nil`（未知），**不推断**。
- 移动：`Engine.isMoving()`（内部优先 `GetUnitSpeed`），拿不到 `moving=nil`。
- 危险：`Engine.targetHpPct("player")`，滞回 35% 进 / 45% 出；不做机制预测、不做首领技能预警。
- 去抖：目标 0.15s、队伍 0.30s（一次性延时帧，事件后自停）；战斗/生死即时提交。

### 9.2 调度层 `HuaGuDuo.HudManager`（`UI/HudManager.lua`）

| 接口 | 说明 |
| --- | --- |
| `HudManager.register(id, def)` | 注册模块；`def` 必填 `Show`/`Hide`，可选 `priority`(P0–P3=0–3)、`densities`、`Ensure`、`Layout`、`Refresh`、`cond(scene,ctx)`（硬规则）、`autoCond`（仅 `hudAutoAdapt` 开时生效）、`temp` |
| `HudManager.attach(frame)` | 绑定信息带主面板（宿主），只调一次 |
| `HudManager.setHudShown(v)` | 基础可见性入口（总开关 & 技能带 & `!hideHud`），值变化才重算 |
| `HudManager.refresh(force)` | 重算显隐；签名未变时直接跳过（不计应用） |
| `HudManager.push(key,text,priority,duration)` / `clearTemp(key)` | 临时提示层（P0/P1/P3），到期自动淡出；同时最多 2 条 |
| `HudManager.onRecommendationChanged()` | 推荐变化通知：仅"辅助"密度推一条 P3 诊断摘要（3s 消退） |
| `HudManager.layout()` | 字号/锚点随缩放重排（由 `UI.layoutHud` 调用） |
| `HudManager.stats` / `HudManager.report()` | 性能账本与 `/hgd hudstats` 输出行 |

规则：

- **分级与限额**：模块按 `priority` 升序；常驻模块上限 `极简 3 / 标准 4 / 辅助 5`，临时提示层不计入（自动消退）。低优先级不得挤占高优先级。
- **密度**：`hudDensity`（`minimal|standard|assist`，默认 `minimal`）；只决定"显示哪些模块的组合"，**不参与任何推荐/施法判定**。P3 只作短暂提示，不存在常驻 P3 模块。
- **自动适配**：`hudAutoAdapt`（默认 `true`）。关闭后 `autoCond` 不生效，但规范 §4.2 的"不显示过期信息"硬规则（`cond`）仍生效——玩家手动配置优先于自动规则，因此 `hudFade=false`（用户显式要求常显）时信息带常显。
- **性能**：元素创建一次复用；`refresh` 只在密度/自动适配/场景/可见性/临时提示变化时真正执行；隐藏/死亡时全部 `Hide` 且不跑模块回调、停掉 0.5s 采样帧（隐藏不空转）；不新增高频 `OnUpdate`。
- **隔离**：每个模块 `cond/Ensure/Show/Hide/Refresh/Layout` 均 `pcall` 包裹，报错只计数并跳过该模块，不影响推荐链路与其它模块恢复。
- **场景清理**：脱战/换目标时 `UI` 通过 `HudManager.onScene` 清空"已释放/后继链"并作废上一拍显示缓存，不留上一目标的残留信息。
- **审计口**：`HudManager.{count,orderedIds,get,active,activeCount,tempCount,tempKeys,bestTemp,tempText,auxText,auxShown,tickerActive,isSuspended,density,autoAdapt,cycleDensity,LIMIT,DENSITIES,DENSITY_LABEL}`。

### 9.3 设置项（新增）

`hudDensity`、`hudAutoAdapt`：写入 `applyDefaults`（默认 `minimal` / `true`，非法值回落），参与设置页"显示"页、恢复默认、`/hgd export` / `/hgd import` 白名单、`syncUI` 回填与 `HudManager.refresh(true)`。


## 10. 设置面板对外出口与设置键注册表（2026-12-30 总览修复）

> 本节只收敛"对外出口表述"与"设置键清单来源"，不改设置页视觉与控件位置（6 页视觉重排不在本轮范围）。

### 10.1 对外依赖面（唯一口径）

| 入口 | 位置 | 外部是否可依赖 | 说明 |
| --- | --- | --- | --- |
| `UI.openConfig()` | `UI/UI.lua` | **是（唯一）** | 面板外部唯一被调用的入口：`APL/APL_Importer.lua`（外部方案导入成功后打开面板）；`/hgd` 命令与角标菜单里的同名调用都在 `UI/UI.lua` 内部，不属于外部依赖 |
| `UI.config` | `UI/UI.lua` | **否（写入后零读取）** | 构建期写入面板 Frame 句柄；全仓无任何读取点（`grep -n "UI\.config"` 只命中赋值）。保留是因为内部仍用它做句柄落位，**不得作为依赖** |
| `UI.openSettings()` | `UI/Settings6.lua`（覆盖 `UI/UI.lua` 同名） | **否（内部）** | 角标菜单/右键"设置"：默认打开六页面板的 HUD 页（见 §11） |
| `UI.showPage(i)` | `UI/Settings6.lua`（覆盖） | **否（内部）** | 1–4 按 §11.2 映射到新页，5/6 直通；经典面板页签独立为 `UI.showPageClassic(i)` |

- 之前文档里把 `UI.config` 与 `UI.openConfig()` 并列成"对外接口"的表述是**错的**，以本表为准。
- 本节只约束"设置面板"的出口；HUD 只读接口（§8/§9）与引擎快照（§4）不受影响。

### 10.2 `showPage` 页号契约

- 公开页：`1 基本 / 2 显示 / 3 输出 / 4 治疗`，与内部页帧下标**一一对应**（`UI.pageMap = {1,2,3,4}` 恒等映射）。
- 历史问题：曾建 7 个页帧、公开页映射到内部 `{1,2,4,5}`，另有 3 个空页帧（档案/工具/说明）无人使用。现只建 4 帧，空帧已删。
- 兼容：`/hgd`（无参数）默认打开六页面板（见 §11）；经典面板用 `/hgd classic`；`UI.showPageClassic(1..4)` 保持原四页签语义，非法页号回落基本页。
- 2026-12-30 六页改造后：`UI.showPage(1..4)` 是**映射**而非恒等（§11.2），经典页签不再占用该出口。
- 审计口：`UI.pages`（4 个页帧）、`UI.pageMap`。

### 10.3 设置键注册表（唯一来源）

`UI.SETTINGS.keys` 是"恢复默认 / `/hgd export` / `/hgd import` / `migrateConfig` / 控件映射"共用的唯一逐键清单：

| 字段 | 含义 |
| --- | --- |
| `key` | 存档键名（`HuaGuDuoDB.<key>`） |
| `kind` | `bool / str / num / enum / corner / map / legacy` |
| `def` | 默认值；`SETTINGS.unset` 表示"默认为删除该键"（`keybind2`/`keybindCycle`） |
| `group` | `setting`（用户设置，参与 reset/export/import） / `spec`（按专精表） / `internal`（内部/调试） / `legacy`（已删功能残键，仅幂等清理） |
| `page` / `ctl` | 设置页号（0=无页面控件）与 `UI.ctl` 控件键 |
| `dep` | 依赖键（覆盖守卫断言用；本轮只登记，不改视觉） |
| `export` / `reset` / `imp` / `migrate` | 四类清单的开关（`group=="setting"` 时前三者默认 `true`） |

约束（由 `tools/ui_smoke.lua` §11.1–11.3 离线断言）：

1. `export` 键集 == 用户 `reset` 键集（28 个标量键），额外重置项只有 `hideAutoAttack`（按专精表）与
   `perfTier`（内部性能档，不进设置串）；
2. `enabled / autoRacial / autoTrinket / autoPotion / disableAOE / hudCorner / x / y` 这 8 个"能导出却不能恢复默认"的键已全部纳入 reset；
3. 源码里出现的所有 `db.* / gdb.* / HuaGuDuoDB.*` 键都必须在注册表登记（旧键无遗漏），反之注册表里没有死键；
4. `applyDefaults` 的标量默认值、限幅、枚举回落全部由注册表驱动，空表跑一遍与注册表默认值逐键一致；
5. `migrateConfig` 重置的键由注册表 `migrate=true` 标记驱动（`decisionFlags/burstFlags/healFlags/throttleInterval/envReport`）。

### 10.4 控件覆盖守卫

- `UI.ctl` 在 `buildConfig` 末尾回填"注册表 ctl 名 → 真控件"，`UI.settingsAudit()` 返回
  `{ total, setting, internal, spec, legacy, exportKeys, resetKeys, importKeys, migrateKeys, withCtl, missingCtl, controls, deps }`。
- 断言口径：`missingCtl` 必须为空、`controls ≥ 20`、信息带三项依赖 `showIcon`、四页均有键映射。
- 本轮**不做**6 页视觉重排，也不新增/移动控件；依赖条件只登记不改变外观。

### 10.5 音频播报出口（已下线）

- `/hgd` 不再有播报相关子命令（原 `voice` / `tts` 及 `status/list/test/stop`）；未知子命令只打印用法并返回，
  不报错、不抛 Lua 错误。
- 设置面板不再有音色/音量/范围/试听控件，也没有对应的帮助与补全条目。

## 11. 设置面板（2026-12-30 六页；2026-12-31 起五页）

> 默认设置面板由 `UI/Settings6.lua` 提供；经典四页签面板（`UI/UI.lua` 的 `HuaGuDuoConfig`）**保留一版**，
> 两者共用同一份 `UI.SETTINGS.keys` 注册表、同一份 `HuaGuDuoDB`、同一套即时生效出口
> （`UI.applyScale / applyHudVisibility / applyHudAlpha / applyBadgeCorner / Executor.set* / Dispel.Sync …`）。
> 不复制推荐逻辑与 APL 数据；不改 APL 推荐链路、皮肤系统与四端实机差异。

### 11.1 布局与信息架构

| 区域 | 约束 |
| --- | --- |
| 左导航 | 宽 132px（任务要求 120–140），6 页：常用 / 循环与推荐 / HUD 显示 / 语音播报 / 治疗与驱散 / 高级与诊断 |
| 右侧内容 | `ScrollFrame` + 竖向滑条 + 鼠标滚轮；**页 → 可折叠组 → 控件**，最多两级（组=原分区卡片），无嵌套页签、无第三层窗口 |
| 顶部 | 搜索框（中文 / 英文 / 拼音首字母）+ 全部展开/收起 + 关闭按钮；拖动区在标题栏 |
| 常用页 | 可增删改置顶项（`db.ui.pinned`，默认 10 个高频项），空状态显示引导 |
| 缩放 | 打开时按屏幕尺寸 `min(1, 0.92H/H, 0.92W/W)` 自适应；内容滚动，72%/4K 不横向溢出 |

### 11.2 `showPage` 映射（旧页号 → 新页）

| 旧公开页 | 新页 | 新页名 |
| --- | --- | --- |
| 1 | 1 | 常用 |
| 2 | 3 | HUD 显示 |
| 3 | 2 | 循环与推荐 |
| 4 | 5 | 治疗与驱散 |

- `UI.showPage(5)` / `UI.showPage(6)` 直通语音 / 高级页；新页号直达用 `UI.Settings6.open(n)`（n=1..6）。
- `UI.showPageClassic(1..4)` 仍驱动经典页帧（`UI.pages` / `UI.pageMap` 恒等）；键盘 ↑↓、Home/End 只作用于新面板。
- 该映射是 `Settings6.legacyPageMap = {1,3,2,5}` 单一来源，冒烟含"旧页 2 不得落到新页 2"的负向对照。

### 11.3 分区重置与全量重置

- 注册表每个装修键新增 `spage`（六页页号）：分区重置遍历 `SETTINGS.keys`，只处理 `spage==n and reset~=false` 的键，
  逐键写回默认值并调用对应 `EFFECT`（缩放/显隐/透明度/角标/键位/驱散/阈值/性能档），**不触碰其它页**。
- 第 1 页（常用）重置 = 恢复默认置顶 `db.ui.pinned`；全量重置 = **所有有 `spage` 且未显式 `reset=false` 的键**
  （含 `targetMode`、5 个 `healThreshold_*`、`debugPower/debugMT`、`useDirectDispatch`）+ 置顶，
  UI 按钮二次确认（`S6.showDialog`）。
- 重置清单由注册表驱动，不在面板里手抄；冒烟断言"重置 HUD 页不误伤语音/治疗/循环页"，
  并逐键断言全量重置覆盖所有面板可见键。
- `perfTier` 与 `throttleInterval` 的映射只在 `UI.perfTierMs` 定义一次：重置/经典重置/旧档归一
  统一走 `UI.normalizePerf(d)`（旧档 0.1/0.05 归 `full/0`，0.06 识别 `economy`）。

### 11.4 新增存档键（只加不改，不升 `CONFIG_VERSION`）

| 键 | 类型 | 默认 | 说明 |
| --- | --- | --- | --- |
| `ui` | map | `{}` | 面板偏好；`ui.pinned` 为置顶项数组 `{kind="key\|action", id, label?}` |
| `hudAlpha` | num | `1.0` | HUD 透明度 0.3–1.0，乘在渐隐状态机上（渐隐目标仍是 0/1） |
| `hideInCombat` | bool | `false` | 战斗中隐藏信息带；进出战斗由 `PLAYER_REGEN_*` 重算可见性 |
| `perfTier` | enum | `full` | 性能档 `full/balanced/economy` → 既有 `throttleInterval` 0/30/60ms（内部键，不进设置串，参与重置） |

### 11.5 音频播报下线（原「音色位」一节撤销）

- 面板页序（五页）：`1 常用 / 2 循环与推荐 / 3 HUD 显示 / 4 治疗与驱散 / 5 高级与诊断`。
- `showPage(1..4)` 旧页号映射：`1→1, 2→3, 3→2, 4→4`；`UI.openSettings()` 落到第 3 页（HUD 显示）。
- 旧存档的 `tts*` 键不迁移、不清理、不消费；注册表 `UI.SETTINGS.keys` 不再登记这些键，
  导入白名单/导出键/分区重置集合里也不再出现。
- 搜索索引只覆盖现存五页：`语音/yuyin/voice/朗读/tts/音色` 等关键词零命中，也不会跳到已删页。

### 11.6 测试与审计口

`tools/ui_smoke.lua` §12（四端 + 预置存档）覆盖：6 页切换与构建、每页可搜索项 ≥3、
中文/英文/拼音首字母搜索与跳转高亮、置顶默认 8/增删改/空状态/重置恢复、
`showPage(1..4)` 映射（含"旧页 2 不得落到新页 2"负向）、分区重置键集与"不误伤"负向、
全量重置（含 9 个可见键）、性能档 → 节流与旧档归一、HUD 透明度即时生效、战斗中隐藏、
首开全量搜索索引与页名/同义词、五页滚动范围、切页/重建销毁旧页帧、
语音关键词零命中负向、`/hgd` 默认新面板与 `/hgd classic` 经典入口。

面板审计口：`HuaGuDuo.Settings6.state()`（页/构建/行数/置顶/搜索计数/搜索重复数/销毁计数/高亮/下拉/分组展开数）、`pins()`、`search(q)`、
`jump(page,key[,gid])`、`resetPage(n)`、`resetAll()`、`pageOf(key)`、`groups(page)`、`groupOpen(page,gid)`、
`groupSummaryText(page,gid)`、`setGroup(page,gid,open)`、`expandAll(page)`、`collapseAll(page)`、`resetGroups(page)`。

### 11.7 分级折叠（`feat/ui-vehicle` A）

- 结构固定为 **页 → 组 → 控件**；组即原"分区卡片"（`beginGroup/endGroup`），组头可点击展开/收起，**不做第三层窗口**。
- 默认只展开每页第 1 组（该页最高频那组）；`高级与诊断`页的 4 个组（性能/诊断/恢复与兼容/关于）默认全部折叠。
- 折叠头 = 组名 + 一行摘要（`已开启 N/M 项`，或该组自定义关键值如"大小/透明度""档位 + 载具循环是否已配置"）。
- 展开状态存 `db.ui.groups["<页>:<组>"]`（按账号；属 UI 偏好，不进设置串、不参与导出/导入/分区重置）。
- 搜索命中 / 置顶跳转：自动切页 → 展开所在组 → 高亮该行（不会"命中却看不见"）；
  顶部"全部展开/收起"只作用当前页，且**只写显式值**，因此永远不是默认状态。
- 折叠只 `Hide` 组体，不销毁控件：控件总数、搜索索引、重置清单、置顶跳转、滚动范围口径全部不变；
  `db` 键与 `CONFIG_VERSION` 不变（新增键只有 `vehicleMode`，见 §11.8）。

### 11.8 载具战（`feat/ui-vehicle` B）

- 检测只在兼容层：`Compat.VehicleSupport()` / `Compat.InVehicle(unit)`，按 `UnitHasVehicleUI` → `UnitInVehicle` →
  `UnitUsingVehicle` 级联降级；本端三条 API 全无时 `caps.VehicleAPI=false`，`Core/Vehicle.lua` 不注册载具事件，按"不在载具"处理。
- 三档 `db.vehicleMode`：`autoOff`（默认，进载具即休眠）/ `keep`（保持本职循环）/ `custom`（载具循环）。
  载具内可手动切档（面板 `/hgd vehicle autoOff|keep|custom`）；切档只写存档 + 重算休眠，**不施法、不选目标**。
- 休眠只用一个标记 `Executor._vehiclePaused`：`updateRecommend` 在 APL 求值**之前**按"关闭插件"同一口径清载荷并返回，
  `UI.applyHudVisibility` 按 `Vehicle.hidesHud()` 隐藏信息带，`Executor.clickGate` 返回 `S20_载具暂停` 吞掉推荐按键。
  不写 `db.enabled`、不重建安全按钮/键位 → 出载具只清标记，**原来关着的不会被打开**，也不需要 `/reload`。
- 轻量提示是 `Core/Vehicle.lua` 自己的一行 FontString（HUD 隐藏时仍可见），文案：`载具战：插件已暂停` /
  `载具循环：未配置（不推荐，不回落本职循环）` / `载具循环：<技能名>`。
- 载具循环槽 = `HuaGuDuo.APLs.VEHICLE.DEFAULT`（注册键 `VEHICLE:DEFAULT`），复用 `APLImporter` 的导入/持久化/选择链路与
  `db.importedAPLs`；**不内置任何载具循环**（仓库没有可离线验证的奥杜尔载具技能数据），未配置时明确显示"未配置"。
- `custom` 档**只提示、不代打**：安全按钮的动作行仍属于本职 APL，载具内重新注入需要重建受保护帧（本轮红线禁止），
  因此载具循环走独立提示行，推荐按键在 `custom` 与 `autoOff` 下都被吞掉（`keep` 不吞）。

### 11.9 纯色底贴图画法（2027-01-02 实机纯绿回归）

- **规则**：纯色底一律 `SetTexture("Interface\\Buttons\\WHITE8X8")` + `SetVertexColor(r, g, b, a)`；
  禁止 `SetTexture(r, g, b, a)`。后者在当前客户端被当成"贴图路径缺失"，回退成**纯绿方块**
  （实机现象：整个设置面板背景变绿，文字与控件仍在）。文件贴图（路径字符串/图标函数返回值）不受影响。
- **动态变色不变**：hover/选中/主题色仍逐处 `SetVertexColor` 重设，只是贴图恒为同一张白块。
- **门禁**：`tools/check_texture_literal.py`（接入 `tools/gates.sh` 第 14 组）扫描产品代码
  （根 `*.lua` + `Core/`、`UI/`、`Data/`、`APL/`），`SetTexture(` 后跟数字或 `cv(` 即失败；
  注释里的说明不算（先剥注释再扫）。`--negative all` 覆盖"字面量 / `cv(` / 小数"三种注入与合法用法对照。

## 12. 四职责布局（Adaptive HUD P1，2027-01-02）

> 只做 P1：**职责声明 + 槽位模板 + classic 默认不变**。P1 不改推荐链路、不新增 `OnUpdate`、不升
> `CONFIG_VERSION`，`APL/**`、`Core/Engine.lua`、`Core/Executor.lua`、`Libs/**` 一行不动。

### 12.1 `Data/SpecRole.lua`（纯数据 + 单一解析函数）

| 项 | 契约 |
| --- | --- |
| 键 | `CLASS:SPEC`（与 `HuaGuDuo.APL.key` 同口径），全仓并集 **34 键**：熊猫人 34（超集）/ 泰坦 30 / TBC 27 / 经典旧世 20 |
| 条目 | `{ role, resource, trackedAuras, confidence }`；`role ∈ healer/tank/ranged/melee` |
| `resource` | `{ default = "<所有端一致的资源>", MOP = "<熊猫人覆盖>", … }`，只声明"存在什么资源"，不推断数值 |
| `trackedAuras` | 只登记"已确认要展示"的光环；**P1 全部为空表**（空表 = 不展示，未声明即不显示，不填猜测） |
| `confidence` | `declared`（声明表显式声明）/ `inferred` / `unavailable`（保留位）；P1 全部 `declared` |
| 解析 | `SpecRole.resolve(key) -> role, source, entry`：**玩家覆盖 `db.hudRoleOverride[key]` > 声明表 > `nil`**；`source ∈ override/declared/nil` |
| 非法覆盖 | 覆盖值拼错/未知职责一律当没写（回落声明表），不因一个错字把布局降级成通用 |
| 端差异 | 只落在 `resource` 的 flavor 键与 `SpecRole.resourceFor(key, flavor)`；不出现任何客户端探测标识 |
| 红线 | **不做自动职责判定**：`DRUID:FERAL`（猫/熊同 token）默认 `melee`，熊德只能由玩家覆盖成 `tank`；声明表不读形态/角色 API |

职责分布（34 键）：healer 6 / tank 5 / ranged 12 / melee 11。

### 12.2 `UI/HudLayout.lua`（布局管理器）

| 项 | 契约 |
| --- | --- |
| `template(role)` | 返回槽位模板副本；`role=nil` 或未知 → `generic`（只有 `core`），**不报错、不推测** |
| healer | `core + party + resource`、`secondaryMax=0`（治疗队伍列独立成组，不吃 `core` 名额） |
| tank | `self + target + defensive`（`self/target` 属 `core` 组，`defensive` 属 `aux` 组） |
| ranged | `core + secondary + resource + targetRow`、`secondaryMax=2` |
| melee | `core` 与 `resource` **同组** + `secondary`、`secondaryMax=1` |
| `p0Template([geom])` | P0 三槽描述符：`left/center/right`，中心锚面板中心、两侧以中心槽左右边为基准各留 `gap`，尺寸取 `UI.lua` 的 `hudMetrics`（**几何唯一来源**，不在本文件复制常量） |
| `apply(mode[, geom])` | `classic`（默认）→ 只回 P0 描述符，**不建 Frame、不注册事件**，并恢复三槽显示/隐藏目标行；`auto` → 解析职责、落 `state`，几何仍由 `UI.layoutHud` 传入 |
| `roleGeom(role, metrics)` | 纯计算：面板尺寸 + 各元素锚点/尺寸，全部由 P0 的 `slot/side/gap/pad/scale` 派生（不写死像素） |
| `layoutRole()` / `reapply()` | 把 `roleGeom` 的结果落到**已有 frame**（三槽/资源带/施法条/GCD 圈/待机字/安全按钮/目标行/队伍列）：只改锚点、尺寸、显隐；`reapply` 在 classic 直接返回 |
| `restoreClassic()` | 切回 classic 时恢复三槽显示、清空并隐藏目标行（auto 专属元素不留残留） |
| `targetRow()` | ranged/tank 的目标状态行（`名字 + 生命%`）；无目标/读不到血量就隐藏，不编造 |
| `state()` | `{ mode, role, source, key, templateId, party }`（只读审计口） |
| `partyOn()` | 队伍列应可见 = `auto` + `role=healer` + `hudShown` + 信息带已挂载 + `groupKind ∈ party/raid` |
| `report()` | `/hgd hudstats` 追加两行：`职责=… 来源=override|declared|nil 布局=… 模板=… 槽位=…`、队伍列状态 |
| classic 一致性 | `hudRoleLayout="classic"` 时布局输出与 P0 **逐项相等**（槽位名/尺寸/锚点），由 `ui_smoke §16.5` 用 P0 活 frame 现算对拍 |

### 12.3 治疗队伍列（新的性能热点，按简报口径收）

- **只在"小队/团队 + HUD 可见 + `auto` + `healer`"注册 `UNIT_HEALTH`**：单人、HUD 隐藏、`classic` 三种情况都不订阅事件；
  注册/注销只发生在 `hud.party` 模块的 `Show/Hide`（复用调度层的显隐与隐藏不空转规则）。
- **0.2s 合并**：`UNIT_HEALTH` 只在"距上次重绘 ≥0.2s"时重绘，窗口内事件只累计（`skipped` 可读），**不引入任何 `OnUpdate`**。
- **单元格只 `Ensure` 一次**：按 `groupKind` 分档取成员数（小队 ≤5 / 团队 ≤10），只追加缺的 FontString，之后全部复用；
  新建的 Frame/区域计入 `HudManager.stats.frames/regions`。
- **只显示状态、不给建议**：`名字 + 生命百分比`；血量读不到时只写名字，**不编造百分比**；不做"该治疗谁"的推断（红线）。
- 密度口径：`densities = { "standard", "assist" }`（极简密度不显示队伍列）。
- **位置（以实现为准）**：`auto`+`healer` 时是**面板内右侧窄列** —— 锚在面板 `RIGHT`，向内缩一个留白
  （`RIGHT → panel RIGHT, dx = -pad`），宽度 `150×scale`，由治疗计划写入 `state.partyAnchor` 后交 `layoutParty` 摆放；
  没有计划锚点时（其它职责/非 auto）才退回「贴信息带左侧」（`RIGHT → host LEFT, -8`）。缩放跟随 `db.scale`。
- **与设计 §4.1 的差异**：设计写的是「信息带侧边列」，实现把它放进了面板内部（面板因此变宽，整块仍可拖动/锁定）。
  两者都不遮中央视野，但「面板内 / 面板外」的观感取舍**留给实机确认**，本轮不擅自改方向。

### 12.4 设置项（两处新增，只加不改）

| 键 | 类型/组 | 默认 | 说明 |
| --- | --- | --- | --- |
| `hudRoleLayout` | enum `classic/auto`，`group="setting"`，`page=2`，`spage=3` | `classic` | 职责布局：`classic`=保持 P0 三槽（**默认即 P0 行为**，配置级回退）；`auto`=按职责选模板。进设置串、参与分区/全量重置 |
| `hudRoleOverride` | map，`group="spec"`，`page=2` | `{}` | `CLASS:SPEC → role` 玩家覆盖；**不进设置串、不参与恢复默认**（避免导出串带走跨端临时覆盖、避免一键重置误清熊德覆盖） |

- 面板控件：**只在 HUD 页"密度"分区追加一行**（`addEnum(3, …, "hudRoleLayout", "密度")`，标签是「职责布局」）：
  不重排 `PAGES`、不改 `legacyPageMap`、不改折叠结构、不新增页面。
- `EFFECT.hudRoleLayout` = `HudManager.refresh(true)` + `UI.layoutHud()`（与 `hudDensity` 同一出口，切换即时生效）。
- 注册表三处一致由 `ui_smoke §16.6` 断言：`SETTINGS.keys`（enum/默认值/分组/`spage`）、`applyDefaults` 逐键默认、
  导出键集（含 `hudRoleLayout`、不含 `hudRoleOverride`）与恢复默认键集。
  新增键使 `S6.resetScope()` 的计数从 36/27 变为 **37/28**，`ui_smoke §12.15` 的硬编码对拍已同步。

### 12.5 装载与纪律

- 5 个 TOC **同一提交**登记：`Data\SpecRole.lua` 紧接 `Data\HealSpells.lua` 之后；
  `UI\HudLayout.lua` 紧接 `UI\HudManager.lua` 之后（满足 `check_toc.py` 规则 6/8：`Executor` 先于 `UI`，共享段逐行一致）。
- 两个新文件不含任何客户端探测标识；`tools/ui_smoke.lua` 的 `scanFiles` 已纳入两文件，`§11.1` 的 `db.` 键扫描覆盖新代码。
- 文档读数同步：`docs/release/compatibility-matrix.md` 的「TOC 内 .lua」列与包体文件数按现算值更新
  （43 / 50 / 53 / 57 / 134，包体 **153 文件** = 134 lua + 12 tga + 5 TOC + 2 合规物）。

### 12.6 测试与回退

- 离线断言 `tools/ui_smoke.lua §16`（四端 + 兜底 TOC 全绿）：34 键完整性（含"删一个键必须报缺"的负向对照）、
  条目字段与按 flavor 资源、解析优先级、四套模板槽位两两不同、`role=nil → generic`、
  classic 与 P0 活 frame 逐项一致（含"healer 模板必须通不过比较"的负向对照）、注册表三处一致、
  5 TOC 各登记一次、新文件无探测标识、队伍列只在队伍且可见时订阅事件 + 0.2s 合并 + 单元格只 Ensure 一次。
- 回退：① 配置级 `hudRoleLayout="classic"` 立即回到 P0 行为（不需改代码）；② 代码级
  `Data/SpecRole.lua` + `UI/HudLayout.lua` 可单独 revert（不被其它模块依赖，UI.lua 侧只有一个 `if` 调用点）。

### 12.7 auto 模式的实际布局（2027-01-02 补完：从"声明"到"摆位"）

> §12.2 的模板若只停在"槽位清单"，auto 下仍是 P0 的一套 3 槽 = 四职责没生效。
> 本节把四套布局的**实际几何**也纳入契约（离线可断言：`ui_smoke §17`）。

| 职责 | 面板 | 核心槽 | 资源带 | 施法条 | 目标行 | 队伍列 | 次级槽 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| healer | 宽 = 槽 + 队伍列 + 3×留白 | 贴左，1.0 槽 | 核心正上方 | 核心正下方 | 无 | **面板内右侧竖列** | 不显示 |
| tank | 窄 = 1.2 槽 + 2×留白 | 贴底，**1.2 槽** | 核心正上方 | 核心正下方 | **贴顶** | 无 | 不显示 |
| ranged | 宽 = 信息带宽 | 居中（下移让出目标行/资源） | 目标行其下 | 贴底 | **贴顶** | 无 | 左右各 1（0.75 侧） |
| melee | 槽 + 2 侧 + 3×间距 | 居中偏左 | **紧贴核心右侧（同组相邻）** | 核心正下方 | 无 | 无 | 只右侧 1 |
| generic | 宽 = 信息带宽 | 居中 | 贴顶 | 贴底 | 无 | 无 | 不显示 |

- **稳定槽位**：所有锚点都是绝对锚点（不是流式排布），模块显隐/临时提示出现不会推动槽位（§17.6）；
  切职责时不用到的侧槽一律 `ClearAllPoints + Hide`，目标行清文本后隐藏（§17.3 无残留）。
- **classic 恒等**：`reapply` 在 classic 直接返回，锚点/尺寸仍由 `layoutResBars` 原路径给出；
  `apply("classic")` 只负责把"被 auto 改过的显隐"恢复（三槽 Show、目标行 Hide），
  面板与三槽尺寸回到 P0（§17.5），与 §16.5 的"逐项一致"并存。
- **Frame 计数**：目标行与队伍列都是 Ensure 一次复用，连续 refresh 不增长（§17.7）；
  不新增任何 `OnUpdate`（§17.8）。
- **受保护帧**：安全按钮只在非战斗时重锚（战斗中沿用上一次锚点），避免 taint。
- **切专精即时重算**：`auto` 下只有 `HudLayout` 自己建的一个监听帧（`Ensure` 一次）订阅既有事件
  `SPELLS_CHANGED` / `CHARACTER_POINTS_CHANGED`（四端都存在的事件；注册失败也只是少一个触发口，用 pcall 兜住），键变了才重排一次（同键重复触发直接返回）；
  这是事件回调、**不是逐帧回调**；`classic` 下不建这个帧、不注册任何事件（§16.5d 仍成立）。
- **auto → classic 的回退口径（P1 nit 补齐）**：从 `auto` 切回 `classic` 时，已经建好的监听帧**不销毁**
  （销毁/重注册受保护事件只会引入 taint 风险），而是让 `handleSpecChanged` 在 `mode ~= auto` 时直接返回：
  等价于"不订阅任何布局重排"，`classic` 下的职责/几何/队伍列都不受这些事件影响；再次切回 `auto` 复用同一个帧，
  不额外增加 Frame 计数。所以"classic 不建帧"只对"从启动就是 classic"成立，运行期回退是"帧在但不响应"。
- **目标行「无残留」的口径**：切走职责时只清文本并隐藏（`SetText` 空 + `Hide`），**区域本身保留**（一个 FontString），
  不销毁、不重建 —— 准确说法是「视觉无残留、保留一个隐藏区域」，Frame/区域计数不随切职责增长（§17.7）。

---

## 13. 动态状态 S0–S4（Adaptive HUD P2，2027-01-02）

> 本节是 P2 的对外口径：**哪些状态、状态由谁判定、模块怎么被挡、缺数据时显示什么**。
> 实现落在 `Core/HudData.lua`（状态判定 + 单位快照）、`UI/HudManager.lua`（策略/能力门/审计口）、
> `UI/HudPanels.lua`（动态状态行）、`Data/SpecRole.lua`（trackedAuras 声明）。
> 断言在 `tools/ui_smoke.lua §18`（四端全绿），负向注入点见 §13.7。

### 13.1 五态语义（唯一真源：`HudData.stateRef`）

| 档位 | 触发条件（可靠读数，按优先级） | 显示口径 |
| --- | --- | --- |
| **S4** 数据不可用 | 模块声明的 `caps` 有一项不可用（**模块级**判定，不是整条 HUD 级） | 隐藏**该模块**并标记（`stateOf(id)=="S4"`）；**不显示 0 值，也不保留上一次的值**；其余模块与宿主面板保持 |
| **S0** 非战斗 | `combat=false`、战斗状态判不出（`code=combat-unknown`，按非战斗口径处理）或玩家自己死亡 | 保留推荐（`hud.band`）与常驻项（`hud.cast`/`hud.resource`），只隐藏目标依赖（`hud.aux`/`hud.target`/`hud.aura`/`hud.party`）与临时提示（`hud.temp`） |
| **S1** 普通战斗 | 战斗中且无关注触发 | 极简组合，回到既有的密度/组限额口径 |
| **S2** 需关注 | 战斗中且（多目标 ≥3 / 目标已死 / 声明过的追踪光环命中） | 只突出影响当前决策的资源/光环/目标态（`hud.target`/`hud.aura` 只在 S2 出现），**不放大整体**（面板尺寸不变） |
| **S3** 紧急 | 战斗中且自身生命进入危险滞回（<35% 进 / ≥45% 出） | 只突出触发模块：活跃集合 = `{hud.temp}`（P0 紧急提示层） |

- 战斗状态判不出时**按非战斗（S0）处理**（`code=combat-unknown`）：读不到战斗标志就把整条 HUD 判成"数据不可用"
  等于用不可用冒充结论；S0 只是收起目标依赖与临时提示，推荐与常驻项仍在，各模块自己的能力门照旧独立判 S4。
- 状态由 `HudData.computeLevel()` 一处判定，`HudManager` 只读，不自己算；档位变化进 `stateRef.rev`，
  并触发一次 `HudManager.refresh`（`kinds.state`）。
- 多目标/危险带滞回（`MULTI_IN/OUT=3/2`、`DANGER_IN/OUT=35/45`），避免阈值抖动。
- 不做仇恨/距离/换坦/治疗目标推断/PVP 预测；没有证据就不进 S2/S3（判不出 = 不下结论）。

### 13.2 模块状态策略（`HudManager.STATE_DEFAULT` / 注册时的 `states`）

```lua
["hud.band"]     = { s0=true,  s1=true,  s2=true,  s3=false }  -- 推荐
["hud.cast"]     = { s0=true,  s1=true,  s2=true,  s3=false }  -- 常驻: 施法条
["hud.resource"] = { s0=true,  s1=true,  s2=true,  s3=false }  -- 常驻: 职业资源
["hud.aux"]      = { s0=false, s1=true,  s2=true,  s3=false }  -- 状态行(目标/多目标/危险)
["hud.party"]    = { s0=false, s1=true,  s2=true,  s3=false }  -- 治疗队伍列
["hud.target"]   = { s0=false, s1=true,  s2=true,  s3=false }  -- 目标状态行(见 13.4)
["hud.aura"]     = { s0=false, s1=false, s2=true,  s3=false }  -- 追踪光环行
["hud.temp"]     = { s0=false, s1=true,  s2=true,  s3=true, s4=true }  -- 紧急提示层(就是 S3 的触发模块)
```

- **面板归属（D1 修复）**：`hud.band` 只表示"信息带里的推荐内容"，**不再负责宿主面板的显隐**；
  面板显隐的唯一所有者是可见性层（`HudManager.applyHostVisible`，由 `setHudShown`/暂停态/生死驱动），
  `hudFade` 只改 alpha。任何状态（含 S0/S3/S4）都**不得** `panel:Hide()`：
  - S0：推荐内容**照常绘制**、只收起目标依赖行 → 面板与常驻项仍在，脱战渐隐后悬停能唤回（alpha→1）
    且唤回后看得见推荐本体（实机修复：上一版 S0 清空槽位，脱战悬停就是空面板）；
  - S3：`hud.temp` 是面板内 FontString，父面板可见才谈得上"突出触发模块"；
  - S4：只藏受影响模块，其余模块与面板保持（不再"全黑"）。
- **推荐内容的绘制门（R1）**：`UI.lua` 的 `bandApply()` 在每次重绘前都要问
  `HudManager.bandContentAllowed()`（暂停/隐藏/状态策略不通过/能力缺失 → false），false 时同拍清空槽位。
  原因：`updateDisplay` 每 0.05s 直接调 `bandApply`，不问状态就会把 S3 刚清掉的槽位按 Executor 当前推荐
  重新填满（S3 与"血量偏低"并列显示）。**S0 不在抑制范围内**：脱战必须照常画推荐（见 13.1/13.8）。
  该查询只读、无缓存、不改状态；离开 S3 后由同一函数自然恢复 S1/S2 绘制。
- 注册方可用 `states` 覆盖；表里没有、也没显式声明的模块（例如冒烟里的临时测试模块）**不受状态机影响**，
  旧行为零变化。缺 `s4` 按 `false` 处理。
- S2 下"决策相关模块"不受总限额挤压（`limit = max(LIMIT[d], 决策模块数)`），保证"突出决策信息"不被挤掉。
- 分组限额新增 `target=1`、`aura=1` 两组（既有四组的顺序与格式不变）。

### 13.3 能力门（S4）与"不显示陈旧值"

- 模块注册时可声明 `caps = { "UnitHealth", "UnitHealthMax" }` 这类接口名；`HudData.capabilities()` 里
  对应项非 `true` 即判不可用 → 该模块 `stateOf(id)=="S4"`、**不进活跃集合**、`Hide` 时 `ctx.s4=true`。
- `ctx.s4=true` 的铁律：**立即清空**（文本清空 + 隐藏 + alpha 归 1），**不走淡出**；
  淡出只用于"状态切换退出"（如 S2→S1），且必须由 `hideBy` 区分：
  - `hideBy="s4"`：能力缺失 → 立即清空；
  - `hideBy="cond"`：内容本身没了（光环消失/目标没了）→ 立即清空；
  - `hideBy="suspend"`：整条 HUD 隐藏/死亡 → 立即清空（看不见的东西不该留文本）；
  - `hideBy="state"`：纯状态切换 → 0.15s 淡出后清空。
- `HudManager.effectiveCond(id)` 返回 `ok, reason`（`reason` 为能力名时代表 S4），供 `/hgd hudstats` 与离线断言使用。

### 13.4 单位事件与合并窗口（`Core/HudData.lua`）

- 事件：`UNIT_HEALTH` / `UNIT_AURA` / `UNIT_POWER_UPDATE` / `UNIT_CONNECTION`。
- **只收 `player` / `target`**（团队 25 人的逐成员事件交给治疗队伍列自己的 0.2s 节流，不在这里放大成本）；其它单位只记 `unitStats.ignored`。
- 合并窗口 **0.15s**（方案 §5.3 要求 0.1–0.2s），复用 P0 的 `debounce` 自停帧（`SetScript("OnUpdate")` 全文件仍只有 1 处），
  窗口内多次事件只提交一次快照：`unitStats.events` 计数、`unitStats.commits` 只 +1。
- **注册路径（不赌 API）**：先试 `RegisterUnitEvent(ev, "player", "target")`，并用 `IsEventRegistered` **复核真的注册上了**；
  任一事件注册不上就整组退回 `RegisterEvent` + OnEvent 内单位过滤（语义相同）。当前路径写在 `unitStats.mode`
  （`"unit"` / `"event"`）与 `HudData.unitRegisterMode()`，`ui_smoke §18.13i` 断言"路径与真实注册状态一致"。
  离线侧：`tools/ui_smoke.lua` 的 mock **补了 `RegisterUnitEvent` 桩**（记录单位过滤 + `fireEvent` 尊重过滤），
  所以 `mode` 实测为 `unit`（主路径被真实覆盖），event 回落只在帧确实不支持时出现，不再只测回落。
  客户端侧依据：`Core/Executor.lua` 的 `stateEvt` 在四端共享代码里已无条件调用 `RegisterUnitEvent`（四端都提供该接口），
  但帧对象/离线桩是否落地必须实测，所以仍保留探测与回退。
- **注册时机**：`HudManager.refresh` 每拍按可见性调 `HudData.setUnitEvents(可见 且 未暂停)`；
  隐藏/死亡即注销（`unitEventsOn()==false`），审计口 `mergeActive()`。
- 单位快照字段（全部"取不到 = nil(未知)"，不用 0 冒充）：
  `scene.targetHpPct` / `powerPct` / `targetConnected` / `auraHits` / `auraTracked` / `auraList` / `unitRev`。
- **换目标 / 脱战归零**：丢目标即清 `targetHpPct`/`targetConnected`/`multi*`；脱战（`PLAYER_REGEN_ENABLED`）
  再清 `danger`/`moving`/`hpPct`/`targetHpPct`/`targetConnected`；`aura*` 与 `powerPct` **同拍重算**
  （光环挂在玩家身上、资源脱战照常可读）：`clearDynamic` 先清、随后的 `commitUnits` 在同一拍重新扫描并覆盖，
  所以"脱战后 `auraHits` 为 nil"只发生在**未声明追踪光环或扫描口缺失**时，不是"脱战一律清零"。

### 13.5 trackedAuras（`Data/SpecRole.lua`）

- 结构：`byKey[key].trackedAuras = { { name = "法术连击", minCount = 1 }, ... }`；取用口 `SpecRole.trackedFor(key)`
  （未声明/空表返回 `nil`），审计口 `SpecRole.trackedKeys()`。
- **依据唯一**：只允许登记 `Data/BurstPolicy.lua` 的 `SELF_PROC` 里同一专精已有的名字与层数门槛；
  `ui_smoke §18.10b` 逐条反查源码块，编造即红。`SELF_PROC` 未登记的专精一律空表。
- 空表 = **不扫描、不显示**：`scene.auraHits=nil` 且 `auraTracked=0`（"没扫" ≠ "确认为 0"）。
- 光环只用于 S2 判定与展示，**不参与推荐/施法判定**。

### 13.6 动态状态行（`UI/HudPanels.lua`）

| 模块 | 内容 | 出现条件 | 退出方式 |
| --- | --- | --- | --- |
| `hud.target` | `目标 <名字> <生命%>`（`%` 取自 `scene.targetHpPct`，单一真源） | 有有效目标 + `caps` 齐 + （职责布局要目标行 或 当前 S2） | 状态切换淡出；S4/内容消失立即清空 |
| `hud.aura` | 声明过的命中光环（带层数，`· ` 分隔） | `auraTracked>0` 且 `#auraList>0` 且 S2 | 同上 |

- **宿主面板**：`hud.target`/`hud.aura` 都是面板内 FontString，面板显隐由可见性层决定（见 13.2 面板归属）；
  S4 只清本行内容，不动面板。
- 行元素各 `Ensure` 一次复用（`stats.frames/regions` 不随刷新增长），默认贴信息带下方；
  职责布局要目标行时由 `HudLayout.layoutRole` 调 `HudPanels.placeTarget(spec, env)` 摆位，
  **显隐仍由本文件的模块条件决定**（单一所有者，避免两处各画一行）。
- 淡出帧一个、用后自停（`fadeActive()` / `pendingFades()` / `fadeTick(dt)` 审计口）。
- `/hgd hudstats` 追加两行：`状态=Sx(code) 单位事件=… 合并=… 快照版=… S4=…` 与 `行: 目标=…(…)/光环=…(…)`。

### 13.7 断言与负向注入点（`tools/ui_smoke.lua §18`）

- 18.1 S0 / 18.2 S1 / 18.3 S2 / 18.4 S3 / 18.5 S4：每态一组"构造场景 → 断言活跃模块集合"；
- 18.6 换目标/脱战动态量归零；18.7 无新增常驻 OnUpdate（采样/合并/淡出三帧空闲即停）；
- 18.8 单模块抛异常只计数、其它模块仍显示；18.9 trackedAuras 未声明不显示；18.10 每条声明都有仓库依据；
- 18.11 光环命中进 S2 且行有内容；18.12 状态切换不推动槽位；18.13 合并窗口 4 事件 → 1 次提交 + 隐藏即注销；
  18.14 S4 立即清空、不出 0%。
- 18.20/20a–20e（R1）：S0 连续跑 3 拍 0.05s 显示循环后**推荐槽位仍有内容**，且悬停唤回（alpha→1）后推荐可见
  （18.20 / 18.20b / 18.20b2）；S3 下推荐变化后仍只有 `hud.temp` 且槽位为空（18.20c）；
  S1/S2 绘制不受影响（离开 S3 能正常恢复）。
- 18.15 `hud.band.Hide/Show` 不得改变宿主面板显隐（D1 根因，直接打模块出口）；18.15c S0 结束后面板仍可见；
  18.16 S0 悬停唤回（alpha→1 且面板可见）+ `hudFade=off` 时同样可见；18.17 S3 的 `hud.temp` 真的可见（父面板 + 行）；
  18.18 S4 只藏受影响模块、面板不全黑；18.13i 单位事件注册路径与真实注册状态一致。
- **负向注入**：① 让 S3 放行全部模块 → 18.4b 必须翻红；② 让 `hud.target` 在 `caps` 缺失时保留上一次文本
  → 18.5e/18.14 必须翻红；③ 把 `hud.band.Hide` 改回 `panel:Hide()`（D1 原状）→ 18.15 必须翻红；
  ④ 去掉 `bandApply` 里的状态抑制（R1 原状）→ 18.20c（S3 槽位）必须翻红。
  四条都已在 2027-01-02 实跑验证（见 `HGD-P2-EVIDENCE.md`）。

### 13.8 已知取舍（待实机确认）

- **S0 与 hudFade 的关系（D1 + 实机修复后）**：S0 既不隐藏面板，也不清空推荐 —— S0 只收起目标依赖行，
  推荐（`hud.band`）与常驻项（施法条/职业资源）照常绘制；脱战后整条按 `hudFade` 渐隐到 alpha 0，
  悬停（或 `hudFade=off`）立即唤回，唤回后看到的是**有推荐的完整信息带**，与 P0 的"脱战渐隐 + 悬停唤回"叠加。
  历史两处缺陷均已修正：D1 的"脱战整条 HUD 收起"、以及 S0 把 `hud.band` 一起关掉导致"悬停唤回是空面板"。
- **`hud.temp` 在 S0 不显示**：临时提示层是战斗中的紧急信息（S1–S4），脱战不占屏。
- **S3 只留 `hud.temp`**：紧急时推荐本体让位（按"只突出触发模块"的字面口径）。若实机觉得低血时仍要看推荐，
  由用户确认后把 `hud.band` 的 `s3` 改回 `true`（一行数据改动，断言 18.4b/18.4c 需同步）。
- **S1↔S2 的"突出"只到显隐为止**：S2 只让目标/光环行出现，不改面板尺寸、不加装饰（§18.3d 锁住"不放大整体"）。
  若实机希望更强的视觉差异（例如目标行加粗/换色），需要用户确认后再加，本轮不加装饰性内容。

---

## 14. 版本化配置档（Adaptive HUD P3，2027-01-02）

> 本节是 P3 的对外口径：**配置档长什么样、怎么校验、什么时候落盘、模块开关谁生效**。
> 实现落在 `Core/HudProfile.lua`（解析/校验/映射/预览/应用）、`UI/Settings6.lua`（HUD 页追加行）、
> `UI/UI.lua`（键注册 + `/hgd profile`）、`UI/HudManager.lua`（开关门）。
> 断言在 `tools/ui_smoke.lua §19`（四端全绿），负向注入点见 §14.8。

### 14.1 profile 结构与扁平 `db.*` 的映射

```lua
profile = {
  version  = 1,                       -- 配置档格式版本（HudProfile.VERSION，独立于 CONFIG_VERSION）
  density  = "minimal",               -- → db.hudDensity
  adaptive = true,                    -- → db.hudAutoAdapt
  global = {
    roleLayout = "classic",           -- → db.hudRoleLayout
    scale      = 1,                   -- → db.scale
    sideScale  = 0.75,                -- → db.hudSideScale
    alpha      = 1,                   -- → db.hudAlpha
    modules    = { ["hud.aura"] = false },  -- → db.hudModules["*"]（只存关闭项）
  },
  roles = { ["DRUID:FERAL"] = "tank" },     -- → db.hudRoleOverride
  specs = { ["MAGE:FIRE"] = { modules = { ["hud.cast"] = false } } },  -- → db.hudModules["MAGE:FIRE"]
}
```

| profile 字段 | 扁平存档键 | 类型 | 校验来源 |
| --- | --- | --- | --- |
| `version` | 不落扁平键（写入 `db.hudProfile.version` 版本戳） | num | `HudProfile.VERSION`（严格相等） |
| `density` | `db.hudDensity` | enum | `UI.SETTINGS.keys` 的 `hudDensity.enum` |
| `adaptive` | `db.hudAutoAdapt` | bool | —（只认 `true`/`false`） |
| `global.roleLayout` | `db.hudRoleLayout` | enum | 注册表 `hudRoleLayout.enum` |
| `global.scale` | `db.scale` | num | 注册表 `scale.min/max`（0.5–3.0） |
| `global.sideScale` | `db.hudSideScale` | num | 注册表 `hudSideScale.min/max`（0.5–1.0） |
| `global.alpha` | `db.hudAlpha` | num | 注册表 `hudAlpha.min/max`（0.3–1.0） |
| `global.modules` | `db.hudModules["*"]` | map | `HudProfile.MODULES`（`hud.band/resource/cast/target/aura/party`） |
| `roles` | `db.hudRoleOverride` | map | 键必须是 `Data/SpecRole` 已声明的专精；值 ∈ `SpecRole.ROLES` |
| `specs` | `db.hudModules["CLASS:SPEC"]` | map | 同上专精键 + 同一份模块白名单 |

- **双向映射的唯一实现**：`HudProfile.capture(db)`（读存档 → profile）与 `HudProfile.apply(profile, db)`
  （profile → 扁平键）。别处不得再抄一份字段表（`ui_smoke §19.8` 用 `capture → serialize → parse → apply`
  往返一致锁死）。
- **模块开关是"关闭清单"**：只存 `false`，未列出 = 开启；`true` 在落盘时被规范化掉（不堆冗余键）。
  按专精块同样是关闭清单，且**不覆盖全局关闭**（全局关 = 整体关），避免两个方向互相翻。
- **`db.hudProfile` 是版本戳不是真源**：`{ version, scheme="HGDP1", appliedAt, fields }`，
  只做审计与"最近一次应用"展示；扁平 `db.*` 永远是唯一真源。

### 14.2 串格式（纯文本，不执行 Lua）

`HudProfile.serialize(profile)` 输出单行 k=v，首 token 固定为格式头：

```
HGDP1 ver=1 density=minimal adaptive=true roleLayout=classic scale=1 sideScale=0.75 alpha=1 modules.clear=1 roles.clear=1 specs.clear=1
```

- 键字符集 `[%w_:%.%-]`；模块/专精块用点号路径：`modules.<id>`、`roles.<CLASS:SPEC>`、
  `specs.<CLASS:SPEC>.modules.<id>`；`modules.clear` / `roles.clear` / `specs.clear` 表示"这份快照里该块为空"
  （保证"清空"也能往返）。
- **全文件不出现 `loadstring`/`loadfile`/`load`/`dofile`**，串只做 `gmatch`/`match` 解析；
  含 Lua 片段（如 `evil=os.exit(9)`）只会被当作未知字段忽略，不会被执行（`§19.4`）。
- 无 `HGDP1` 头的串直接拒绝（`reason="format"`）；长度上限 `HudProfile.MAX_LEN=32768`。
  上限必须容得下自家最坏导出：6 模块 × 35 专精全关约 **9.7k～10k 字**，旧值 4096 会把自家导出
  以 `too-long` 拒掉（P3 复验 D1）；超过上限仍按 `reason="too-long"` 拒绝（`§19.11d`）。

### 14.3 校验与拒绝口径

| 情形 | 行为 | 报告字段 |
| --- | --- | --- |
| `ver` ≠ `HudProfile.VERSION`（含缺失） | **整份拒绝**，一个字段都不写，版本戳也不动 | `reason="version"` |
| 未知字段 / 未知模块 id / 未声明专精键 | 忽略，不报错、不落盘 | `ignored[]` |
| 数值超界 | **限幅**到注册表 `min/max` | `clamped[]` |
| 非法枚举 / 非法角色值 | 该字段不落盘（保留原值），其余字段照常 | `rejected[]` |
| bool 非 `true/false` | 该字段拒绝 | `rejected[]` |

- `ui_smoke §19.1` 断言"版本不符后原配置逐键不变（含 `db.hudProfile`）"；
  `§19.3` 断言限幅；`§19.3d` 断言非法枚举不落盘；`§19.2` 断言未知字段忽略且合法字段仍生效。
- **报告计数口径**（P3 复验 D2）：`ignored[]`/`rejected[]` 同时包含**解析阶段**（未知键、缺值、
  非数字、非法 bool）与**校验阶段**（未知模块 id、非法专精、非法枚举/角色）的条目；
  `preview`、`stage`、`apply`、`commit` 四个入口同口径（`§19.12`/`§19.12b`），不再静默丢弃。
  `clamped[]` 只记被限幅的字段名。
- 版本策略是**严格相等**：不做"旧版猜着读"的迁移；将来升级要么加转换函数，要么提升 `HudProfile.VERSION`
  并在 `apply` 里显式分支（届时同步本节与 §19）。

### 14.4 预览 / 应用 / 取消

| 入口 | 语义 | 是否写 db |
| --- | --- | --- |
| `HudProfile.preview(str[, db])` | 解析 + 校验 + 与当前存档比对，返回 `{ ok, reason, profile, changes, ignored, rejected, clamped }` | **否** |
| `HudProfile.stage(str[, db])` | 预览并暂存（命令两步式的第一步） | **否** |
| `HudProfile.pending()` / `cancel()` | 查/清暂存（取消 = 不落盘） | 否 |
| `HudProfile.commit([db])` | 把暂存真正写入 | 是 |
| `HudProfile.apply(profile[, db[, pre]])` | 直接应用（版本不符 = `false, reason="version"`）；`pre` 为可选的解析阶段报告，用于让 `apply` 的 `ignored/rejected` 与预览同口径 | 版本通过才写 |

- `changes[]` 每项 `{ key, from, to }`（`key` 为扁平存档键名），UI 用它显示"改了什么"。
- 应用后各入口自行重放运行层：设置面板走 `UI.applyScale/applyHudVisibility/layoutHud` +
  `HudManager.refresh(true)`；`/hgd profile apply` 同一套出口（不复制第二份生效逻辑）。

### 14.5 模块独立开关（谁生效）

- 查询口：`HudProfile.moduleSwitch(id[, db]) → true/false/nil`、`moduleOn(id[, db]) → bool`。
  解析顺序：**按专精块 → 全局 `"*"` → `nil`（没登记，按开启）**；专精键来源与 `HudLayout.currentSpecKey` 相同（`APL.key`）。
- `UI/HudManager.lua` 的 `switchOff(id)` 在 `effectiveCond` 与 `refresh` 的活跃判定里生效，
  优先级**高于**密度门/能力门/状态门（用户显式关闭 = 最高优先级），`stateOf(id)` 会得到 `"off"`。
- **与 R1 重绘门（`bandContentAllowed`）的叠加**：R1 的 0.05s 显示循环（`updateDisplay→bandApply`）
  会问 `HudManager.bandContentAllowed()`；该函数**首行**先查 `switchOff("hud.band")`，
  因此"显式关闭"同样压过重绘门——不会出现"设置里关了、显示循环又把推荐画回来"。
  两套门是**与**关系（全部通过才画），顺序为：显式关闭 → 面板显隐 → 状态门 → 能力门。
  `ui_smoke §19.9d` 在 S1（正常绘制）下显式关闭 `hud.band`，连拍 3 次仍为空且
  `bandContentAllowed=false`，锁死"叠加而不是二选一"。
- 关闭只影响**显示**：推荐计算、按键、施法、APL 全不受影响（组限额与场景签名不变）。
- **紧急提示（`hud.temp`）不提供开关**：按验收口径"低血提示常开"，`HudProfile.MODULES` 故意不含它。

### 14.6 设置面板与命令入口

- `UI/Settings6.lua` 的 **HUD 显示页（第 3 页）**、既有「信息密度与场景」分组**组内**
  （`1128–1134` 行，紧接密度/自适应/职责行之后、`hideAutoAttack` 行之前）追加：
  一条"模块开关"汇总信息行 + 6 个模块开关行（`hud.band/resource/cast/target/aura/party`）+
  「导入配置档」「导出配置档」两个操作行。
  **不新增分组、不重排 `PAGES`、不改折叠结构**（`§19.10b` 源码级断言）。
- 导入是**两步对话框**：1/2 粘贴 → 预览（列变更条数、`ignored/rejected/clamped` 三类条数）；2/2 确认才 `commit`，
  「取消」走 `showDialog` 的 `onCancel` → `HudProfile.cancel()`，一行都不写。
- 命令（加在既有 `/hgd` 体系里，不另开命令）：
  `/hgd profile`（状态）/ `export`（打印串）/ `import <串>`（只预览 + 暂存）/
  `apply`（应用暂存）/ `cancel`（清暂存）。
- 注册表新增两个 map 键：`hudModules`、`hudProfile`（`kind="map"`、`group="internal"`、`spage=3`）。
  非标量**不进平铺设置串**（`/hgd export` 仍只有 `group="setting"` 的标量），
  但参与新面板"恢复全部默认"（清成空表 = 全部开启 / 版本戳清空）。

### 14.7 约束（P3 仍然成立）

- 不改 `APL/**`、`Core/Engine.lua`、`Core/Executor.lua`、`Libs/**`；**不动 `CONFIG_VERSION`（仍为 30）**。
- 不新增常驻 `OnUpdate`（本文件不建帧、不注册事件）；默认布局仍是 `classic`。
- 配置档只写显示配置键，不碰 `Executor` 字段、不施法、不选目标（只推荐不代打）。
- 新增运行文件 `Core\HudProfile.lua` 同步登记 5 个 TOC（紧跟 `Core\HudData.lua`）。

### 14.8 断言与负向注入点（`tools/ui_smoke.lua §19`）

- 19.0 模块/API 存在；19.1 版本不符整份拒绝且保留原配置（含版本戳）+ 预览阶段就拒绝；
  19.2 未知字段忽略且合法字段生效；19.3 限幅 / 非法枚举不落盘；19.4 导入串不执行 Lua（含拒绝路径）；
  19.5 导出键集 == 恢复默认键集 + map 键不进平铺串；19.6 空存档 `applyDefaults` 与注册表默认逐键一致；
  19.7 预览/暂存/取消都不改 db，只有 `commit` 落盘；19.8 导出→导入往返一致（含按专精模块与职责覆盖）；
  19.9 版本戳 + 模块开关真的挡住调度层；19.9d 显式关闭与 R1 重绘门叠加（显式关闭优先）；
  19.10 面板/命令入口与"未重排 PAGES"；
  19.11 全关导出串在 `MAX_LEN` 内且能被自己导入（含 `too-long` 边界）；19.12 未知/非法条目进报告且四入口同口径。
- **负向注入**：① `apply` 忽略 `ver` 不匹配 → 19.1/19.1b/19.1c 必须翻红；
  ② `preview` 顺手写 db → 19.7/19.7b/19.7d/19.7f 必须翻红；③ `MAX_LEN` 退回 4096 → 19.11/19.11b/19.11c 翻红；
  ④ 预览不并入解析阶段报告 → 19.12/19.12c 翻红。四条都已在 2027-01-02 实跑验证（见 `HGD-P3-EVIDENCE.md`）。
