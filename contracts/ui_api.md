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
