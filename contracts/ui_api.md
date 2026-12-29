# UI 层与引擎数据契约（ui_api）

| 项目 | 内容 |
| --- | --- |
| 契约版本 | c1.0 |
| 状态 | 生效 |
| 适用版本 | HuaGuDuo 4.9.0+，Interface 38002 |
| Owner | 系统架构师（@architect） |
| 实现方 | UI 框架工程师（@ui-framework） |
| 消费方 | 视觉设计师、QA、专精开发（只读） |
| 最后更新 | 2026-12-07 |

## 0. 范围与实现映射

本契约约束「引擎 → UI」的数据供给、HUD 组件注册、刷新频率与状态位，不约束视觉细节。

| 逻辑模块 | 真实实现路径 |
| --- | --- |
| 面板、设置页、主图标、队列、资源条 | `UI/UI.lua` |
| HUD 模块宿主 | `UI/HudModules.lua` |
| 发光库封装 | `UI/Glow.lua` |
| 贴图资源 | `Media/HGD_*.tga`、`Media/HuaGuDuo.tga` |
| 数据来源 | `Core/Executor.lua` 快照 + `Engine.*` 只读接口 |

约定：

- UI 只读引擎，不得调用 APL 回调、不得写 `Executor` 字段。
- UI 不得绕过模块宿主自行新增 `OnUpdate`。
- 新增 UI 数据字段先改本契约。

## 1. 组件注册

### 1.1 `HudModules.Register(id, def)`

```lua
HudModules.Register("hud.mainslot", {
  default = true,
  lockEnabled = true,
  Create = function(host) end,
  Enable = function() end,
  Disable = function() end,
  Layout = function(scale) end,
  Update = function() end,
})
```

- 路径：[UI/HudModules.lua](../UI/HudModules.lua) `Register`。
- 返回 `true` 表示注册成功；重复 id、非表 def、缺任一接口均返回 `false` 且不抛错。
- `Update` 由宿主统一调度，禁止模块内部再建驱动帧。

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `id` | string | 是 | 命名规范 `hud.<区域>.<名称>`，小写，稳定不复用 |
| `def.Create` | function | 是 | 只执行一次；受保护帧创建必须在非战斗 |
| `def.Enable` | function | 是 | 开启时调用，允许重复调用 |
| `def.Disable` | function | 是 | 关闭时调用，必须可重入 |
| `def.Layout` | function(scale) | 是 | 幂等重排，战斗中允许调用 |
| `def.Update` | function | 是 | 0.08s 节拍内执行，必须轻量 |
| `def.default` | boolean | 否 | 缺省开关，默认 `true` |
| `def.lockEnabled` | boolean | 否 | 为 `true` 时不可关闭（主槽必须锁） |

### 1.2 生命周期

```text
加载期: Register(仅登记，不创建帧)
登录/非战斗: Bootstrap → Create → Enable → Layout(scale)
运行期: 每 0.08s UpdateAll；开关切换 SetEnabled
面板隐藏: SetActive(false) → 驱动帧 Hide，彻底停表
面板显示: SetActive(true) → 立即补一拍
战斗中: 只允许 Layout / Update；禁止 Create / Disable 受保护帧重建
```

### 1.3 宿主接口

| 接口 | 返回 | 说明 |
| --- | --- | --- |
| `HudModules.Bootstrap()` | boolean | 非战斗调用；战斗中返回 false |
| `HudModules.UpdateAll()` | 无 | 仅调度已启用且已创建模块，单模块 `pcall` 隔离 |
| `HudModules.LayoutAll(scale)` | 无 | 统一重排 |
| `HudModules.SetActive(on)` | 无 | 显隐门控，隐藏即停表 |
| `HudModules.SetEnabled(id, on)` | boolean | 持久化到 `HuaGuDuoDB.hud.modules[id]` |
| `HudModules.IsRegistered/IsEnabled/IsCreated/IsActive(id)` | boolean | 状态查询 |
| `HudModules.ListModules()` | table | 调试用：id/enabled/created/default |
| `HudModules.ResetToDefaults()` | boolean | 清空持久化开关并重放 |

## 2. 刷新频率

| 对象 | 频率 | 来源 | 约束 |
| --- | --- | --- | --- |
| HUD 模块 `Update` | 0.08s | 宿主驱动帧 | 单模块 ≤ 0.1 ms，全模块 ≤ 0.5 ms |
| 主图标 | 与推荐求值同步 + 0.08s 兜底 | `Executor` 快照 | 不得单独触发 APL 求值 |
| 队列轨 | ≥ 0.5s | `Executor.getRecommendationChain(3)` | 高开销，禁止每拍调用 |
| 资源条 | 面板显示时 `OnUpdate` + 0.08s 门控 | `Engine.manaPct/targetHpPct` | 隐藏时停表 |
| 状态文本（策略页） | 0.25s | 存档字段 | 独立轻量驱动帧 |
| CD 数字 | 0.08s | `GetSpellCooldown` + `Executor.SERVER_CD` | 客户断报时用服务端自跟踪表 |
| 面板布局 | 尺寸/缩放变化时 | `LayoutAll(scale)` | 幂等，战斗中允许 |

禁止：

- 新增第二个 0.08s 级驱动帧。
- 在 `OnUpdate` 中调用 `getRecommendationChain` 或完整 APL。
- 面板隐藏后继续空转。

## 3. 状态位

| 状态位 | 位置 | 类型 | 语义 |
| --- | --- | --- | --- |
| `HuaGuDuoDB.hud.modules[id]` | SavedVariables | boolean | 单模块开关，缺省取 `def.default` |
| `HudModules.IsActive()` | 运行时 | boolean | 面板是否可见、宿主是否调度 |
| `HudModules._lastError` | 运行时 | string \| nil | 最近一次模块错误，调试读 |
| `lastScale` | 宿主内部 | number | 最近一次布局缩放 |
| `Executor.lastSpellID` | 运行时快照 | number | 当前推荐，0 = 无 |
| `Executor.lastIcon` | 运行时快照 | string \| nil | 图标 |
| `Executor.lastMacro` | 运行时快照 | string \| nil | 宏体 |
| `Executor.lastItemSlot` | 运行时快照 | number \| nil | 物品槽 |
| `Executor._lastEvalSpell` | 引擎内部 | number | 最近求值，UI 只读不建议依赖 |
| `HuaGuDuoDB.throttleInterval` | SavedVariables | number，秒 | 求值节流，UI 设置页可写 |
| `HuaGuDuoDB.idleEvalFloor` | SavedVariables | number，秒 | 空闲降频下限 |

状态位变更规则：

- 开关类只经 `SetEnabled` / `ResetToDefaults` 写入，禁止直接改表后不重放。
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
  ├─ 0.08s 宿主节拍 → 各模块 Update：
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
| 模块 `Create` 抛错 | 宿主 `pcall` 捕获，写 `_lastError`，其余模块继续 |
| 模块 `Update` 抛错 | 同上，单次报错不注销模块 |
| 缺贴图 | `probeFile` 探测后回退纯色/默认图标，不报错 |
| 存档缺 `hud` 表 | 惰性创建，不覆盖旧字段 |
| 战斗中开关受保护模块 | `SetEnabled` 返回 false，不排队重试 |
| 缩放到极端值 | `Layout` 钳制最小/最大尺寸，保持可点击 |
| API 缺失（客户端差异） | 特性探测 + 降级，禁止写 `_G` 兜底 |

版本规则：

- 组件 id 一旦发布不得复用；废弃模块保留 `Disable` 兼容一个版本。
- 新增状态位只增不改；存档迁移集中在 `HuaGuDuo.migrateConfig`。
- 破坏性 UI 契约变更必须 RFC + 架构师批准。

## 7. 红线约束

1. 四专精冻结：UI 不得为「让某专精看起来更好」改动四个冻结 APL 文件。
2. 禁区注释：UI 不得触碰 [Core/Executor.lua](../Core/Executor.lua) 顶部 1–5 条释放层禁区。
3. 性能预算：0.08s 节拍总耗时 ≤ 0.5 ms；面板隐藏必须停表。
4. 只推荐不代打：UI 不得模拟点击、不得调用 `CastSpellByName`、不得自动选目标。

## 8. 变更记录

| 版本 | 日期 | 变更 | 作者 |
| --- | --- | --- | --- |
| c1.0 | 2026-12-07 | 首版，冻结模块宿主接口、刷新频率与快照字段 | 系统架构师 |

## 8. 2026-12-29 HUD 增强轮（信息带/角标/朗读/去主题）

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

- 开启后只隐藏信息带（`Hide`，不占视觉），推荐计算、按键施放、模式切换、朗读全部继续；角标仍按 8.3 可访问菜单。
- 与 `showIcon` 并存：任一为关闭即不显示信息带；可见性统一走 `UI.applyHudVisibility()`。
- 存档键 `HuaGuDuoDB.hideHud`，参与设置页/恢复默认/导出导入/syncUI。

### 8.5 技能朗读（随包音频）

- 客户端不能调用系统 TTS；音频由 `tools/gen_voice.py` 在构建期用 espeak-ng 合成，随包放 `Media/Voice/<voice>/<vol>/<hash>.mp3`，索引 `Data/VoiceIndex.lua`（名字→哈希）。
- 设置：`ttsEnabled`（默认 false）、`ttsVoice`（3 音色）、`ttsVolume`（低/中/高）、`ttsScope`（current/next/both，默认 both）。
- 触发：只在推荐变化（UI `stateChanged` 分支）时读，节流 ≥0.5s；`both` 先读当前、约 0.9s 后读下一个。
- 音量结论：3.3.5 只有 `PlaySoundFile(path, channel)`，**没有逐次播放音量 API**（改音量只能动全局 CVar），故按低/中/高三档增益预生成三份文件，运行时换目录即可。
- 缺音频的技能名静默跳过并计入 `HuaGuDuo.Voice.stats.missing`（不刷屏、不报错、不打断施法）。
- 通道：优先 `Dialog`，失败回落 `Master`；全程 `pcall`，只调 `PlaySoundFile`，不碰受保护函数。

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
