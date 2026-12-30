# RFC · 5.0.0 修复轮 R1 冻结 APL 文件变更批准记录

| 项 | 内容 |
| --- | --- |
| 契约依据 | `contracts/engine_api.md:249` R1「四专精冻结」：`APL_FrostMage.lua`、`APL_BalanceDruid.lua`、`APL_RetPaladin.lua`、`APL_BMHunter.lua` 变更需 RFC + 双签 |
| 涉及分支 | `fix/data-audit-5.0.0-rebuild`（`200ecb2`），已并入 `integration/5.0.0-fixes` |
| 基线 | `ff58b02`（= `v5.0.0`，91 提交） |
| 提出 | 生产（数据审计修复分支） |
| 技术复核 | 质检工程师（本文件 §3，签字） |
| 用户批准 | **2026-12-30 批准**，口径：「四个冻结文件（含 A3/A7 和 A6 的 `APL_BMHunter.lua`、`APL_RetPaladin.lua`，以你 D-1 列出的四个为准）」 |
| 状态 | **已批准；未发布**（见 §5） |

> 本 RFC 的清单以质检缺陷单 **D-1** 为准：原数据审计报告只标了 A3/A7 两个冻结文件，
> 漏记了 A6（CLEU 兼容层）在同一提交 `88cb264` 里改到的 `APL_BMHunter.lua`、`APL_RetPaladin.lua`。
> 补记后冻结文件总数为 **4 个**。

---

## 1. 批准清单（4 个文件，3 个提交）

| # | 文件 | 提交 | 关联项 | 改动性质 | 是否动推荐逻辑 |
| --- | --- | --- | --- | --- | --- |
| 1 | `APL/vanilla/APL_FrostMage.lua` | `69fdc64` | A3 | 语义重写（-47 / +24）：`12472` 由"冰冷血脉"还原为**急速冷却**；删除 `IcyVeins`/`AuraId.IcyVeins`/`11958` 行与 `useColdSnap` 开关；循环本体回归寒冰箭 | **是**（意图内，11/18 拍） |
| 2 | `APL/titan/APL_FrostMage.lua` | `88cb264` | A7 | 4 处天赋取值加守卫（加载期 2 处 + `PLAYER_REGEN_DISABLED` 2 处），默认值与旧 `or 0` / `or 3` 同口径 | 否（0 拍变化） |
| 3 | `APL/titan/APL_BMHunter.lua` | `88cb264` | A6 | CLEU 取参 `CombatLogGetCurrentEventInfo()` → `CLEU()`（`Compat.CombatLog()`），+10 行 | 否（同条件等价；缺 API 时不再抛错） |
| 4 | `APL/titan/APL_RetPaladin.lua` | `88cb264` | A6 | 同上，+10 行 | 否 |

未涉及：`APL_BalanceDruid.lua`（R1 第四个专精，本轮 **0 改动**）。

---

## 2. 改动理由（逐文件）

### 2.1 A3 · 经典旧世冰法（`APL/vanilla/APL_FrostMage.lua`）

- **事实**：Era 1.15.9 中 `12472` = 急速冷却（Cold Snap）、`11958` = 寒冰屏障（Ice Block），**没有冰冷血脉**。
- **原缺陷**：旧数据把 `12472` 当"冰冷血脉"当爆发常驻推荐（18 拍里 11 拍都在推它），
  且把防御技 `11958` 当输出爆发；`/cast 冰冷血脉` 在 Era 根本放不出来。
- **改法**：循环本体 = 寒冰箭（`10181`）；急速冷却只保留 Utility 行与爆发宏、不再每拍推荐；
  寒冰屏障是非伤害防御技且随包语音索引无其朗读音频（入 ActionList 会触发 `check_voice` 的 noindex），故不入行。
- **可观测变化**：`MAGE:FROST 07..17` 共 **11 拍** `12472 → 10181`，其余 7 拍不变。

### 2.2 A7 · 泰坦冰法（`APL/titan/APL_FrostMage.lua`）

- **原缺陷**：加载期两处直调 `GetTalentInfo`；该端缺此全局时抛 `attempt to call a nil value`，
  整个文件加载中断 → 冰法不注册（30 缺 1）。
- **改法**：`talentPoints(tab, idx, default)` 统一守卫；缺 API / 抛错 / 非数字 → 默认值。
  `pcall` 第 5 个返回值与旧 `select(5, GetTalentInfo(...))` 取值位一致。
- **可观测变化**：`HGD_NO_TALENT_API=1` 下注册 30/30（旧 29），正常环境下 0 拍变化。

### 2.3 A6 · 泰坦 BM 猎人 / 惩戒骑（`APL_BMHunter.lua`、`APL_RetPaladin.lua`）

- **原缺陷**：CLEU 回调里直调 `CombatLogGetCurrentEventInfo`；该端无此全局或战斗日志 CVar 关闭时抛错，
  整个 CLEU 回调（挥砍计时 / 触发统计）连同同帧其它事件分支一起失效。
- **改法**：`local Compat = HuaGuDuo.Compat` + `CLEU()`；缺失时返回 nil，`subEvent` 判定自然早退，
  不报错、不伪造数据。两文件仅改取参一行 + 头部注释，推荐逻辑未动。
- **可观测变化**：正常环境 0 拍变化；`HGD_NO_CLEU=1 HGD_FIRE_CLEU=1` 下 0 个 `@CLEUFAIL`（旧 14 个）。

> 说明：R1 冻结的是「ActionList/Callback 变更需 RFC」。A6 属于 Callback 内部取参路径的等价替换，
> 但仍按 R1 从严纳入本 RFC，不按"技术性改动"自行放行。

---

## 3. 质检技术复核（签字）

| 复核项 | 方法 | 读数 | 结论 |
| --- | --- | --- | --- |
| 改动是否只在这 4 个文件 | `git diff --name-only ff58b02 200ecb2` + 逐提交 `--stat` | 数据分支共 22 个 APL 文件；R1 命中 **4 个**（另 18 个非冻结） | 一致 |
| A3 逐拍变化是否等于申报 | 兜底 TOC 逐端逐专精对拍 M3 基线 | 唯一 diff = `MAGE:FROST 07..17` **11 拍** `12472→10181`，01–06/18 不变 | 一致 |
| A3 可加载 / 推荐可映射 | `apl_ticks` + `apl_audit`（vanilla 540 场景） | 18 拍全部落在 ActionList 内，`errors=0 unmapped=0` | 通过 |
| A3 语音索引 | `tools/check_voice.py` | 539 名 / 期望 4851 = 实际 4851，无孤立 mp3 | 通过 |
| A7 守卫等价性 | 代码比对 + 负向对照 | `pcall` 第 5 返回值 ≡ `select(5,…)`；默认 0 / 3 与旧 nil 分支一致；`HGD_NO_TALENT_API=1` → 30/30、`@LOADFAIL=0`（旧 29 + LOADFAIL） | 通过 |
| A6 等价性 + 不崩 | `HGD_NO_CLEU=1 HGD_FIRE_CLEU=1` | 集成 0 个 `@CLEUFAIL`（旧 14 个）；狂怒战 `{ CLEU() }` 空表路径无 nil 索引 | 通过 |
| 冻结专精审计未"放水" | `apl_audit.lua`（`@FROZEN` 只记账不计失败） | 本轮四端 2997 场景 `errors=0`；本轮无 `@FROZEN` 触发 | 通过 |
| 回归面 | `gates.sh` 12 组 | rc=1，唯一失败项即 A3 的 11 拍（意图内） | 可解释 |

**签字**

| 项 | 内容 |
| --- | --- |
| 复核人 | 质检工程师（HuaGuDuo QA，独立于生产） |
| 签字时间 | 2026-12-30 |
| 复核结论 | **技术上无阻断项，同意按 4 文件范围批准**；A3 的 11 拍属意图内行为变化，已逐行核对并冻结记录；A7/A6 为等价 + 防御性改动 |
| 保留意见 | ① Era `12472/11958` 语义**离线不可自证**（无客户端 Spell 数据），真机须确认"急速冷却"宏能按出、HUD 不再推冰脉；② A3 删除的 `useColdSnap` 会在老存档留孤儿键（无副作用）；③ 建议后续把 `gates.sh` 的 11 拍登记为意图内基线偏移（缺陷单 D-3），否则门禁长期 rc=1 |

---

## 4. 冻结解除范围

- 仅解除**本轮这 4 个文件在当前变更下的合入限制**；R1 本身（四专精 ActionList/Callback 需 RFC）**继续有效**，
  后续任何改动仍须重新走 RFC。
- `APL_BalanceDruid.lua` 未动，冻结状态不变。

---

## 5. 批准 ≠ 已发布

- 本记录只表示「R1 冻结限制已获用户批准 + 质检技术复核通过」，**不代表已发布**。
- 当前改动只在 `integration/5.0.0-fixes` 分支：**未合并 `main`、未打 tag、未推远端、未替换 5.0.0 正式包**。
- 正式包 `HuaGuDuo-5.0.0.zip`（5005 文件 / sha256 `e417c5de…`）**保持原样**；
  本轮只产出候选包（`package.py` 复算结果见 `docs/qa/integration-5.0.0-fixes/` 质检报告）。
- 发布前置条件：真机四端冒烟（加载 / 切专精 / 木桩与战斗 / 旧存档迁移 / 功能提示）通过 + 发布说明含 A8 迁移说明
  （见 `docs/release/m6-release-notes.md` §6 与 `docs/qa/apl-data-audit-5.0.0.md`）。
