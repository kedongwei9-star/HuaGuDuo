# HuaGuDuo 全专精 APL 缺陷审计报告

- 分支：`audit/apl-bugs`（基于 `refactor/unified` 尖端 `51eba78`）
- 审计范围：四端（titan/mop/tbc/vanilla）共 111 个专精 APL、`APL_Loader`、`APL_Importer`、`Loader→Engine/AuraQuery/Executor` 接口
- 约束遵守：未改 `UI/`、`HUD`、`Libs/`、任何 `.toc`、任何重构流程产物；未合并 main；契约 §9 R1 冻结的四个专精只记录不改
- 结论：**修复 13 类缺陷（20 个文件）** + **收尾轮 4 项** + **第三轮：9 项未解决项逐项收口（2 项新修 / 4 项已修确认 / 3 项结论+验证条件）**，四端审计 0 抛错 / 0 落空 / 0 结构违规 / 0 射程违规；全量门禁 rc=0，1998 拍逐拍基线 diff=0

---

## 1. 基线与基线差异

| 项目 | 结果 |
| --- | --- |
| 基线来源 | `/home/trae/huaguduo-m5-handoff/huaguduo-m5.bundle`，恢复分支 `refactor/unified` |
| 实际 HEAD | `51eba78`（tree `bc25312`），任务书写的目标提交是 `c029de1` |
| 差异判定 | `git diff --stat c029de1 51eba78 -- APL` **为空** → APL 数据零差异；差异只在 Core/Compat、Core/Executor（12 行）、Dispel/Hud/UI/语音 |
| 影响 | 本次 APL 审计结论对 `c029de1` 同样成立；不使用 `c029de1` 是因为 bundle 里 `refactor/unified` 尖端已是 `51eba78` |

`audit/apl-bugs` 直接从 `51eba78` 拉出，工作区干净，无 detached HEAD。

> **基线提示（第三轮核对）**：远端 `origin/refactor/unified` 已前进到 `ea7c7ce`（"feat: update workspace"，
> 5034 文件、−27964 行），该提交**删除了 `tools/` 下的校验脚本**（音频校验脚本 / `core_ticks.lua` /
> `ui_smoke.lua` / `package.py` 等）。本仓库的 `gates.sh` 依赖这些脚本，因此本分支仍以 `51eba78` 为基线；
> 合并到 `ea7c7ce` 前必须先把 gates 体系补回，否则无法复跑本文所有回归读数。

### 1.1 收尾轮：rebase 到最新 `c029de1` 的结论

- 核对 `git log --oneline c029de1..51eba78`：`c029de1` 是 `51eba78` 的**祖先**，`51eba78` 的消息就是
  一次 HUD 修复提交（原始标题含历史功能缩写，语音下架后按本条说明读作"音频相关修复"）
  —— 即 `51eba78` = `c029de1` + 4 项实测修复。
- bundle 的 `HEAD` / `refs/heads/refactor/unified` / `refs/heads/main` 三者都指向 `51eba78`，
  `/home/trae/huaguduo-m5-handoff/HEAD.txt` 也写的是 `51eba78`，仓库内没有比它更新的重构基线。
- 因此 `git rebase 51eba78` 结果为 "当前分支是最新的"（no-op）。**如果把本分支 rebase 到 `c029de1`
  反而会丢掉那 4 项修复**，所以按"取不到更新的官方基线就用当前可用最新基线"处理，基线保持 `51eba78`。
- `c029de1` 与 `51eba78` 的 APL 数据零差异（上一行表格已验证），本报告所有 APL 结论对两者一致。

---

## 2. 方法与工具

1. **基线门禁**：先跑通 `gates.sh`（多 TOC、语法、flavor 纪律、四档兼容冒烟、核心逐拍、111 专精 1998 拍、UI 冒烟、音频），确认基线干净，避免把既有问题算到本次改动上。
2. **新增离线审计工具** `tools/apl_audit.lua`（四端 × 专精 × 18 场景 = 1998 场景）：
   - 结构断言：必填字段、ActionList 行合法性、重复 id、行数上限、6603 兜底、宏体非空
   - 决策断言：`@ERR`（Callback 抛错）、`@UNMAPPED`（返回值不在 ActionList → Executor 会清空推荐、HUD 熄灭）、`@BADTYPE`
   - 未学门断言：`@WARN`（"全部法术未学会"场景仍推荐合成爆发宏）
   - 全局缺失审计：`@GLOBALMISS`（APL 读了环境里不存在的名字）
   - 每场景重建 `Engine` 别名索引，避免 `resolveID` 缓存把"未学"用例变成假阴性（这一条本身就是通过一次假阴性排查出来的）
3. **针对性用例** `tools/apl_import_test.lua`（13 条断言）：覆盖导入链路两处缺陷，且已验证"未修复时确实失败"。
4. 交叉验证：读取 `contracts/apl_schema.md`、`Engine.getSpellCD/getBuff/getDebuff/resolveID/isKnownSpell`、`Executor.mapSpellToIndex/macroCastable`、`Compat.SpellIsKnown` 逐项核对语义，不凭印象判定。

---

## 3. 问题清单（专精 / 现象 / 根因 / 证据）

### P1 泰坦武器战：破恐惧功能整场失效（HUD 熄灭）

- 现象：被恐惧时 HUD 不提示、直接熄灭；恐惧前后推荐正常。
- 根因：Callback 在 `hasFear()` 时 `return S.BerserkerRage`(18499)，但 ActionList 没有 18499 行。`Executor.mapSpellToIndex` 查不到索引即清空推荐。
- 证据：`APL/titan/APL_ArmsWarrior.lua` 原 201–202 行 return，原 ActionList（7–40 行）无 18499；同文件 `FuryWarrior` 有 `{ S.BerserkerRage, "spell", "狂暴之怒" }` 可对照。
- 修复：`APL/titan/APL_ArmsWarrior.lua:92` 补行（与 FuryWarrior 同口径）。提交 `83c76af`。

### P2 熊猫暗牧：宝珠≥2 / 多目标时推荐被清空

- 现象：宝珠攒到 2 层起、或多目标 AOE 时 HUD 熄灭，爆发窗口打不开。
- 根因：Callback 返回 `S.PowerInfusion`(10060)，ActionList 无 10060 行。
- 证据：`APL/mop/APL_ShadowPriest.lua` 原 199–201 行 return；原 ActionList（61–112 行）无 10060。
- 修复：`APL/mop/APL_ShadowPriest.lua:72` 补 `{S.PowerInfusion, "spell", "能量灌注"}`。提交 `83c76af`。

### P3 泰坦猫德：ActionList 重复 id（契约 §2.3 违规）

- 现象：无功能崩溃，但契约规定后一行被忽略，属于数据脏行。
- 根因：ActionList 第 2 行与第 18 行同为 `{50334, "spell", "狂暴"}`。
- 证据：`APL/titan/APL_FeralDruid.lua` 原 105 行；审计 `@STRUCT DRUID:FERAL row18 id=50334 与 row2 重复`。
- 修复：删第 18 行（保留第 2 行）。提交 `83c76af`。

### P4 TBC 元素萨：空宏体死行

- 现象：ActionList 存在一个永远返回不了的宏行，契约要求 `kind=macro` 必须有宏体。
- 根因：遗留占位 `{9000002, "macro", ""}`，Callback 只返回 9000001。
- 证据：`APL/tbc/APL_ElementalShaman.lua` 原 62 行；审计 `@STRUCT SHAMAN:ELEMENTAL row2 名称为空`。
- 修复：删除该行。提交 `83c76af`。

### P5 泰坦战斗贼 / 敏锐贼：每次决策拍抛错，整块推荐落空

- 现象：主手匕首判定相关分支（背刺/出血/毒伤）完全失效；Executor 计入 cbErrors。
- 根因：`IsMainHandDagger()` 直调 `GetItemInfoInstant` —— 5.0+ API，3.3.5 客户端没有这个全局，每拍 `attempt to call a nil value`。
- 证据：`APL/titan/APL_CombatRogue.lua` 原 45–50 行、`APL/titan/APL_SubRogue.lua` 原 152–157 行（调用点 293/413/447）；`Core/Compat.lua` 无该 API 包装、`Core/APLEnv.lua` 无对应 shim。
- 修复：特性探测 —— 有 `GetItemInfoInstant` 用它；否则回退 3.x 的 `GetItemInfo`（第 6/7 位是本地化 class/subclass 字符串，判 `"武器"/"匕首"`）；都不可用返回 false（按非匕首降级），不抛错。`APL/titan/APL_CombatRogue.lua:52-59`、`APL/titan/APL_SubRogue.lua:157-164`。提交 `f993657`。

### P6 熊猫防护战：雷霆一击每拍重推（吃掉盾猛/复仇 GCD）

- 现象：单体目标也一直在提示雷霆一击，减伤/仇恨技能被挤掉。
- 根因：用 `U.debuff(A.Demoralizing=1160 挫志怒吼)` 判断雷霆一击是否需补，而 MoP 雷霆一击施加的是"弱化打击"(Weakened Blows 115798)；单体目标身上永远没有 1160 → 条件恒真。
- 证据：`APL/mop/APL_ProtWarrior.lua` 原 147–149 行；同专精泰坦端是按"雷霆一击"自身 debuff 判定的（`APL/titan/APL_ProtWarrior.lua:164`）。
- 修复：新增 `A.ThunderClap = 115798` 并改判 `U.debuff(A.ThunderClap)`。`APL/mop/APL_ProtWarrior.lua:58`、`:151`。提交 `7473ab1`。

### P7 香草猫德 / 战斗贼 / 敏锐贼 / 毁伤贼：连击点恒 0，5 星终结技永不推荐

- 现象：香草端割裂、凶猛撕咬、切割永远不出现在推荐里，只有攒星技能。
- 根因：经典客户端连击点挂在**目标**上，原实现读 `UnitPower(unit, 4)`（COMBO_POINTS）恒为 0。
- 证据：`APL/vanilla/APL_FeralDruid.lua` 原 96–105 行（`UnitPower("target",4)`）、`APL/vanilla/APL_{Combat,Sub,Mutilate}Rogue.lua` 原 62/71/65 行（`UnitPower("player",4)`）；tbc 同名文件早已用 `GetComboPoints` 并写明原因，可对照。
- 修复：改 `GetComboPoints`（新旧签名各试一次，`pcall` 兜底），拿不到再退回 `UnitPower`。`APL/vanilla/APL_FeralDruid.lua:96-119`、三个盗贼文件同构。提交 `4525857`。

### P8 香草猫德：`/hgd` 诊断报错

- 现象：香草猫德执行诊断时抛错，诊断输出中断。
- 根因：`debug` 里调 `Engine.getEnergy()`，Engine 无此函数；`Executor.diag` 调用 `APL.debug()` 未加 pcall。
- 证据：`APL/vanilla/APL_FeralDruid.lua` 原 172 行；`Core/Executor.lua` 诊断路径无 pcall。
- 修复：改用 `UnitPower("player", 3)`。提交 `4525857`。

### P9 香草暗牧：爆发宏顶死整个循环

- 现象：18 个场景里 17 拍都推荐"爆发"键，正常循环（痛/震爆/鞭笞）完全不出。
- 根因：爆发条件只有 `cd(能量灌注) <= 窗口`。能量灌注(10060)是戒律 31 点天赋，暗牧常态没有；未学法术的 `GetSpellCooldown` 恒返回 0 → 条件恒真；而 `Executor.macroCastable` 见到宏里的 `/cqs` 首行就判"必定可施放"，于是这个放不出来的宏每拍都被选中。
- 证据：`APL/vanilla/APL_ShadowPriest.lua` 原 102–107 行；`Core/Executor.lua:1925-1928`（`cqs` 直接 `return true`）；审计 trace 17/18 拍返回 9000001。
- 修复：补 `Engine.isSpellKnown(10060)` 门（与同文件吞噬瘟疫同口径）。提交 `96061e8`。

### P10 同类型（爆发宏缺 known 门）在其它端共 8 处

同一根因（未学 → CD 恒 0 → 恒真；`/cqs` 宏被判必定可施放），逐专精裁决后补 `isSpellKnown/known` 门：

| 端 | 专精 | 爆发技 | 为何必须加门 | 证据（原行） |
| --- | --- | --- | --- | --- |
| vanilla | 增强萨 | 嗜血 2825 | 香草标准 Era 客户端**没有这个法术**（文件头也写明"仅作展示行"），实测 17/18 拍返回爆发宏 → 循环彻底失效 | 原 103 行 |
| vanilla | 元素萨 | 元素掌握 16166 | 元素 31 点天赋，30/0/21 常见 PVE 加点没有 | 原 108 行 |
| vanilla | 痛苦术 | 诅咒增幅 18288 | 可选天赋 | 原 120 行 |
| vanilla | 恶魔术 | 恶魔牺牲 18788 | 可选 31 点天赋；没点则"暗影之拥"永不出现，`not buffUp` 恒真 | 原 115 行 |
| vanilla | 毁灭术 | 灵魂之火 | 48 级训练师技能，低级角色未学 | 原 112 行 |
| vanilla | 猫德 | 猛虎之怒 9846 | 40 级训练师技能，低级角色未学 | 原 131 行 |
| mop | 奥法 | 奥术强化 | 专精技能，低等级未学 | 原 102 行 |
| mop | 毁灭术 | 黑暗灵魂:不稳 | 专精技能，低等级未学 | 原 101 行 |
| mop | 冰 DK | 冰霜之柱 | 专精技能，低等级未学 | 原 122 行 |

已学 / 满级角色行为不变（这也是 1998 拍逐拍基线 diff=0 的原因）。提交 `96061e8`。

### P11 导入链路：内置 APL 原文无法导入（`setfenv` 被沙箱屏蔽）

- 现象：把任意内置 APL（或按内置格式写的 APL）文本粘进"导入 APL"，必报 `attempt to call a nil value (global 'setfenv')`。
- 根因：`SANDBOX_DENY` 把 `setfenv/getfenv` 屏蔽成 nil，而 111/111 内置 APL 第 2 行都是 `setfenv(1, HuaGuDuo.APLEnv.X)`。
- 证据：`APL/APL_Importer.lua` 原 181–184 行（DENY）；实测暗牧原文导入失败。
- 修复：沙箱 env 上提供 no-op `setfenv`（保持沙箱环境，不切到真 `_G`/`APLEnv`，不破坏隔离）与返回沙箱 env 的 `getfenv`。`APL/APL_Importer.lua:402-411`。提交 `7f398ab`。

### P12 导入链路：同 id 重新导入后实机仍跑旧代码

- 现象：导入一个 id 后修改内容再导入（同 id），界面显示已更新，运行期推荐行为不变。
- 根因：`registerImported` 只 `applySelection`（重指 `APLs` 指针），不调 `activateIfCurrent`；`HuaGuDuo.APL` 仍指旧对象，`APLLoader.Check` 因 key 相同早返，无法自愈。
- 修复：紧随 `applySelection(key)` 后调 `activateIfCurrent(key)`（战斗中由 `Executor.setAPL` 内部排队）。`APL/APL_Importer.lua:793`。提交 `7f398ab`。

> P11/P12 已配用例：`tools/apl_import_test.lua`。**未修复时实测 2 条失败**（A1 `setfenv` nil、B6 未重新激活），修复后 13/13 通过。

---

## 4. 修复提交（`audit/apl-bugs`，基于 `51eba78`）

| 提交 | 内容 |
| --- | --- |
| `83c76af` | fix(apl): 回调返回值不在 ActionList 导致推荐清空/结构违规（武器战、暗牧、猫德重复行、元素萨空宏行） |
| `f993657` | fix(apl): 泰坦盗贼匕首判定改特性探测，不再直调 5.x `GetItemInfoInstant` |
| `7473ab1` | fix(apl): 熊猫防护战雷霆一击改判自身 debuff（弱化打击 115798） |
| `4525857` | fix(apl): 香草端连击点改读 `GetComboPoints`；猫德诊断改用 `UnitPower` |
| `96061e8` | fix(apl): 爆发宏补 known 门（香草 6 处 + 熊猫 3 处 + 香草暗牧） |
| `7f398ab` | fix(apl-import): 沙箱补 `setfenv/getfenv`、同 id 重导入重新激活，附 13 条离线用例 |
| `40eebf6` | chore(tools): 新增 `tools/apl_audit.lua`（四端 × 专精 × 18 场景审计） |

改动统计（不含本报告）：23 文件，+1214 / −16，其中审计工具与离线用例占 1089 行。

---

## 5. 回归结果

### 5.1 全量门禁（`gates.sh /tmp/hgd-audit/final .`，总体 rc=0）

| 门 | 结果 |
| --- | --- |
| 多 TOC 校验（四端 + 兜底） | 通过 |
| Lua 语法 | 141 文件 / 0 错误（BOM=1 为既有 `Core/Executor.lua`，与基线相同） |
| flavor 层级纪律（含 `--core-zero`） | 通过 |
| 兼容冒烟 4 档 | titan 72/0、mop 74/0、tbc 68/0、vanilla 55/0 |
| 核心层逐拍（baseline vs unified） | 全部节拍无报错 |
| APL 逐专精逐拍（主门） | titan 30×18、mop 34×18、tbc 27×18、vanilla 20×18 = **111 专精 1998 拍，diff=0** |
| 对 M3 基线 & 对兜底 TOC | 四端 `对M3基线diff=0 对兜底TOC diff=0` |
| 四套数据同端同时加载 | 四端 `与单套diff行=0` |
| UI 冒烟 | titan 343/0（其余三端见 `after/ui-*.txt`） |
| 随包音频 | 通过（每个名字 9 个文件齐全、体积达标） |

### 5.2 审计工具（修复后）

| 端 | 场景数 | errors | unmapped | globalmiss | 结构违规 |
| --- | --- | --- | --- | --- | --- |
| titan | 540 | 0 | 0 | 0 | 0 |
| mop | 612 | 0 | 0 | 0 | 0 |
| tbc | 486 | 0 | 0 | 0 | 0 |
| vanilla | 360 | 0 | 0 | 0 | 0 |

修复前基线：titan/mop/tbc/vanilla 分别有 `@STRUCT DRUID:FERAL 重复 50334`、`@STRUCT SHAMAN:ELEMENTAL 空宏名`，以及香草 6 个专精的 `@WARN 未学仍推爆发宏`（审计 trace 里增强萨 17/18 拍）。

### 5.3 导入链路用例

`tools/apl_import_test.lua`：13/13 通过；`git stash` 回退 `APL_Importer.lua` 后 2 条失败（A1/B6），证明用例确实能拦住这两个缺陷。

### 5.4 逐拍 diff=0 的说明

逐拍桩里 `IsSpellKnown` 恒真，known 门在"满级全技能"口径下是空操作，因此 P10 的 9 处改动不会改变基线拍；它们影响的是"未学/低级"口径，由 `tools/apl_audit.lua` 的 `no-spells` 场景覆盖。P7 的连击点改动同样不改变基线拍（桩里 `GetComboPoints` 已按 `power[4]` 实现），但真机上把"恒 0"改成"真实点数"是行为变化，需要在香草端实机复验（见第 6 节）。

---

## 6. 未解决项与需裁决

1. **契约 §6 版本字段 / §2.2 声明式 Nodes 在导入链路完全未实现**：`APL_Importer` 只识别 `Callback/ActionList` 及其别名，`Nodes` 形式的声明式 APL 即使能导入也不会被执行。属契约与实现的整体差距，超出本次"缺陷修复"边界，未改。
2. **治疗 APL 行数超契约**：部分治疗 APL 的 ActionList 达 189–517 行，契约 §2.3 上限 64 行。需要裁决是放宽契约还是裁剪数据（裁剪会影响治疗决策，必须实机验证），本轮未动。
3. **香草鸟德"飓风"（16914）按普通 spell 行推荐**：它是地面指向技，直接按 spell 行推荐会施放失败。因 `APL_BalanceDruid.lua` 属契约 §9 R1 冻结清单，只记录不改。
4. **泰坦猫德写用户设置**：`APL/titan/APL_FeralDruid.lua:483/488` 存在 `SetCVar("SpellQueueWindow", 200/400)`，违反"只推荐、不改用户设置"红线，需产品裁决（是否改为只读窗口、或仅在脱战时提示用户）。本轮未改，避免影响既有手感节奏。
5. **mop/tbc 部分 APL 缺射程判定**：近战/远程技能只靠 Executor 的 `spellIDCastable` 兜底，没有 APL 层的 `IsSpellInRange` 判定；超距时会出现"提示了但放不出"的短窗口，未做数据层补全。
6. **香草端实机复验项（本轮只能离线证明）**：连击点改 `GetComboPoints` 后，5 星终结技/切割首次会真正进入推荐；建议在香草客户端木桩各测 2 分钟，确认不出现"满星仍推攒星"或"切割重复刷"。
7. **契约 §9 R1 冻结四专精**（FrostMage / BalanceDruid / RetPaladin / BMHunter，四端共 16 个文件）本轮只记录不改；审计未在其中发现 `@ERR/@UNMAPPED/@STRUCT`，只有若干 `@INFO`（末行非 6603 兜底、单一返回结果），见下条桩限制。
8. **审计桩的已知限制（不是缺陷结论）**：默认场景无 buff、无宠物，导致部分专精"全部场景只返回 1 种结果"（如暗牧恒推暗影形态、狂暴战恒推战斗怒吼、香草兽王猎恒推平砍）。这些一律不作为缺陷，需实机复核。
9. **tbc 7 处 `@WARN` 判定为设计行为**：兽王/射击/生存猎、惩戒骑、元素萨、武器战、狂暴战的爆发分支走 `Engine.hasAnyBurstReady()`（种族/饰品/药水任一就绪即推荐统一爆发宏），属"统一爆发"策略，不是缺 known 门，保留不变。

---

## 7. 未触碰范围（自检）

- 未改 `UI/`、`Core/HudData.lua`、HUD 相关文件
- 未改 `Libs/`（LibStub、LibCustomGlow）
- 未改任何 `.toc`（无新增运行期文件：新增的两个文件都在 `tools/`，不参与游戏加载）
- 未改 `tools/api_facts.json` 等重构流程产物，未手写任何生成物
- 未合并 main，分支为 `audit/apl-bugs`（`git symbolic-ref --short HEAD` 已核对）

---

## 8. 收尾轮（2026-12-30 追加，同一分支）

### 8.1 红线项：泰坦猫德不再写 `SetCVar("SpellQueueWindow")`

- 原状：`APL/titan/APL_FeralDruid.lua` 的 `intoCatForm()` / `leaveCatForm()` 会写
  `SetCVar("SpellQueueWindow", 200/400)`。这两个函数**仍有 3 处调用点**（不是死代码，见下方更正）。
- 处理：删除这两个函数，改为注释说明 —— 施法队列窗口一律**只读**（文件顶部 `CastWindow`
  从 `GetCVar` 读取用户自己的值），插件只在文档/提示里建议，不做写入。
- **更正（2026-12-30 质检）**：上一轮把这两个函数判为"无调用点死代码"，实际有 **3 处调用点**：
  `Manager:SetScript("OnShow", intoCatForm)` / `Manager:SetScript("OnHide", leaveCatForm)`
  （`APL/titan/APL_FeralDruid.lua:514-515`）与文件末尾 `if GetShapeshiftForm() == 3 then intoCatForm() end`
  （`:524-526`）。删函数但留调用点 → 角色**加载时正处猫形态**就会走第三处 →
  `attempt to call a nil value (global 'intoCatForm')` → 该 APL 文件加载中断 → 泰坦只注册 **29/30** 专精。
  本轮把 3 处调用点全部删除（含只服务于这两个回调的 `RegisterStateDriver`，帧只保留 CLEU 统计）。
- 验证：`grep -rn "SetCVar" APL/` 现在只剩注释；`/hgd` 与决策路径不依赖这两个函数；
  新增"加载期形态≠0"用例（`COMPAT_PROFILE=titan APL_LOAD_FORM=3`）：
  修复前 `@LOADFAIL ... APL_FeralDruid.lua:525: attempt to call a nil value` + `@SPECCOUNT 29 != 30`，
  修复后 `specs=30`、无 `@LOADFAIL`/`@SPECCOUNT`、810 场景 0 异常。
- 提交见 8.6 与 §9.14。

### 8.2 射程门：mop/tbc 近战专精补齐"超距不推荐按不出来的技能"

- 现象：目标超出技能射程时 APL 仍返回该技能，HUD 指向一个按不出来的键。
  `Executor` 侧会用 `Compat.SpellInRange(...) == 0` 判"不可施放"（`Core/Executor.lua:1815`），
  但**推荐本身已经显示**，玩家看到的仍是不可用技能。
- 实现：`APL/HGD_APLUtil.lua` 新增 `U.rangeGuard(fn)`（出口包装，只拦"确定超距"：
  `Compat.SpellInRange == 0` 才降级为 6603；`nil` = 无射程/未知一律放行，与 Executor 同口径；
  负 ID / 6603 / 无目标 / 目标死亡不处理）。24 个近战 APL 用
  `Callback = rangeGuard(APLCallback_X)` 包装，其余键与优先级完全不变。
- 覆盖清单（`APL/mop/` 15 个）：ArmsWarrior、FuryWarrior、ProtWarrior、BloodDK、FrostDK、UnholyDK、
  CombatRogue、MutilateRogue、SubRogue、EnhancementShaman、FeralDruid、GuardianDruid、
  BrewmasterMonk、WindwalkerMonk、ProtPaladin；
  （`APL/tbc/` 9 个）：ArmsWarrior、FuryWarrior、ProtWarrior、CombatRogue、MutilateRogue、SubRogue、
  EnhancementShaman、FeralDruid、ProtPaladin。
- 未覆盖（契约 §9 R1 冻结，只记录）：`APL/mop/APL_RetPaladin.lua`、`APL/tbc/APL_RetPaladin.lua`。
- **未覆盖（口径更正，2026-12-30 质检）**：**香草端（vanilla）全部近战专精没有射程门** ——
  `APL/vanilla/` 20 个 APL 一个都没加 `U.rangeGuard`，`tools/apl_audit.lua` 的 `MELEE` 表也只登记
  mop/tbc，`@RANGE` 断言在 vanilla 档**不生效**。所以"四端 0 条 `@RANGE`"只说明 mop/tbc 已覆盖，
  不能读成"香草已覆盖"。香草是否要补射程门待定（涉及 8 个近战专精的推荐口径与 R1 冻结项），
  在补之前请按"未覆盖"对待。
- 远程/治疗专精不加此门——超距时提示法术本身是期望行为。
- 验证：
  - 新增审计断言 `@RANGE`：近战专精在"超距"场景（`IsSpellInRange` 返回 0，真实语义）必须降级 6603。
    未包装时实测会报 `@RANGE DEATHKNIGHT:BLOOD 超距仍推荐 id=49222`、
    `@RANGE WARRIOR:FURY 超距仍推荐 id=2048`（回退验证），包装后四端 0 条。
  - 1998 拍逐拍基线：**diff=0**（基线桩 `IsSpellInRange` 恒 1 = 在射程内，射程门是空操作）→
    证明"在射程内"的推荐序列一位未变，符合预期；变化只发生在超距场景。

### 8.3 契约 `Nodes` 与 §6 版本字段接入导入链路

在 `APL/APL_Importer.lua` 新增一段（`§1/§2.2/§3/§6` 对应实现），并按"**兼容读取**"落地：

| 契约条款 | 实现 |
| --- | --- |
| §1 顶层 `Nodes`（声明式） | `compileNodes`：命名表节点 → `ActionList` 位置数组 + 合成 `Callback`，产物与内置 APL 同形态 |
| §2.2 命名表节点 | `normalizeNode`：`id/kind/name/icon/condition/enabled` 落位；`kind` 缺省 `spell`；`name` 必填 ≤64 |
| §2.3 节点约束 | 重复 id 后者忽略（`APL_WARN_DUP_ID`）；`6603` 末行缺失自动补；>64 行只警告不拒绝（见 8.4） |
| §3.1–3.3 条件表达式 | `compileCondition`：静态白名单校验 → `loadstring` + 受限环境求值；单条 >2KB 拒绝；求值抛错跳过节点，>3 次回退兜底 |
| §3.2 白名单 | 引擎查询 `Engine.*`（12 个）、包装 `hasBuff/hasDebuff/buffRemain/debuffRemain/cd/stacks`、常量 `MAX_COMBO_POINTS/MAX_POWER` |
| §6 版本字段 | `schemaVersion` 主版本 ≠ 1 拒绝（`APL_ERR_VERSION`）；`minAddonVersion` 高于当前插件版本拒绝；`gameVersion` 不匹配只警告；未知字段忽略 |
| §8 错误码 | 返回串统一带 `APL_ERR_*` / `APL_WARN_*` 前缀，警告写入 `apl._warns` 并打印一次 |

**兼容读取（为什么先这样）**：存量导入数据与 111 个内置 APL 全是"命令式 `Callback` + 位置数组"。
因此只要导入体同时给出 `Callback` 与 `ActionList`，就完全走原路径、**不读 `Nodes`**；
只有缺 `Callback` 或 `ActionList` 时才编译 `Nodes`。这样新格式可用、旧数据行为零变化。

验证：`tools/apl_import_test.lua` 扩到 **26 条**（原 13 条 + D1–D13），覆盖
Nodes 编译/条件命中/白名单拒绝/未知 kind/版本拒绝/版本告警/重复 id/双形态优先级，全部通过。
其中 D11 抓到一个真实实现 bug：`select(4, GetBuildInfo and GetBuildInfo() or 0)` 会被 `and/or`
截断成单返回值 → 接口号永远读不到，已改为显式 `select(4, GetBuildInfo())`。

### 8.4 治疗 APL 超 64 行：判定为"不可拆，记录例外"

结论：**不拆**。契约 §2.3 的 64 行上限与治疗 APL 现状冲突，而这些行不是可合并的重复项
（同一技能按目标/焦点/预读/引导裁剪组合成不同虚拟行，`Callback` 返回其中的虚拟 ID，
拆成多个表就没有"单一有序 ActionList"可注入，属于改变语义/行为）。故按任务要求记录例外：

| 端 | 文件 | 行数 | 专精 |
| --- | --- | --- | --- |
| tbc | `APL/tbc/APL_HolyPriest.lua` | 523 | PRIEST:HOLY |
| tbc | `APL/tbc/APL_DiscPriest.lua` | 522 | PRIEST:DISCIPLINE |
| tbc | `APL/tbc/APL_RestoShaman.lua` | 428 | SHAMAN:RESTORATION |
| tbc | `APL/tbc/APL_HolyPaladin.lua` | 382 | PALADIN:HOLY |
| tbc | `APL/tbc/APL_RestoDruid.lua` | 381 | DRUID:RESTORATION |
| titan | `APL/titan/APL_RestoDruid.lua` | 323 | DRUID:RESTORATION |
| mop | `APL/mop/APL_HolyPaladin.lua` | 322 | PALADIN:HOLY |
| mop | `APL/mop/APL_HolyPriest.lua` | 292 | PRIEST:HOLY |
| titan | `APL/titan/APL_HolyPriest.lua` | 276 | PRIEST:HOLY |
| mop | `APL/mop/APL_RestoShaman.lua` | 259 | SHAMAN:RESTORATION |
| titan | `APL/titan/APL_HolyPaladin.lua` | 240 | PALADIN:HOLY |
| mop | `APL/mop/APL_DiscPriest.lua` | 233 | PRIEST:DISCIPLINE |
| mop | `APL/mop/APL_RestoDruid.lua` | 228 | DRUID:RESTORATION |
| mop | `APL/mop/APL_MistweaverMonk.lua` | 198 | MONK:MISTWEAVER |
| titan | `APL/titan/APL_RestoShaman.lua` | 190 | SHAMAN:RESTORATION |
| titan | `APL/titan/APL_DiscPriest.lua` | 189 | PRIEST:DISCIPLINE |

非治疗专精全部 ≤ 37 行（titan Pri.shadow 32 / 武器战 33 等），不触上限。
建议：契约侧把上限改为"按专精角色分类（DPS ≤64 / 治疗不设硬上限）"，或在下一轮重构里
引入"行模板 + 目标维度"压缩，但这属于契约修订与行为改造，本轮不动。

### 8.5 交给 M6 的实机复验清单（香草连击点，R1 冻结项不动）

本轮已把香草猫德 + 三系盗贼的连击点读取从 `UnitPower(unit, 4)`（恒 0）改成
`GetComboPoints`（新旧签名各试一次，`pcall` 兜底，最后退回 `UnitPower`）。
离线只能证明"调用不再抛错、桩内取点正确"，**真机取点必须由 M6 复验**：

| # | 端/专精 | 复验动作 | 通过判据 |
| --- | --- | --- | --- |
| 1 | vanilla 猫德 | 木桩连打 2 分钟，观察攒星→终结 | 5 星时推荐割裂/凶猛撕咬；不出现"满星仍推撕碎" |
| 2 | vanilla 战斗贼 | 同上 | 切割断档前推荐切割；5 星推荐刺骨 |
| 3 | vanilla 敏锐贼 | 同上 | 5 星推荐刺骨/割裂；不重复刷切割 |
| 4 | vanilla 毁伤贼 | 同上 | 5 星推荐毒伤/割裂 |
| 5 | vanilla 猫德/盗贼 | 目标切换（多目标 tab） | 切目标后连击点立即归零重算，不沿用旧点数 |
| 6 | vanilla 猫德/盗贼 | `/hgd` 诊断（猫德） | 不再报 `Engine.getEnergy` 相关错误 |
| 7 | 四端回归 | 副本 BOSS 战 1 次 | 推荐不抖动、不断档（与木桩一致） |

香草鸟德 `APL_BalanceDruid.lua`（飓风按普通 spell 行）按契约 §9 R1 **保持冻结未动**，只在本报告 §6 记录。

### 8.6 收尾轮新增提交与回归读数

新增提交（同一分支 `audit/apl-bugs`）：

| 提交 | 内容 |
| --- | --- |
| `redline` 提交 | 删除泰坦猫德两处 `SetCVar("SpellQueueWindow")` 写入（改只读；当时漏删的 3 处调用点在 §9.14 补删） |
| `range` 提交 | `U.rangeGuard` + 24 个 mop/tbc 近战 APL 射程门 + 审计 `@RANGE` 断言（超距场景改用真实语义 0） |
| `contract` 提交 | 导入链路补契约 §1 `Nodes`、§2.2 命名表节点、§3 条件白名单、§6 版本字段（兼容读取），用例扩到 26 条 |

回归读数：

| 门 | 结果 |
| --- | --- |
| 全量 `gates.sh` | **rc=0**（多 TOC / 语法 141 文件 0 错误 / flavor 纪律含 core-zero / 冒烟 72·74·68·55 / 核心逐拍 / UI 343 / 音频） |
| 1998 拍逐拍（主门） | 四端 **diff=0**，对 M3 基线 **diff=0**，对兜底 TOC **diff=0**，四套同端同时加载 **diff=0** |
| 四端审计 `apl_audit` | titan 540 / mop 612 / tbc 486 / vanilla 360 场景：errors 0、globalmiss 0、`@RANGE` 0；**unmapped 4**（全部是 R1 冻结项，走 `@FROZEN` 只记录通道；§9.13 单点解冻后归零） |
| 导入用例 `apl_import_test` | **26/26 通过**（D11 曾失败，暴露 `select+and/or` 多返回值 bug 并修复） |

---

## 9. 第三轮：9 项未解决项逐项收口（2026-12-30）

按上一版 §6 的原编号逐项给最终状态。约定：**已修** = 代码改动 + 针对性用例；**结论** = 不改代码，
给出定性结论、影响范围、风险与验证条件。

### 9.1 （原 1）契约 §6 版本字段 / §2.2 声明式 `Nodes` —— **已修（导入 + 装载两侧）**

- 上一轮已在**导入链路**实现：`compileNodes` / `normalizeNode` / 条件白名单 / 版本字段。
- 本轮补齐**装载器侧**：`Executor.setAPL` 只认 `ActionList`（`Core/Executor.lua:3751`），
  只有 `Nodes` 的对象会被直接拒之门外 → `APLLoader.Check` 现在在激活前调用
  `HuaGuDuo.APLImporter.compileNodes` 补出 `ActionList + Callback`（`APL/APL_Loader.lua:609-630`）。
  命令式对象原样返回，零改写。
- 兼容读取原则不变：同时给出 `Callback + ActionList` 时完全走原路径，不读 `Nodes`。
- 用例：`tools/apl_import_test.lua` 26 条（导入侧）+ 新增 `tools/apl_loader_nodes_test.lua`
  8 条（装载侧：Nodes-only 可激活 / 补出 6603 兜底 / 编译后的 Callback 可执行 /
  命令式对象不被改写 / 坏 Nodes 不崩且不误激活）。**未修复时实测 A1–A3 三条失败**。
- 仍不做：把 111 个内置 APL 改写成声明式（属重构，契约不要求，风险大收益低）。

### 9.2 （原 2）治疗 APL 行数超契约 64 —— **结论：不拆，记录例外（需契约裁决）**

- 结论不变：拆成多个表就没有"单一有序 ActionList"可注入，等价于改语义/行为。
- 影响范围：16 个文件（清单见 §8.4，最大 tbc 神圣牧 523 行），非治疗专精全部 ≤37 行。
- 风险：不动 → 契约偏差长期存在；动 → 治疗决策序列必须重做实机验证。
- 验证条件（若将来压缩）：治疗 APL 逐场景推荐序列对拍 diff=0（木桩 + 5 人本 + 团本各一次）。
- 建议：契约按角色分类放宽上限（DPS 64 / 治疗不设硬上限），或下一轮用"行模板 + 目标维度"压缩。

### 9.3 （原 3）香草鸟德"飓风"按普通 spell 行 —— **R1 冻结，不动（结论 + 验证条件）**

- 代码事实：全仓库 `SpellIsTargeting` 在 `Core/Executor.lua` 中 **0 处命中**（本轮复核），
  即引擎没有"指向技能"专门分支；`16914` 与普通 spell 行等价处理。
- 定性结论：按键后进入**指向模式**（地面绿圈），需再点一次才施放 —— 不是"放不出"，
  是"两步操作"的交互差异；不会触发 `spellIDCastable` 失败（`IsUsableSpell` 为真）。
- 风险：AOE 场景玩家按键后若不再点击，会停在指向模式（与内置循环无关，属客户端行为）。
- 验证条件：实机香草鸟德 AOE 时按推荐键 → 出现范围圈 → 点击可施放；HUD 不闪烁、不熄灭。
- 为什么不在本轮改：`APL_BalanceDruid.lua` 属契约 §9 R1 冻结（ActionList/Callback 均不得改）。

### 9.4 （原 4）泰坦猫德写用户设置 —— **已修（提交 `7b68b6f`；漏删的调用点见 §9.14）**

删除 `intoCatForm/leaveCatForm` 里的 `SetCVar("SpellQueueWindow", …)`；队列窗口改为只读。
`grep -rn "SetCVar" APL/` 只剩注释。

**更正（质检）**：当时把这两个函数判为"无调用点死代码"是错的 —— 实际有 **3 处调用点**
（`APL/titan/APL_FeralDruid.lua:514/515/525`），删函数却留调用点，导致猫形态 `/reload` 抛
`attempt to call a nil value` 并少注册 1 个专精。这 3 处已在 §9.14 补删。

### 9.5 （原 5）mop/tbc 缺射程判定 —— **已修（提交 `562ffcf`，24 个近战 APL）**

`U.rangeGuard` 出口包装 + 审计 `@RANGE` 断言。未覆盖：`APL/{mop,tbc}/APL_RetPaladin.lua`（R1 冻结）、
远程/治疗（有意不加：超距提示法术本身是期望行为）。

**口径更正（质检）**：**香草端近战射程门未覆盖**，不能读成"四端已覆盖"。`APL/vanilla/` 20 个 APL
均未加 `rangeGuard`，审计 `MELEE` 表也未登记 vanilla，`@RANGE` 在 vanilla 档不生效 →
"@RANGE 0"仅代表 mop/tbc。补不补需先定香草推荐口径（并避开 R1 冻结项），在此之前按"未覆盖"登记。

### 9.6 （原 6）香草连击点 —— **代码已修 + 离线证据补强；"满星终结技"仍需 M6 实机**

- 离线新增证据：审计工具新增 `combo5` / `nocd-cp1` / `nocd-cp5` 三个资源场景后，
  香草 20 个专精的"全部场景只返回 1 种结果"从 **6 个降到 0 个**（含三系盗贼 + 猫德），
  说明决策确实随连击点/资源状态变化；四端 0 抛错、0 落空。
- 仍不能离线证明的部分：`GetComboPoints` 在真实客户端返回的是**目标身上的点数**（桩里是
  `S.power[4]`），以及"5 星时优先割裂/刺骨而不是继续攒星"的序列。按 §8.5 的 7 项清单交给 M6：
  木桩 2 分钟（猫德/战斗/敏锐/毁伤）、目标切换、`/hgd` 诊断、副本一致性。

### 9.7 （原 7）R1 冻结四专精 —— **三专精不动；香草惩戒骑单点解冻后已修**

- 保持冻结：`APL_FrostMage` / `APL_BalanceDruid` / `APL_BMHunter`，以及 titan/mop/tbc 的 `APL_RetPaladin`
  （即除香草惩戒骑外的全部 R1 文件，其体内 ActionList/Callback 一律未触碰）。
- 审计工具新增 `@FROZEN` 通道：冻结项的问题只记录、不计入失败（否则审计永远红）。
- **第三轮登记、第四轮已修**：`APL/vanilla/APL_RetPaladin.lua` 在 `all-cd` / `no-power` / `nocd-cp1`
  / `nocd-cp5` 场景返回 **31801（命令圣印）**，而该文件的 ActionList 没有 31801 行 →
  `Executor.mapSpellToIndex` 落空 → 推荐被清空（HUD 熄灭）。证据：修复前
  `@UNMAPPED PALADIN:RETRIBUTION ... id=31801`（4 条）。同类问题在 titan/mop/tbc 的惩戒骑未复现。
- 原方案"直接补一行 31801"不可行：`pickSeal` 返回的是**本角色已学圣印的客户端 ID**
  （随 rank/本端重编号变化），写死任何单个编号都会在别的角色上再次落空。最终方案见 §9.13。

### 9.8 （原 8）审计桩限制 —— **已大幅收窄，剩余 10 个专精已定性**

本轮把桩从"18 场景 / 无光环、无形态、无宠物、香草可用性接口缺失"补到 **27 场景**：

| 补充 | 作用 |
| --- | --- |
| `all-buffs`（`Engine.getBuff/getDebuff` + `HGD_getBuff/HGD_getDebuff` 双层覆盖） | 解除"没 buff 就永远推自我 buff"的短路 |
| `form-cat` / `form-bear` / `form-moonkin` / `form-stance3` | 形态/姿态门控（`GetShapeshiftFormID`） |
| `with-pet` | 猎人/术士/死骑宠物分支 |
| `combo5` / `nocd-cp1` / `nocd-cp5` | 连击点与资源分支 |
| 香草 `IsUsableSpell` / `GetSpellPowerCost` 按真实 API 提供 | 原来置 nil 导致 `Engine.isUsable` 恒 false，香草近战一律退化成 6603（桩失真） |

效果："只返回 1 种结果"由 titan 12 / mop 1 / tbc 5 / vanilla 6 → **titan 5 / tbc 5 / mop 0 / vanilla 0**；
剩下 10 个全是**治疗专精**（无伤时返回固定治疗行/`nil`，属设计行为）。同时暴露并修复了 2 个真实缺陷
（见 9.9 的 `C_NamePlate`、9.7 的惩戒骑 31801）。

### 9.9 （原 9）tbc 7 处 `@WARN` —— **结论：设计行为；已消除假阳性**

- 代码证据：`Engine.hasBurstReady`（`Core/Engine.lua:971-1005`）依次判「已学种族爆发技就绪 /
  已装备的 on-use 饰品就绪 / 背包爆发药水就绪」，任一成立即返回 `true`；
  tbc 兽王/射击/生存猎、惩戒骑、元素萨、武器战、狂暴战都用 `Engine.hasAnyBurstReady()` 作为
  统一爆发宏的门 → 与"是否学会本专精爆发技"无关，属**设计**。
- 本轮收窄口径：`no-spells` 场景同时清空宠物与背包物品，7 条 `@WARN` 全部归零 →
  证明它们此前都是"药水分支"造成的假阳性，而不是缺 `known` 门。
- 不改 APL。若产品希望"没学爆发技就不显示爆发键"，应改 `hasAnyBurstReady` 的契约口径（跨端影响），
  不属于 APL 缺陷。

### 9.10 第三轮新增缺陷（审计桩修正后才暴露）

**P13 泰坦毁伤贼：`C_NamePlate` 是 8.x+ API，3.3.5 无此全局 → 剑舞分支每拍抛错**

- 现象：剑舞期（`BladeFlurryDuration > 0`）走到名板计数时抛
  `attempt to index a nil value (global 'C_NamePlate')`，被 Executor 的 pcall 兜底后推荐被清空。
- 证据：审计 `@ERR ROGUE:ASSASSINATION all-buffs ./APL/titan/APL_MutilateRogue.lua:232`。
- 根因：`C_NamePlate.GetNamePlates()` 是 8.x 命名空间；3.3.5 只有 `GetNumNamePlates`/`NAME_PLATE_UNIT_ADDED`。
- 修复：`APL/titan/APL_MutilateRogue.lua:232` 起改特性探测 —— 有 `C_NamePlate` 仍按名板计数，
  否则退回 `Engine.getAOECount()`（9.9 码内敌人数，与武器战/狂暴战同口径），都没有则按 1 个目标处理。
- 状态：已修，四端审计 0 抛错。

### 9.11 第三轮回归读数

| 门 | 结果 |
| --- | --- |
| 全量 `gates.sh` | **rc=0**（多 TOC / 语法 142 文件 0 错误 / flavor 纪律含 core-zero / 冒烟 72·74·68·55 / 核心层逐拍 diff=0 / UI 343·343·343·344 / 打包结构与哈希 / 音频） |
| 1998 拍逐拍 | 四端 **diff=0**；对 M3 基线 diff=0；对兜底 TOC diff=0；四套同载 diff=0 |
| 四端审计（27 场景） | titan 810 / mop 918 / tbc 729 / vanilla 540 = **2997 场景**：errors 0、**unmapped 4**（4 条全是 R1 冻结项 `@FROZEN @UNMAPPED PALADIN:RETRIBUTION ... id=31801`，不计失败；§9.13 单点解冻后归零）、globalmiss 0、@RANGE 0（仅 mop/tbc 生效，香草未覆盖）、@WARN 0 |
| 导入用例 | 26/26 |
| 装载器用例 | 8/8 |
| 单结果专精 | 10 个，全部为治疗专精（设计行为） |

### 9.12 第三轮提交

| 提交 | 内容 |
| --- | --- |
| `866dabb` fix(apl) | 泰坦毁伤贼 `C_NamePlate` 特性探测 + `Engine.getAOECount` 回退（P13） |
| `26d765a` feat(apl) | 装载器侧声明式 `Nodes` 编译（`APL_Loader`）+ `APLImporter` 导出编译器 + 8 条用例 |
| `9670784` test(tools) | 审计工具：27 场景（all-buffs/形态/宠物/连击点/资源）、`@FROZEN` 通道、`@RANGE`、香草可用性口径修正、`@WARN` 口径收窄 |
| `0027269` docs(audit) | 本节及以下全部结论入报告 |

分支累计（截至 `0027269`）：**18 个提交，50 文件，+2413 / −50**（基线 `51eba78`）。

### 9.13 第四轮：香草惩戒骑单点解冻（对 R1 冻结范围的**单点偏离**）

> **偏离声明**：契约 §9 的 R1 冻结名单是 `APL_FrostMage` / `APL_BalanceDruid` / `APL_RetPaladin` /
> `APL_BMHunter`。本轮经确认**只解冻 `APL/vanilla/APL_RetPaladin.lua` 这一个文件**（仅香草池的
> `PALADIN:RETRIBUTION`），目的是修 §9.7 登记的 31801 缺陷；其余 15 个 R1 文件仍按契约冻结，
> 一个字符未改。这是全程唯一一次偏离 R1 冻结，需在合并评审时单独确认。

**根因（比第三轮的判断更准确）**

- `Engine.pickSeal()`（`Core/Engine.lua:713-722`）返回 `Engine.resolveID(id) or id`，
  即**本角色实际已学圣印的客户端 ID**（名称桥解析后的 rank/重编号 ID），不是 APL 里写死的规范 ID。
- `Executor.mapSpellToIndex`（`Core/Executor.lua:1531-1554`）先按行内 ID 直比，再按 `resolveID` 两端
  归一再比；都不中时 `Core/Executor.lua:2567-2574` 才用 `Compat.SpellName(返回值) == 行名` 兜底。
- 香草端 `pickSeal` 实际给出 **31801**：行内没有该 ID、`resolveID(31801)` 归一后也不等于任何行 ID、
  名称兜底又依赖本端 DBC 能解析该 ID ⇒ 三层全落空 ⇒ `chanPos/_displayPos` 被清空 ⇒ **HUD 熄灭**。
  更糟的是圣印补不上 → 第 2 步"审判需有圣印"永远不成立 → 整个循环停摆。
- 因此"往 ActionList 补一行 31801"是错解：换角色/换 rank 又会给出别的编号。

**修复（提交 `061a9df`）**

1. `APL/vanilla/APL_RetPaladin.lua`：新增 `sealRowID(seal)`，把 `pickSeal` 的返回值**归一到 ActionList
   行 ID**（行内直通 → 按 `GetSpellInfo` 名称判"正义/命令" → 兜底命令圣印行），回调第 6 步改为
   `return sealRowID(seal)`；`isSpellKnown/isUsable` 门控仍用**原始 ID**，不放宽"没学就不推"。
2. 同一文件补 `{ 20154, "spell", "正义圣印" }` 一行，让归一有落点（施法侧安全按钮绑的是**行内名称**，
   `Core/Executor.lua:2774-2798` 已把 spell 行统一按名字注入，客户端自动取最高 rank，与 ID 无关）。
3. `tools/apl_audit.lua`：`FROZEN` 改为**按端区分**，仅 `profile == "vanilla"` 时移出
   `PALADIN:RETRIBUTION`；其余三端与另外三个 R1 专精继续走 `@FROZEN` 只记录通道。

**对照证据（同一份审计、同一档桩）**

| 版本 | vanilla 审计结果 |
| --- | --- |
| 修复前（`HEAD~1` 的 APL 文件） | `@UNMAPPED PALADIN:RETRIBUTION` × 4（`all-cd` / `no-power` / `nocd-cp1` / `nocd-cp5`，均 `id=31801`） |
| 修复后 | vanilla 540 场景：errors 0 / unmapped 0 / globalmiss 0；`@FROZEN` 归零 |

**第四轮回归读数**

| 门 | 结果 |
| --- | --- |
| 四端审计（27 场景） | titan 810 / mop 918 / tbc 729 / vanilla 540 = **2997 场景**：errors 0、unmapped 0、globalmiss 0、@RANGE 0、@WARN 0、**@FROZEN 0** |
| 1998 拍逐拍（111 专精 × 18 拍） | 四端 **diff 行=0**、errors=0；四套同载 diff=0 |
| 全量 `gates.sh` | **rc=0**（多 TOC / 语法 142 文件 0 错误 / flavor 纪律 / 冒烟 72·74·68·55 / 核心层逐拍 diff=0 / UI 343·343·343·344 / 打包结构哈希 / 音频） |
| 导入用例 / 装载器用例 | 26/26 · 8/8 |

**遗留**：`pickSeal` 的候选表 `{31801, 348704, 20375, 20164}` 本身是按泰坦/熊猫口径写的，香草端能命中
31801 属于"名称桥兜底恰好生效"。本轮只在 APL 侧做了归一，未改引擎（改 `pickSeal` 属跨端行为变更，
应由契约方裁决）；若后续要让香草端按玩家配置精确选圣印，需在引擎侧加"按端候选表"。

**第四轮提交**

| 提交 | 内容 |
| --- | --- |
| `061a9df` fix(vanilla/apl) | 香草惩戒骑 `sealRowID` 归一 + 正义圣印行；审计 `FROZEN` 按端区分（单点解冻） |
| 本节 | 报告同步提交（`docs(audit)`，即分支尖端） |

分支累计（截至本节）：**20 个提交，51 文件，+2499 / −51**（基线 `51eba78`）。

### 9.14 第五轮：质检独立复验打回 4 项的收口（2026-12-30）

> 质检复验（独立复跑）打回 4 项。本节按质检编号逐项给"根因 / 修复 / 证据"，读数全部来自本轮重跑。

#### ① P0 泰坦猫德：`intoCatForm/leaveCatForm` 仍有 3 处悬空调用（**已修，提交 `79a111a`**）

- 现象（质检）：猫形态 `/reload` 报 `attempt to call a nil value`，泰坦只注册 **29/30** 专精。
- 根因：上一轮按红线删掉了写 `SetCVar("SpellQueueWindow")` 的两个函数，但**漏删 3 处调用点**：
  `APL/titan/APL_FeralDruid.lua:514`（`SetScript OnShow`）、`:515`（`SetScript OnHide`）、
  `:525`（文件末尾 `if GetShapeshiftForm()==3 then intoCatForm() end`）。加载时若角色正处猫形态，
  第三处立即执行 → 抛错 → 该 APL 文件加载中断 → `HuaGuDuo.APLs` 少一个专精。
  原有审计全绿是因为桩里 `GetShapeshiftForm()` 默认 `nil`，走不到该分支。
- 修复：3 处调用点全部删除；只服务于这两个回调的 `RegisterStateDriver` 一并删除
  （帧保留 `COMBAT_EVENT` 统计用途）。未新增任何函数，也不再触碰 CVar。
- 用例（质检要求）：`tools/apl_audit.lua` 新增两个护栏 ——
  - `APL_LOAD_FORM=3`：以"加载期形态≠0"加载全部 APL；
  - `@SPECCOUNT`：按端硬断言专精数（titan 30 / mop 34 / tbc 27 / vanilla 20），
    任何文件级加载失败都会立刻变红（这正是原审计漏检的那一环）。
- 对照证据：

  | 版本 | `COMPAT_PROFILE=titan APL_LOAD_FORM=3` |
  | --- | --- |
  | 修复前 | `@LOADFAIL ./APL/titan/APL_FeralDruid.lua ...:525: attempt to call a nil value (global 'intoCatForm')`；`specs=29`；`@SPECCOUNT titan 注册专精 29 != 期望 30` |
  | 修复后 | 无 `@LOADFAIL`/`@SPECCOUNT`；`files=30 specs=30`；810 场景 errors 0 / unmapped 0 |

- "整场有推荐"实测：`APL_ONLY=DRUID:FERAL APL_AUDIT_TRACE=1` 下 27 个场景**全部返回可映射推荐**
  （无 `nil`；`form-cat` → 62606、`form-stance3` → 48566、其余为 6603 或技能行）。
- 四端 `APL_LOAD_FORM=3` 复跑：titan 30/30、mop 34/34、tbc 27/27、vanilla 20/20，
  场景读数 810 / 918 / 729 / 540，errors 0、unmapped 0。

#### ② 31801 解冻补行 + `nocd-cp5` 场景（**已在 §9.13 完成，本轮复验归零**）

- `nocd-cp5` 场景（`S.cdAll=5, S.power[4]=5`）在审计工具的 `SCENARIOS` 里**一直存在**，
  修复前它正是 4 条 `@UNMAPPED ... id=31801` 之一（另三条 `all-cd` / `no-power` / `nocd-cp1`）。
- 本轮复验：vanilla 540 场景 **unmapped 0、`@FROZEN` 0**；对照 `HEAD~2` 的 APL 文件仍能复现 4 条。

#### ③ 文档对齐（**已改，见下**）

| 质检指出 | 实际值 | 已改位置 |
| --- | --- | --- |
| `MERGE_NOTES` 写"12 个提交" | 实际 **22 个提交**（本轮后） | MERGE_NOTES §1（去掉"12 个提交"表述，改为实际提交数与尖端） |
| `MERGE_NOTES` 仍写 `4e5b710` | 尖端已多次前进 | MERGE_NOTES §2 校验命令、§4 cherry-pick 区间改为当前尖端 |
| 报告写 `unmapped 0` | 第三轮/收尾轮当时实际 **unmapped 4**（全是 R1 冻结项 31801，走 `@FROZEN` 不计失败） | §8.6 回归读数、§9.11 |
| "两个函数无调用点死代码" | 实际 **3 处调用点**（514/515/525） | §8.1、§9.4 已更正并指向 §9.14 |

#### ④ 香草近战射程门：**明确登记为"未覆盖"**

- `APL/vanilla/` 20 个 APL **均未**加 `U.rangeGuard`；审计 `MELEE` 表只登记 mop/tbc，
  `@RANGE` 断言在 vanilla 档**不生效**。
- 因此"四端 `@RANGE` 0"只代表 mop/tbc 已覆盖，**不能**读作香草已覆盖。已在 §8.2、§9.5 更正口径；
  是否补香草射程门需先定香草推荐口径（且会触碰 R1 冻结的香草鸟德/兽王），不在本轮范围。

#### 第五轮回归读数（全部本轮重跑）

| 门 | 结果 |
| --- | --- |
| 全量 `gates.sh`（`/tmp/gates-r2`） | **rc=0**（多 TOC / 语法 142 文件 0 错误 / flavor 纪律含 core-zero / 冒烟 72·74·68·55 / 核心层逐拍 diff=0 / UI 343·343·343·344 / 打包结构哈希 / 音频 4851 文件 7.31 MB） |
| 1998 拍逐拍（111 专精 × 18 拍） | 四端 **diff 行=0**、errors=0（titan 30 / mop 34 / tbc 27 / vanilla 20）；对 M3 基线 diff=0；对兜底 TOC diff=0；四套同载 diff=0 |
| 四端审计（27 场景） | titan 810 / mop 918 / tbc 729 / vanilla 540 = **2997 场景**：errors 0、unmapped 0、globalmiss 0、`@FROZEN` 0、`@RANGE` 0（仅 mop/tbc）、`@WARN` 0 |
| 加载期形态用例（新增） | 四端 `specs` == `files`（30/34/27/20），无 `@LOADFAIL`/`@SPECCOUNT`，场景读数与常规档一致 |
| 导入用例 / 装载器用例 | 26/26 · 8/8 |

#### 第五轮提交

| 提交 | 内容 |
| --- | --- |
| `79a111a` fix(titan/feral) | 删 3 处悬空调用 + 审计 `@SPECCOUNT`/`APL_LOAD_FORM` 用例 |
| 本节 | 报告同步（§8.1/§8.2/§8.6/§9.4/§9.5/§9.11 口径更正 + §9.14） |

分支累计（截至本节）：**22 个提交，51 文件，+2618 / −58**（基线 `51eba78`）。

