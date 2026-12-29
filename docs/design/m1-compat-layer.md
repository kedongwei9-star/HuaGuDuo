# M1 · 统一单包兼容层方案（Core/Compat.lua）

| 项目 | 内容 |
| --- | --- |
| 状态 | **待用户确认**（代码已落地并通过离线门禁，未进入 M2） |
| 分支 | `refactor/unified`（自 `main` @ 56086c3，M0 基线已冻结） |
| 作者 | 架构师 |
| 日期 | 2026-12-29 |

---

## 0. 前置说明

### 0.1 文档缺口（已闭合）

首轮撰写时，任务要求的《HuaGuDuo 统一单包重构方案》在工作区与仓库内均未找到（`docs/` 只有
`assets/`），本方案当时按任务给出的边界执行。**2026-12-29 用户已补入原文**
（`.attachments/.../UNIFY_SINGLE_PACKAGE.md`），第 7 节逐条核对结果见
[`m1-sec7-audit.md`](m1-sec7-audit.md)：可修项已由提交 `9a070ba` 修正，剩余为有意偏差、
环境缺口与跨章节冲突（视觉范围）。

### 0.2 M0 分支表口径（质检复核更正）

清单第 2 节「与 main 的提交差」为 `落后 1 / 独有 2、2、4`。按质检复核更正记：
**main 独有 7，client/mop 独有 1、client/tbc 独有 1、client/vanilla 独有 3**。
本机独立复核结果（供对齐口径，不影响 M1 工作）：

| 口径 | main 独有 | mop 独有 | tbc 独有 | vanilla 独有 |
| --- | --- | --- | --- | --- |
| 提交数（`git rev-list --count`） | 1 | 2 | 2 | 4 |
| 文件集（`git ls-tree` 全量） | 31 / 34 / 56（对 mop / tbc / vanilla） | 13 | 7 | 3 |
| 文件集（排除 `docs/tools/contracts/Libs`） | 16 / 19 / 44 | 13 | 7 | 3 |

三种口径互不相同，清单原表只与「提交数」一致。**建议 M1 评审时统一并注明统计方式**，
本方案不以此计数为设计依据。vanilla 独有 3（`VFCompat.lua`、`HuaGuDuoIDCheck.lua`、`icon.png`）
与质检数字一致。

---

## 1. 现状复核（四端基线实测）

### 1.1 兼容逻辑此前是「三处分散 + main 零散分支」

| 来源 | 行数 | 覆盖内容 | 问题 |
| --- | --- | --- | --- |
| `client/mop` `HGD_Expansion.lua` | 744 | 版本识别、光环元组/C_UnitAuras 双路、法术信息、冷却充能、物品、专精、CLEU、法术书、类别，外加 **§10 全局 API 注入** | 与 tbc 版是两条独立演进线；全局注入违反 `contracts/engine_api.md` §6 |
| `client/tbc` `HGD_Expansion.lua` | 503 | 与 mop 同名但实现不同：TBC 语义（连击点在目标、急速来源、BOSS 阈值、天赋双系、GCD 基础） | 同一个模块名两套 API 面，无法一套源码共用 |
| `client/vanilla` `VFCompat.lua` | 120 | `VF_*`/`WA_GetUnitBuff`/`WA_GetUnitDebuff` 的 APL 兼容别名 + 玩家 GUID 缓存 | 是"APL 调用别名"，不是 API 兼容；vanilla 反而没有版本识别 |
| `client/vanilla` `HuaGuDuoIDCheck.lua` | 75 | `/lyid` ID 核验工具（自述"上架前删除"） | 不是兼容层，是诊断工具；仅依赖 `GetSpellInfo`/`GetItemInfo` |
| `main` | — | 无垫片，但有零散分支：`Engine.lua` 的 `C_Spell`/`C_Container`/`C_UnitAuras`（后者自 2026-10-08 起 `if false`）、`AuraQuery.lua` 的 `C_UnitAuras` 回退、`APL_Loader.lua` 的 `C_SpecializationInfo` 双写 | 分支散落，泰坦端行为正确但无法移植 |

### 1.2 四端能力证据（首次出现位置，`git grep` 实测）

| 接口 | main | client/mop | client/tbc | client/vanilla |
| --- | --- | --- | --- | --- |
| `C_UnitAuras` | `AuraQuery.lua:158`（回退） | `AuraQuery.lua:174` | `AuraQuery.lua:149` | `Engine.lua:308`（注释实证原生存在） |
| `C_Spell` | `Engine.lua:135` | `AuraQuery.lua:20` | `Engine.lua:136` | `Engine.lua:83`（注释） |
| `C_SpecializationInfo` | `APL_Loader.lua:291` | `APL_Loader.lua:307` | `APL_Loader.lua:268` | `APL_Loader.lua:8`（注释指 60/TBC/MoP 优先） |
| `C_SpellBook` | 无 | `Engine.lua:435` | 无 | `Engine.lua:242`（注释实证） |
| `C_Container` | `APL_BMHunter.lua:74` | `APL_Importer.lua:174` | `APL_Importer.lua:176` | `Engine.lua:192`（注释） |
| `C_Item` | `APL_FrostMage.lua:352` | `Engine.lua:301` | `Engine.lua:282` | `Engine.lua:7`（注释） |
| `CombatLogGetCurrentEventInfo` | `APL_ArmsWarrior.lua:143` | `APL_Importer.lua:164` | `APL_Importer.lua:164` | 无 |
| `GetSpellCharges` | `APL_Importer.lua:553` | `APL_BalanceDruid.lua:98` | `APL_Importer.lua:546` | `Engine.lua:710` |
| `GetInventoryItemCooldown` | `APL_BMHunter.lua:72` | `APL_Importer.lua:284` | `APL_Importer.lua:243` | 无 |

结论：**没有一条能力是四端齐备的**，且同一接口在不同端的返回值个数/布局不同
（尤以光环元组与 `GetSpellInfo` 的 rank 位为甚）。这决定了兼容层必须"按能力位 + 布局探测"，
不能按版本号写死。

---

## 2. 兼容层职责边界

### 2.1 进这一层（且只进这一层）

1. **flavor 检测**：`GetBuildInfo` → Interface 号 → `Compat.Flavor`（仅诊断与材质档位用）。
2. **统一内部 API**：光环 / 法术 / 物品 / 单位 / 专精 / 天赋页 / CLEU / 施法事件参数 / 材质。
3. **能力降级**：每条接口内部按「现代命名空间 → 旧全局 → nil」级联，调用方拿 nil 走业务兜底。
4. **面板背景**：材质清单 + 「浮雕 / 纯色」两档，缺素材自动退纯色。（版式与装饰**不在此层**）

### 2.2 不进这一层

| 内容 | 归属 | 原因 |
| --- | --- | --- |
| 连击点挂玩家还是目标、BOSS 阈值、急速来源、GCD 基础 | 各端 `Engine`（M2 处理） | 游戏语义，不是 API 差异 |
| 专精识别（特征技能指纹、天赋点数、中文页名映射） | `APL_Loader` | 业务算法，兼容层只提供"能不能取到" |
| APL 键名 / 法术 ID 数据 | `APL_*` | 数据文件，按端裁剪属 M2/M3 |
| 视觉精简程度、HUD 版式 | `UI` + 用户决策 | 用户尚未拍板，M1 不砍装饰 |
| 全局 API 注入（`_G.GetSpellInfo = ...`） | **禁止** | `contracts/engine_api.md` §6 taint 教训；mop 版 `HGD_Expansion` §10 的做法不采纳 |
| `SavedVariables` 迁移 | M3 | 与打包/多 TOC 一起做 |

---

## 3. flavor 检测与能力降级矩阵

### 3.1 flavor 检测（`Compat.Flavor`，对外同时给 `HuaGuDuo.flavor`）

| 来源（优先级自上而下） | 取值 | 依据 |
| --- | --- | --- |
| `WOW_PROJECT_ID`（首选，方案 §7.1.1） | `2`=VANILLA、`5`=TBC、`11`=TITAN、`19`=MOP | 方案 §6.1 映射；`19` 未实机落证，标注待实测 |
| `GetBuildInfo` 的 `Interface` 号（兜底） | `115xx`=VANILLA、`2xxxx`=TBC、`3xxxx`=TITAN、`5xxxx`=MOP、`≥100000`=RETAIL、其余 UNKNOWN | 四端 `HuaGuDuo.toc` 实测：38002 / 50504 / 20506 / 11509 |

**业务分支一律读 `Compat.Caps`（存在性检测），不读 `Flavor`。** `Flavor` 只用于
`Compat.FlavorLabel()`（诊断/标题）与材质档位兜底。`HuaGuDuo.C = Compat` 是方案里
`HGD.C.*` 的等价命名（本仓库命名空间是 `HuaGuDuo`，contracts §0 禁止新增裸全局）。

### 3.2 能力降级矩阵

| 能力位 | 判定 | TITAN | MOP | TBC | VANILLA | 降级后行为 |
| --- | --- | --- | --- | --- | --- | --- |
| `AuraNamespace` | `C_UnitAuras.GetAuraDataByIndex` | 有（语义不可信） | 有 | 无 | 无 | 有原生元组时优先元组；否则用命名空间合成 10 值 |
| `NativeAuraTuple` | `UnitAura/UnitBuff/UnitDebuff` | 有 | 无 | 有 | 有 | 无则 `AuraRaw` 走 `C_UnitAuras` |
| `SpellNamespace` | `C_Spell.GetSpellInfo` | 有 | 有 | 无 | 无 | `SpellInfo` 回退旧 `GetSpellInfo`（自动识别 rank 位） |
| `SpecNamespace` | `C_SpecializationInfo.GetSpecialization` | 有 | 有 | 无 | 无 | `SpecIndex/SpecInfo` 返回 nil → 业务回退天赋页/特征技能 |
| `SpellBookNamespace` | `C_SpellBook.GetSpellBookItemName` | 无 | 有 | 无 | 无 | `SpellBook` 回退旧三件套 + `GetSpellBookItemInfo` 补 spellID |
| `ContainerNamespace` / `ItemNamespace` | `C_Container` / `C_Item.GetItemCooldown` | 有 | 有 | 无 | 无 | `ItemCooldown` 回退旧全局，全缺返回 nil |
| `CLEUPayload` | `CombatLogGetCurrentEventInfo` | 有 | 有 | 无 | 无 | `CombatLog()` 返回 nil → 调用方用事件参数 |
| `TalentTabs` | `GetNumTalentTabs/GetTalentTabInfo` | 有 | 有 | 有 | 无 | `TalentNumTabs` 返回 0，`TalentTabInfo` 返回 nil |
| `SecretAuras` | `C_Secrets.ShouldAurasBeSecret()` | 待实测 | 待实测 | 无 | 无 | 为真时 `AuraRaw` 直接返回 nil（只读即污染，宁缺勿错） |

> 表中"有/无"= 该端基线代码使用或注释实证存在（见 §1.2）；**"待实测"= 无法离线证明，
> 已在 §8 风险表登记，禁止当事实使用**。

### 3.3 元组布局探测（唯一需要"猜"的地方）

`Compat.AuraScan` 以第 2 位区分两种布局并**锁存一次**：

- 第 2 位是数字（fileID）或 `Interface\` 开头的字符串 → **flat**：`名/图标/层数/驱散/时长/到期/来源/可偷/名牌/spellId`
- 第 2 位是 rank 字符串（含空串） → **rank**：`名/rank/图标/层数/驱散/时长/到期/来源/可偷/名牌/spellId`
- 取不到首个光环时按 flat 处理且**不锁存**，等光环出现再定。

依据：泰坦端 `Engine.lua` 2026-10-15 / AuraQuery 的既有注释与取位（flat 15 值），
以及 mop 版 `HGD_Expansion.detectLegacyLayout` 的同款探测（rank 11 值）。TBC/vanilla
的实际布局列为**待实测**，冒烟测试已按两种布局分别建模。

---

## 4. 统一内部 API（`HuaGuDuo.Compat`，VERSION=1）

返回口径一律"多返回值 + 不可用即 nil"，失败不抛错。

| 分组 | 接口 | 返回 | 降级顺序 |
| --- | --- | --- | --- |
| 光环 | `AuraRaw(unit, index, filter)` | 原样元组 | `UnitAura` → `UnitBuff/UnitDebuff` → `C_UnitAuras`(+`AuraUtil`) → nil |
| 光环 | `AuraScan(unit, index, isDebuff)` | 规范 10 值 | 同上 + 布局探测 |
| 光环 | `AuraHasDispellable(unit, types, maxIndex)` | boolean | 基于 `AuraScan` |
| 光环 | `AuraIsSecret()` | boolean | `C_Secrets` 存在性 |
| 法术 | `SpellInfo(q)` | name, icon, castTime(ms), min, max, spellID | `C_Spell.GetSpellInfo` → `GetSpellInfo`（rank 位识别） |
| 法术 | `SpellName/SpellIcon/SpellCastTime/SpellTexture` | 单值 | 基于 `SpellInfo` / `C_Spell.GetSpellTexture` |
| 法术 | `SpellCooldown(q)` | start, duration, enabled | `C_Spell` → 旧全局(按 ID) → 旧全局(按名称) → nil |
| 法术 | `SpellCharges(q)` | cur, max, start, dur, rate | `C_Spell` → 旧 `GetSpellCharges` → nil |
| 法术 | `SpellIsKnown(id)` | boolean | **旧 `IsSpellKnown` → `IsPlayerSpell` → `C_SpellBook`**（旧全局优先=保泰坦口径） |
| 法术 | `SpellBook()` | `{[名称]=ID}` | `C_SpellBook` → 旧三件套 + `GetSpellBookItemInfo` 补 ID |
| 法术 | `SpellQueueWindow()` | 秒 | `C_Spell.GetSpellQueueWindow` → CVar → nil |
| 物品 | `ItemCooldown(id)` / `InventoryCooldown(unit, slot)` | start, duration, enabled | `C_Container`/`C_Item` → 旧全局 → nil |
| 物品 | `ItemSpell(id)` | name, spellID | `C_Item.GetItemSpell`（表）→ 旧 `GetItemSpell` |
| 单位 | `ClassToken()` | "MAGE" 等 | `UnitClassBase` → `UnitClass` 第 3 位 |
| 专精 | `SpecIndex(group)` / `SpecInfo(idx)` / `SpecGroup()` / `SpecNumGroups()` | 见名 | `C_SpecializationInfo` → 旧全局 → nil |
| 天赋 | `TalentNumTabs(group)` / `TalentTabInfo(tab, group)` | 页数 / 页信息 | 旧天赋页 API → 0 / nil |
| 日志 | `CombatLog()` | CLEU 参数 | `CombatLogGetCurrentEventInfo` → nil |
| 施法 | `ParseSpellcast(a1..a5)` | spellID, token | 现代 `(unit,castGUID,spellID)` / 旧 `(unit,name,rank,lineID,spellID)` 自识别 |
| 施法 | `CastInfo(unit)` / `ChannelInfo(unit)` | name, spellID, startMS, endMS | 读条 spellID 取第 9 位、引导第 8 位；返回表(`spellID/startTimeMS`)的现代端一并归一；`pcall` 隔离 |
| 距离 | `Range(unit)` | 10 / 11 / 28 / 30 / 999 | `CheckInteractDistance` 按 3→2→4→1 查询；无 API 或目标不存在返回 999 |
| 材质 | `Media.Texture(name)` / `Media.Tier` / `Media.SetTier(t)` | 贴图路径 | 素材清单命中 → 浮雕路径；否则 `WHITE8X8` |
| 面板背景 | `MakeBackdrop(frame, opts)` | `{mode="backdrop"\|"manual"}` / nil | `Mixin(BackdropTemplateMixin)+SetBackdrop` → 失败则 `CreateTexture` 手拼底色+四条边线 → 都不可用 nil |
| 诊断 | `FlavorLabel()` / `Describe()` | 字符串 / 字符串表 | — |

**不做缓存**：冷却/光环/充能等时变量由 `Engine.beginFrame` 的帧内缓存统一管理，
兼容层不建第二份缓存（避免与 `contracts/engine_api.md` §2.5 冲突、避免双份失效时机）。
仅 `SpellInfo` 做 DBC 级静态缓存。

---

## 5. 各模块调用约定

| 模块 | 允许 | 禁止 | 现状 |
| --- | --- | --- | --- |
| `Core/Compat.lua` | 一切 flavor 判断、命名空间探测 | 游戏规则、向 `_G` 写同名兜底、业务缓存 | ✅ |
| `Engine.lua` | `Compat.SpellCooldown/SpellQueueWindow/ItemCooldown/InventoryCooldown/ItemSpell/SpellBook/SpellIsKnown/AuraScan/AuraHasDispellable` | `C_*`、`GetBuildInfo`、`AuraUtil` | ✅ 0 违规 |
| `AuraQuery.lua` | `Compat.AuraRaw` | 自带 flavor 回退分支 | ✅ |
| `APL_Loader.lua` | `Compat.ClassToken/SpecIndex/SpecInfo/SpecGroup/Talent*/SpellIsKnown` | 直接判 `C_SpecializationInfo` | ✅（仅诊断段经标记允许） |
| `Executor.lua` | `Compat.SpellCharges/ItemCooldown/InventoryCooldown` | 能力探测式 `if GetSpellCharges then` | ✅（释放层禁区未触碰） |
| `UI.lua` | `Compat.Media.Texture/FlavorLabel/InventoryCooldown` | 自行拼素材根路径、判 flavor | ✅ |
| 诊断命令（`/hgd env|diag|buffs|data`、`APLLoader.Debug`） | 直接探测原始接口并打印 | 探测结果参与业务分支 | ✅ 用 `--@compat-allow … --@compat-end` 标注 |
| `APL_Importer.lua` | 按导入 APL 视角构造沙箱环境（含 `WOW_PROJECT_ID`） | 扩散到运行时路径 | ⚠ 已登记为例外（解码边界） |
| `APL_*.lua`（数据文件） | M1 不动 | — | ⚠ 6 处 `C_Container`/`C_Item` 直调，登记为 M2 范围（含冻结项 `APL_BMHunter`） |

约定工具化：`node tools/check_flavor_discipline.js` 是上述表格的机器判据，违规则退出码 1。

---

## 6. 与 `contracts/` 的对应关系

| 契约条款 | 对应关系 | M1 结论 |
| --- | --- | --- |
| `engine_api` §0 模块映射表 | 新增 `Core/Compat.lua`（跨端取数）应进表 | **未改契约文件**，建议评审后补一行（走其 §8 流程，不替用户决定） |
| §2.1 冷却接口 | `Engine.getSpellCD` 对外语义与帧内缓存不变，仅底层选路下沉 | 兼容 |
| §2.2 光环接口 | `getBuff/getDebuff` 仍返回 `remain, stacks`；取位移到 `AuraScan` | 兼容 |
| §2.5 缓存语义（强制） | 兼容层不缓存时变量，不新增失效点 | 兼容 |
| §6「客户端缺 API 特性探测后降级，禁止 `_G` 注入」 | 兼容层**只读快照、不写全局**；mop 版 §10 全局垫片不采纳 | 兼容（这是与旧垫片最大的行为分歧） |
| §7.1 R4 只推荐不代打 | 兼容层无任何施放/目标/移动路径 | 不触碰红线 |
| §7.2 性能预算 | 无每帧全局遍历；元组布局探测锁存一次；无二次缓存 | 每次读接口 +1 层函数调用，需实机 P95 复核 |
| `ui_api` §4/§6 | UI 只多取"贴图路径"与"版本标签"，不改刷新频率/状态位 | 兼容 |

---

## 7. 已落地改动

| 文件 | 改动 |
| --- | --- |
| `Core/Compat.lua`（新增 818 行） | 兼容层本体：§1 版本识别 / §2 能力位 / §3 光环 / §4 法术 / §5 物品 / §6 单位·专精·天赋·距离 /
§7 日志·施法参数·读条引导 / §8 面板材质与背景 / §9 诊断 |
| `HuaGuDuo.toc` | `Core\Compat.lua` 置于 TOC **第一行**（方案 §7 首段），先于 Libs/Engine |
| `Engine.lua` | 冷却/队列窗口/物品/装备槽/物品法术/法术书/已学/光环/驱散 全部改走 Compat；删除恒假分支与 3 个失效局部 |
| `AuraQuery.lua` | 光环原样元组改由 `Compat.AuraRaw` 提供，删除 `C_UnitAuras` 回退 |
| `APL_Loader.lua` | 职业 token / 专精 / 天赋页取数改走 Compat，识别算法不动 |
| `Executor.lua` | 充能/物品/装备槽 CD 能力探测改走 Compat（释放层 1–5 条未动） |
| `UI.lua` | 10 个贴图常量 + 标题猫头鹰 + 版本标签改走 Compat（版式不变） |
| `tools/compat_smoke.lua`（新增） | 四端桩环境冒烟：220 条断言 |
| `tools/check_flavor_discipline.js`（新增） | 层级纪律机器判据 |

**未执行**（按任务边界）：多 TOC、安装包打包、旧 `client/*` 分支归档、`SavedVariables` 迁移、
APL 数据文件改造、视觉精简。

---

## 8. 验证门结果

| 门 | 命令 | 结果 |
| --- | --- | --- |
| Lua 语法全量 | `luac -p` 等价（见下注） | **47 文件 / 0 失败** |
| 层级纪律 | `node tools/check_flavor_discipline.js` | **0 违规**；允许项 35（诊断探测 + `APL_Importer` 例外）；APL 数据文件 6 处越界登记待 M2 |
| 兼容层冒烟 | `COMPAT_PROFILE=titan\|mop\|tbc\|vanilla lua tools/compat_smoke.lua` | **4/4 档位通过**，共 220 条断言（59/61/54/46） |
| Node 静态 API 检查 | `node tools/api_static_check.js` | **跳过（环境缺口，不计通过）**：缺 `docs/qa/api_factbase/api_facts.json`，其构建依赖本机 `~/.wowdoc` 的 `wow-ui-source` 镜像与客户端目录；`DEVELOPMENT.md` §6.2 明确"没有镜像就跳过，不要伪造事实库" |
| 实机加载/木桩 | 需游戏客户端 | **未做**（M1 无法替代；`Engine/AuraQuery/Executor/UI` 改动按 `PROCESS.md` §6 必须实机回归） |

> 注：本机无 `luac`/`lua`。语法门用 `lupa` 内嵌的 **Lua 5.1** 运行时逐文件 `loadstring`
> 等价执行 `luac -p`（Lua 5.1 比 5.4 更严：不接受 `goto`/位运算/整除法），并按 `loadfile`
> 行为剥离 UTF-8 BOM（`Executor.lua`、`APL_UnholyDK.lua` 带 BOM）。

---

## 9. 到 M2 的衔接点与风险

| # | 衔接点 | 风险 | 建议 |
| --- | --- | --- | --- |
| 1 | **引擎统一**：mop/tbc 的 `Engine/AuraQuery` 与 main 是三条演进线，差异不止 API（连击点挂目标、急速来源、BOSS 阈值、GCD 基础 1.5/1.0） | 语义位移 → 推荐抖动/循环卡死，属最高风险 | M2 先把差异拆成"能力位 + 显式语义开关"，再用统一脚桩对拍三端输出；禁止一次合并 |
| 2 | **APL 直调原生 API 存量**：main 全仓 `GetSpellInfo/GetSpellCooldown` 约 211 处；APL 数据文件 6 处 `C_Container`/`C_Item` | 现代客户端无这些全局 → 单包后 APL 直接报错 | 只有两条路：(a) APL 改调 `HGD_*`/`Compat.*` 桥（符合 §6）；(b) 沙箱局部环境（与 §6 冲突，需 RFC）。**选项需用户拍板** |
| 3 | **冻结项**：`APL_FrostMage`、`APL_BalanceDruid`、`APL_RetPaladin`、`APL_BMHunter` | 其中 `APL_BMHunter` 有 `C_Container` 直调，改造需 RFC + 双签 | 先提 RFC 再动，M1 不碰 |
| 4 | **mop/tbc 独有模块回灌**：`HGD_APLEditor/HGD_APLUtil/HGD_Profiles/HGD_HealerCore/HGD_CDTimeline/HGD_BehindFinder/HGD_StringDecode/Shadow.lua` + 武僧三系 | 硬覆盖会丢修复（`PROCESS.md` §0 明令禁止） | 逐文件人工比对，按模块拆多个提交（ROADMAP M4） |
| 5 | **多 TOC**：目标 `Interface` 四行、共享 `Core/`、APL 按端白名单 | TOC 顺序错 → 兼容层未加载，Engine 直接 return（插件静默失效） | 已加"缺 Compat 即 return"的显式守门；打包脚本需校验 TOC 顺序（M3） |
| 6 | **SavedVariables**：vanilla 有 `HuaGuDuoDB` + `LianYunDB` 两行 | 迁移丢配置 | M3 做迁移 + 回滚点，老配置只补不改 |
| 7 | **性能**：兼容层多一层调用 | §7.2 单次读接口 ≤0.01ms | 实机 P95 复核；若超，按模块缓存热点（在 Engine 侧，不在 Compat 侧） |
| 8 | **待实测项**（不得当事实用）：TBC/vanilla 光环元组布局；`C_SpellBook.GetSpellBookItemInfo().itemType` 是否为字符串 `"SPELL"`；`C_Secrets.ShouldAurasBeSecret()` 在各端的存在与取值；泰坦端 `UnitAura` 实际返回个数 | 判断错 → 光环层数/剩余时长读错 | M2 实机 `--@compat` 诊断逐项落证，再回填本表 |

**回滚点**：M0 四枚 tag（`m0-baseline-*`）+ `refactor/unified`；M1 提交按序 revert 即回到 M0 代码，
兼容层是新增文件，删除 `Core/` 与 TOC 那一行即完全退出。

---

## 10. 待用户拍板的开放项

1. **契约 §0 映射表**是否补 `Core/Compat.lua` 一行（走 `engine_api` §8 的 RFC 流程还是按"事实性映射更新"处理）。
2. **APL/Executor 存量直调原生 API 的收敛方式**：已出建议书
   [`m2-api-convergence.md`](m2-api-convergence.md)（实测 592 处，推荐混合方案 C），需拍板 6 项。
3. **视觉精简程度**：M1 一字未砍，浮雕/HUD 原样。注意**原文 §3/§9.1 要求删 HUD/发光/`Libs`/全部 TGA**，
   与本轮用户边界「保留立体浮雕与 HUD，只砍冗余装饰」冲突，需在 M4 前裁决（见 `m1-sec7-audit.md` §2）。
4. **目录归类粒度与时机**：目标 `Core/APL/UI/Data/Media`，M1 只落 `Core/`；其余搬迁是否按 M2/M3 分批。
5. **发布节奏**：本轮是否升 `Version`（当前仍 4.9.0；按要求版本号留到 M5）。
6. **旧 `client/*` 分支归档**：M1 未动（任务边界），归档时点与是否保留只读镜像需确认。
7. **`Media.Tier` 默认值**：现为 `embossed`（单包随全部素材）。若某些端确定不随素材，M3 打包清单驱动 `SetTier("flat")`。
8. **M0 清单第 2 节口径**（见 §0.2）如何统一并写回清单。
9. **`WOW_PROJECT_ID = 19`（熊猫人）**取值需实机确认（`Compat` 里已标待实测，改表不影响业务分支）。

---

## 附：提交记录（`refactor/unified`）

| 提交 | 说明 |
| --- | --- |
| `8299ab2` | `Compat: feat 新增 Core/Compat.lua 兼容层并置为最先加载 — M1 起点` |
| `94100f2` | `Engine: refactor 冷却/光环/物品/法术书读取改走 Core/Compat` |
| `1977a33` | `Query: refactor 光环原样元组改由 Core/Compat.AuraRaw 提供` |
| `c6ee007` | `APL.Load: refactor 专精/天赋页/职业token 取数改走 Core/Compat` |
| `6f40d8c` | `Executor: refactor 充能/物品CD能力探测改走 Core/Compat` |
| `2fb6a28` | `UI: refactor 面板材质与版本标签改走 Core/Compat` |
| `a20e654` | `Tools: feat 新增兼容层冒烟测试与层级纪律检查` |
| `f70793d` | `docs: M1 兼容层方案说明与 M0 口径更正` |
| `61f02b6` | `Engine: refactor 已学判定的残余直调改走 Compat`（`resolveID` 内的裸 `IsSpellKnown` 为防递归的显式例外） |
| `9a070ba` | `Compat: fix 按方案 §7 补齐 flavor/距离档位/施法信息/MakeBackdrop — §7 逐条核对后的修正` |
| 本轮 docs 提交 | `docs: 方案第 7 节核对与偏差清单 + M2 直调收敛建议`（`m1-sec7-audit.md`、`m2-api-convergence.md`、本文件同步） |

**远端留存状态**：四个 `m0-baseline-*` tag 与 `refactor/unified` 已从 bundle 还原到本地，
推送 `origin` **失败**（环境无 GitHub 凭据：`could not read Username for 'https://github.com'`），
不影响本地 M1。恢复凭据后执行：

```bash
git push origin refs/tags/m0-baseline-main refs/tags/m0-baseline-client-mop \
  refs/tags/m0-baseline-client-tbc refs/tags/m0-baseline-client-vanilla \
  refs/heads/refactor/unified
```
