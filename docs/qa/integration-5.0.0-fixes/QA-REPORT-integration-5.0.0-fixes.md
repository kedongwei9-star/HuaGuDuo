# HuaGuDuo 5.0.0 · 双修复分支独立复验 + 合并集成质检报告

| 项 | 内容 |
| --- | --- |
| 质检对象 | `fix/data-audit-5.0.0-rebuild`（HEAD `200ecb2`，5 提交）、`fix/hud-p0-5.0.0`（HEAD `b7bf6e4`，4 提交） |
| 基线 | `ff58b0211c3aabd2fcdc9646c80738221ff08d12`（91 提交，annotated `v5.0.0` → 同一提交） |
| 集成分支 | `integration/5.0.0-fixes`：`ff58b02` + 两合并 + 1 个质检文档提交 = 103 提交 |
| 合并提交 | 数据 `6813f13c99e08e6d59cff058e990e8a33c064884`（父 `ff58b02` + `200ecb2`）<br>HUD `2e5ed1b5f71ead3f34782e2af7e5bdae5d1aa446`（父 `6813f13` + `b7bf6e4`） |
| 合并冲突 | **0 处**（两分支文件集不相交，实测无文本冲突；语义交叉亦逐条核对，见 §3） |
| 门禁 | `gates.sh` 12 组 **rc=1**，唯一失败项为 A3 意图内 11 拍（逐行核对成立，不计失败） |
| 结论 | **离线集成通过（有条件放行）**：可以进 RFC 双签与真机冒烟，**不得直接合 main** |

> 本报告所有读数均为本次离线实测；**四端真机未进游戏**，按缺口登记，不写"通过"。

---

## 0. 质检结论（先给判据，再给证据）

| # | 判据 | 结论 |
| --- | --- | --- |
| 1 | 两条分支 diff 边界符合声明 | **通过**（数据：仅 `APL/`+`tools/`；HUD：仅 `UI/`+5 TOC+`contracts/`+`docs/`+`tools/ui_smoke.lua`） |
| 2 | 按"数据→HUD"合并、冲突有记录 | **通过**（0 冲突；合并后各面与各父提交逐字节一致） |
| 3 | `gates.sh` 可解释 | **通过（rc=1 归因明确）**：唯一失败项 = 5/6 组 vanilla `diff行=24` = 11 拍意图内变化 |
| 4 | 冰法 11 拍逐行核对 | **通过**：`MAGE:FROST 07..17` 全部 `12472 → 10181`，其余 0 行变化（详见 §4.1） |
| 5 | 定量回归（1998/2997/26/8/30·34·27·20/3000×4） | **通过**，全部实测达标，明细见 §5 |
| 6 | HUD 五项 P0 负向对照 | **通过**，五项在旧代码上全部可复现（§6）；**其中一项断言在负向对照下是"空转通过"，另记缺陷单 D-2** |
| 7 | 冻结项（A3/A7/A6）行为变化已冻结记录 + 已获批准 | **通过**：R1 范围按 D-1 修正为 **4 个文件**，用户 2026-12-30 批准，质检技术复核签字见 `docs/design/rfc-r1-frozen-apl-2026-12-30.md`（§7 / §13） |
| 8 | A8 行 ID 对老存档的影响已量化并写入发布/审计文档 | **通过**：**270/276 行 ID 含义变化**（§8）；迁移说明已落 `docs/qa/apl-data-audit-5.0.0.md` §3 与 `docs/release/m6-release-notes.md` §5/§6（§13） |
| 9 | 候选包可交付（打包 + 复算） | **通过**：5004 文件 / zip 8 724 140 字节 / sha256 `2ecba451…44f5`；`package.py --verify` 通过（§13） |
| 10 | 真机四端冒烟 | **未测**（无游戏客户端），不计通过 |

**放行条件（三条）与当前状态**

| # | 条件 | 状态 |
| --- | --- | --- |
| 1 | R1 四个冻结文件需 RFC + 双签 | **已满足**（`docs/design/rfc-r1-frozen-apl-2026-12-30.md`：用户批准 + 质检签字）；`main` 仍未合并 |
| 2 | 发布说明必须写明 A8 迁移、且"不丢配置但含义可能变" | **已满足**（`m6-release-notes.md` §5/§6、`apl-data-audit-5.0.0.md` §3） |
| 3 | 真机冒烟执行完毕前不得对外发版 | **未满足**（本轮仍未进游戏）→ 仍**不得发版** |

---

## 1. 基线与身份复核

| 项 | 实测 | 判定 |
| --- | --- | --- |
| 数据 bundle SHA256 | `07407bde…70ef`（`sha256sum -c` OK，含 REPORT 两个文件） | 通过 |
| HUD bundle SHA256 | `6d8c1925…62a5`（`sha256sum -c` OK，含 `verification/` 23 个文件） | 通过 |
| 数据 bundle HEAD | `fix/data-audit-5.0.0-rebuild` = `200ecb2`，96 提交（91+5） | 与申报一致 |
| HUD bundle HEAD | `fix/hud-p0-5.0.0` = `b7bf6e4`，95 提交（91+4） | 与申报一致 |
| 基线 | bundle 内 `refs/heads/main` = `ff58b02` = 91 提交；`v5.0.0` 为 annotated tag → `ff58b02` | 通过 |
| 祖先关系 | `git merge-base --is-ancestor ff58b02 <两分支>` 均成立 | 通过 |

> 说明：本地工作仓库（`origin/main`）仍停在旧的 `56086c3`，与 `ff58b02` 不同代；本轮全部复验在**独立克隆**中进行，未改动交付仓的任何 ref。

---

## 2. diff 边界复核（逐分支、逐提交）

### 2.1 数据分支 `ff58b02..200ecb2`

24 文件：`APL/` 22 个 + `tools/` 2 个。

| 目录/类型 | 命中 |
| --- | --- |
| `UI/` | **0** |
| `*.toc` | **0** |
| `Libs/` | **0** |

逐提交：

| 提交 | 文件 | 边界 |
| --- | --- | --- |
| `24a3ce9` A1/A2/A4/A5 | `APL/mop/` 4 个 | 合规 |
| `69fdc64` A3 | `APL/vanilla/APL_FrostMage.lua` | 合规（R1 冻结，见 §7） |
| `88cb264` A6/A7 | `APL/titan/` 16 个 | 合规（R1 冻结 3 个，见 §7） |
| `46b99ae` A8 | `APL/titan/APL_HolyPriest.lua` | 合规 |
| `200ecb2` A9 | `tools/apl_ticks.lua`、`tools/apl_data_audit_test.lua` | 合规（测试脚本，不进发布包） |

### 2.2 HUD 分支 `ff58b02..b7bf6e4`

14 文件：`UI/` 3、5 个 TOC、`contracts/ui_api.md`、`docs/` 2、`README.md`、`DEVELOPMENT.md`、`tools/ui_smoke.lua`。

| 目录/类型 | 命中 |
| --- | --- |
| `APL/` | **0** |
| `Libs/` | **0** |

逐提交：`3353ff6` 仅 `tools/ui_smoke.lua`；`b83fb00` 仅 `UI/HudManager.lua`；`4a65b9c` 仅 `UI/UI.lua`；`b7bf6e4` 为 P0-03（删 `UI/HudModules.lua` + 5 TOC + 契约 + 文档）。均合规。

**结论：两条分支边界与申报完全一致，互不侵入对方禁改区。**

---

## 3. 合并过程与冲突清单

### 3.1 顺序与结果

```
ff58b02 (main, 91 提交)
  ├─ 6813f13  merge 1/2：fix/data-audit-5.0.0-rebuild (200ecb2)     冲突 0
  └─ 2e5ed1b  merge 2/2：fix/hud-p0-5.0.0        (b7bf6e4)          冲突 0
               → integration/5.0.0-fixes
```

两次合并均使用 `--no-ff` 保留合并点，**冲突清单为空**（`git merge` 返回 "自动合并进展顺利"）。

### 3.2 为什么本来就不会冲突（文件集不相交）

`tools/` 是唯一同名目录，但两分支改的是不同文件：
- 数据：`tools/apl_ticks.lua`、`tools/apl_data_audit_test.lua`
- HUD：`tools/ui_smoke.lua`

`UI/` vs `APL/`、TOC vs APL —— 无交集。

### 3.3 语义交叉核对（文本不冲突 ≠ 语义不冲突，逐条查过）

| 交叉点 | 核对方式 | 结果 |
| --- | --- | --- |
| P0-03 删 `UI/HudModules.lua` + 5 TOC 行，数据分支是否引用它 | `grep -rn HudModules APL/ Core/`；`check_toc.py` | 数据分支 0 引用；合并后 TOC 校验通过（兜底 133 条 = 134−1） |
| 数据分支是否往 TOC 加新文件 | `git diff ff58b02 200ecb2 -- '*.toc'` 为空 | 无，TOC 只由 HUD 一侧改 |
| 合并后"数据面"是否被 HUD 覆盖 | `git diff 200ecb2 HEAD -- APL tools/apl_ticks.lua tools/apl_data_audit_test.lua` | **空**（逐字节一致） |
| 合并后"HUD 面"是否被数据覆盖 | `git diff b7bf6e4 HEAD -- UI contracts docs README.md DEVELOPMENT.md '*.toc' tools/ui_smoke.lua` | **空**（逐字节一致） |
| 装载闭包 30/34/27/20 | `APL_ALL=1` 四端 | 与单套 `diff=0` |
| 打包文件数 | `package.py` | 5004 = HUD 分支同值（数据分支 5005 的差 = 被删的 `UI/HudModules.lua`） |

即：**集成树 = 数据分支文件集 ∪ HUD 分支文件集，且两集合不相交**，因此两条分支各自已复验的行为在集成上原样保留。

---

## 4. `gates.sh`（12 组）与冰法 11 拍

### 4.1 rc=1 的唯一来源（逐行）

```
$ diff out-int/new-vanilla.txt <M3 基线 new-vanilla.txt>
153,163c153,163
< @TICK MAGE:FROST 07 10181      > @TICK MAGE:FROST 07 12472
< @TICK MAGE:FROST 08 10181      > @TICK MAGE:FROST 08 12472
...（09/10/11/12/13/14/15/16/17 同型）...
< @TICK MAGE:FROST 17 10181      > @TICK MAGE:FROST 17 12472
```

- 24 行 = 1 个 hunk 头 + 11 行新 + 11 行旧 + 1 行换行标记，即 **11 拍**。
- 变化拍 **严格等于 `MAGE:FROST 07..17`**，改动前后 **01–06、18 拍完全一致**（其余专精、其余端 `diff=0`）。
- 语义：旧数据把 `12472` 当"冰冷血脉"常驻推荐（11 拍都在推一个 Era 不存在的爆发）；新数据把 `12472` 还原为急速冷却、循环回归寒冰箭（`10181`）。**这是 A3 的预期结果**。

**判定：不计失败，但也不当作全绿**——门禁红的原因是"基线未重建"，属已知意图内偏移。缺陷单 D-3 建议把该 11 拍登记为白名单，否则后续任何新回归都会被这 24 行噪声淹没。

### 4.2 12 组读数（集成分支）

| 组 | 内容 | 读数 | 判定 |
| --- | --- | --- | --- |
| 0 | 多 TOC 校验 | 运行文件 4997；5 TOC 均 `5.0.0`；兜底 133；Vanilla 42 / TBC 49 / Wrath 52 / Mists 56 | 通过 |
| 1 | Lua 语法 | `checked=142 errors=0 bom=0` | 通过 |
| 2 | flavor 层级纪律 | 直调 API 违规 **0**；`--core-zero` 通过 | 通过 |
| 3 | 兼容冒烟四档 | 72 / 74 / 68 / 55，0 失败 | 通过 |
| 4 | 核心层逐拍 | titan `diff=0`；mop/tbc/vanilla 全部节拍无报错 | 通过 |
| 5 | 逐专精逐拍（兜底 TOC，主门） | titan/mop/tbc `diff=0`；**vanilla `diff行=24`（11 拍）** | 通过（除意图内） |
| 6 | 逐 flavor TOC 逐拍 | 四端对 M3 基线：仅 vanilla 24 行；对兜底 TOC 四端 `diff=0` | 通过（除意图内） |
| 7 | 四套数据同端同载 | 四端与单套 `diff=0` | 通过 |
| 8 | Node 静态 API | **跳过**（缺 `docs/qa/api_factbase/api_facts.json`，§6.2 不伪造事实库） | 跳过（不是通过） |
| 9 | 表现层冒烟（兜底+4 flavor） | 434 / 434 / 434 / 435 / 434，0 失败 | 通过 |
| 10 | 白名单打包 + 包内复跑 | 5004 文件 / 原始 11 614 593 字节 / zip 8 724 140 字节 / sha256 `2ecba451…44f5`；包内语法 133/0、冒烟、逐拍、UI 冒烟全绿 | 通过（临时包，未替换 5.0.0 发布包） |
| 11 | 开关零复位/信息带/角标（`HGD_SEED_SV=1`） | 437 / 437 / 437 / 437 / 438，0 失败 | 通过 |
| 12 | 随包音频 | 539 名 / 期望 4851 = 实际 4851 / 7.31 MB（红线 8MB） | 通过 |
| — | **总体** | **rc=1**（唯一失败项见 §4.1） | 可解释 |

---

## 5. 定量回归（集成分支实测）

| 项 | 命令要点 | 读数 | 判定 |
| --- | --- | --- | --- |
| **1998 拍** | 四端 `APL_DIR=APL/<端> apl_ticks.lua` | titan 30×18=540、mop 34×18=612、tbc 27×18=486、vanilla 20×18=360，合计 **1998**，`errors=0` | 通过 |
| **四端审计** | `apl_audit.lua` × 4 端 | titan **810** / mop **918** / tbc **729** / vanilla **540** = **2997** 场景，`errors=0 unmapped=0 globalmiss=0` | 通过 |
| **导入链路** | `apl_import_test.lua` | **26** 条用例，失败 0 | 通过 |
| **装载器 Nodes** | `apl_loader_nodes_test.lua` | **8** 条用例，失败 0 | 通过 |
| **数据审计回归** | `apl_data_audit_test.lua` | **32** 条断言（含 13 条负向），失败 0（含"四端逐拍总量仍为 1998 拍"） | 通过 |
| **四端装载闭包** | `APL_ALL=1` 四端 | 30 / 34 / 27 / 20 专精，与单套 `diff=0`，`errors=0` | 通过 |
| **3000 拍 × 四端** | `HGD_TICKS=100` | titan **3000** / mop **3400** / tbc **2700** / vanilla **2000** = **11 100 拍**，`@ERR=0 @LOADFAIL=0` | 通过 |
| 确定性 | titan 两次独立进程 | `diff=0` | 通过 |
| R4 红线（只提示不代打） | 合并后新增行扫 `CastSpellByName/CastSpellByID/RunMacro/UseAction/UseInventoryItem/TargetUnit/TargetNearest/SecureActionButton/SpellStopCasting/SetAttribute("type")` | **0 处**；新增 `/cast` 仅 1 行 = A3 爆发宏文本 `/cast 急速冷却`（用户手按的宏体，与旧 `/cast 冰冷血脉` 同性质） | 通过 |

---

## 6. HUD 五项 P0 负向对照（同断言、新旧代码 A/B）

方法：把 `tools/ui_smoke.lua`（新版断言）放到 `ff58b02` 工作树上跑 = 负向对照。
- 旧代码：**400 通过 / 33 失败**（失败点精确落在 P0-01..P0-05）
- 集成代码：**434 通过 / 0 失败**

| 项 | 集成（新） | `ff58b02`（旧） | 判定 |
| --- | --- | --- | --- |
| **P0-01 低血闪烁** | 危险条目 `sticky==true`；3000 拍 `alpha` 恒 **1.000~1.000**；临时队列峰值 1；`stats.errors` 不增长；解除当拍撤下 | 危险条目 **无 sticky**；同一测量口径实测 **0.667~1.000**（3000 拍内反复淡出跳亮） | 修复成立 |
| **P0-02 `scale=50` 拒绝** | 导入后 `scale 1.00→1.00`，面板 **114×50**（≤420×220），提示"超出 0.50~3.00"，全部被拒时"设置未改动" | `scale 1.00→50.00`，面板 **5700×2500**，无拒绝 | 修复成立 |
| **P0-03 HudModules 0 加载** | `HuaGuDuo.HudModules == nil`；5 个 TOC `HudModules` 命中 **0**；`UI/HudModules.lua` 文件已删；`HudManager.register` 可用且已注册模块 | `HudModules` 已加载；5 个 TOC 均登记（残留 5 处） | 修复成立 |
| **P0-04 dispel 导入被拒** | 导入 `dispelEnabled=true` 后落库 **false**；提示 `已拒绝 1 项: dispelEnabled=true(安全隔离, 请在设置页手动开启)` + `没有可应用的合法字段, 设置未改动`；`Dispel.Sync` 仍在 | 落库 **true**，仅打印"设置已应用" | 修复成立（功能保留、仅默认关闭） |
| **P0-05 alpha 0 穿透** | `alpha=0.000` 时 `IsMouseEnabled()==false`（`state().mouse==false`），淡入恢复 `true`；透明期靠光标几何找回 hover | `alpha=0.000` 时 `IsMouseEnabled()==true`、`IsShown()==true`（隐形挡点击） | 修复成立 |

> 上面"0.667~1.000 / 114×50 / 5700×2500 / true/false"都是本轮插桩实测值（证据 `evidence/probe-*.txt`、`evidence/neg-control-old-ui-newspec.txt`），不是引用开发报告。

---

## 7. 冻结项（contracts §9 R1）行为变化

`contracts/engine_api.md:249` R1：`APL_FrostMage.lua`、`APL_BalanceDruid.lua`、`APL_RetPaladin.lua`、`APL_BMHunter.lua` 变更需 RFC + 双签。

### 7.1 实际被改的冻结文件 = 4 个（**与原报告口径不一致**）

| 提交 | 文件 | 改动性质 | 原报告是否标注 |
| --- | --- | --- | --- |
| `69fdc64` A3 | `APL/vanilla/APL_FrostMage.lua` | 语义重写（-47/+24） | 已标 |
| `88cb264` A7 | `APL/titan/APL_FrostMage.lua` | 4 处取值加守卫 | 已标 |
| `88cb264` A6 | `APL/titan/APL_BMHunter.lua` | CLEU 取参走 `Compat.CombatLog()`（+10 行） | **未标** |
| `88cb264` A6 | `APL/titan/APL_RetPaladin.lua` | 同上（+10 行） | **未标** |

→ 缺陷单 **D-1**：R1 双签清单必须含 BMHunter / RetPaladin，否则等于"冻结文件绕过双签合入"。

### 7.2 A3（`APL/vanilla/APL_FrostMage.lua`）—— 行为变化已冻结记录

| 面 | 变化 |
| --- | --- |
| ID 语义 | `ColdSnap = 12472`（急速冷却）；删除 `IcyVeins=12472`、`AuraId.IcyVeins`；`11958` 不再出现 |
| 循环 | 回调只剩寒冰箭（`10181`），不再每拍推 `12472` |
| ActionList | 由 5 行 → 4 行：`9000001` 宏、`12472` 急速冷却、`10181` 寒冰箭、`6603` 普攻；删除 `12472` 的"冰冷血脉"行与 `11958` 行 |
| 爆发宏文本 | `/cast 冰冷血脉` → `/cast 急速冷却`（宏行 ID `9000001` 不变） |
| config | 删 `useColdSnap`（老存档成孤儿键，无副作用） |
| 逐拍 | **11/18 拍变化**（07..17：`12472 → 10181`），其余 7 拍不变 |
| 语音索引 | 名字集合未增未减，门禁 §12 通过（`冰冷血脉` 仍被 mop/titan 冰法引用，无孤立 mp3） |

风险：Era 的 `12472/11958` 语义**离线无法自证**（无客户端 Spell.dbc），本轮只核到"文件内自洽 + 无报错 + 全部落在 ActionList"。真机必须确认"急速冷却"宏能按出、HUD 不再推冰脉。

### 7.3 A7（`APL/titan/APL_FrostMage.lua`）—— 纯防御，无拍变化

| 面 | 变化 |
| --- | --- |
| 加载期 2 处 + `PLAYER_REGEN_DISABLED` 2 处 | `select(5, GetTalentInfo(...)) or 默认` → `talentPoints(tab, idx, 默认)`（缺 API/抛错/非数字 → 默认 0 / 3） |
| 默认值口径 | 与旧 `or 0` / `or 3` **完全一致**；`pcall` 的第 5 个返回值对应 `select(5, …)`，取值位未变 |
| 逐拍 | titan `diff=0`（推荐逻辑一字未动） |
| 负向对照 | `HGD_NO_TALENT_API=1`：旧代码 `specs=29` + `@LOADFAIL APL/titan/APL_FrostMage.lua:312 attempt to call a nil value (global 'GetTalentInfo')`；集成 `specs=30`（含 `MAGE:FROST`）、`@LOADFAIL=0` |

### 7.4 附：A6 负向对照（顺带复验，因涉及冻结文件）

`HGD_NO_CLEU=1 HGD_FIRE_CLEU=1`：旧代码 **14 个** `@CLEUFAIL`（`attempt to call a nil value (global 'CombatLogGetCurrentEventInfo')`，含 BMHunter:789、ArmsWarrior:148 等），集成 **0 个**。狂怒战把 4 次取参改成 `local payload = { CLEU() }`，缺失时是空表 → `payload[2]` 为 nil → 早退，不报错（已确认无 nil 索引风险）。

---

## 8. A8 行 ID 变化对老存档单位宏的影响（量化）

`APL/titan/APL_HolyPriest.lua`：单位宏合成行 ID `8580001+`，按行 ID 存开关（`db.castOff[specKey][rowID]`，见 `UI/UI.lua:4052` 区域注释）。

实测（`HGD_DUMP_IDS=1`，三进程）：

| 对比 | 结果 |
| --- | --- |
| 集成：进程 1 vs 2 vs 3 | **逐字节一致**（276 行全同） |
| 旧代码：进程 1 vs 2 | **整行不同**（ID→技能 映射完全换位） |
| 旧代码两进程"同 ID 同内容"占比 | **36/276 = 13.0%** |
| 旧 vs 新"同 ID 同内容"占比 | **6/276 = 2.2%** → **270 个行 ID 含义变了** |
| 行总数 | 旧 276 = 新 276（30 单位 × 9 技能 + 6 个专项宏），**只换顺序不增删** |

新版固定顺序（每单位块，示例 `@player`）：`48113 → 48068 → 48089 → 48071 → 48120 → 48072 → 48063 → 47788 → 驱散魔法`（对应 `SOrder`：POM/RENEW/CIRCLE/FLASH/BINDING/PRAYER/GREATER/GS/DISPEL）。

**对老存档的实际影响**

1. 任何在旧版里**逐个勾过/取消过治疗单位宏行**的泰坦神牧用户，升级后这些勾选会落到别的"技能×单位"上（270/276 概率），表现为"我明明关掉了 X，怎么还在推 X"。
2. **无法自动迁移**：旧顺序本身每次登录都在变（两进程只有 13% 一致），不存在"旧映射"可读。
3. 未动过该面板的用户 **无影响**（默认全开）。
4. 修复后顺序永久固定，此类漂移不再发生（这是本项收益）。

**处置要求**：发布说明写明"泰坦神圣牧师升级后请重进设置页核对/重设治疗单位宏开关"；或由开发在设置页给该专精一个"重置本专精行开关"入口（属产品决策，质检不代裁）。

> 另：A8 同时删掉了 `lastActionID` 上一拍缓存。离线 18 拍与 3000 拍均 `diff=0`，说明固定拍序列未触发该分支；**该改动在离线桩上不可观测**，真机需观察"GCD 未进窗口那一拍 HUD 是否比旧版更频繁闪烁/复位"。

---

## 9. 缺陷单与打回意见

| 编号 | 级别 | 内容 | 建议 |
| --- | --- | --- | --- |
| D-1 | **高（流程）** | R1 冻结文件实际被改 4 个，数据分支报告只标了 A3/A7 两个（漏 BMHunter、RetPaladin 的 A6 改动） | **已关闭**：用户 2026-12-30 按 D-1 口径批准 4 文件，RFC 记录 `docs/design/rfc-r1-frozen-apl-2026-12-30.md`（含质检签字与"批准≠已发布"） |
| D-2 | 中（测试质量） | 负向对照下 `P0-01 alpha 稳定` 断言**空转通过**：老代码无 `tempAlpha()` → `pcall` 抛错中断循环 → `minA/maxA` 停在哨兵 2 / −1，`minA≥0.999 and maxA≤1.001` 恒真。开发报告里那句"实测 0.667~1.000"**不能从该 bundle 原样复现**（同命令只会打印 nil 报错那条） | **未关闭**（属 HUD 分支测试债，本轮不改产品/测试代码）：断言改用"按帧文本取 `_alpha`"的回退口径（质检插桩已证可行）；或显式断言"采样数 ≥ 一次" |
| D-3 | 中（可维护性） | `gates.sh` 永远 rc=1（A3 意图内 11 拍），后续任何新回归都会被这 24 行 diff 噪声掩盖 | **未关闭**：把 `MAGE:FROST 07..17` 登记为"意图内基线偏移"白名单并重建 vanilla 基线，让门禁回到 rc=0 |
| D-4 | 中（发布） | A8 行 ID 语义变化无迁移、无用户告知 | **已关闭（文档侧）**：`docs/qa/apl-data-audit-5.0.0.md` §3 + `docs/release/m6-release-notes.md` §5/§6 已写"不丢配置但含义可能变、无法自动迁移、升级后复核"；可选"设置页重置入口"仍属产品决策 |
| D-5 | 低（测试质量） | 数据分支/ HUD 分支报告里的部分读数需"带新 runner"才复现（`HGD_NO_CLEU` / `HGD_NO_TALENT_API` / `HGD_TICKS` 旋钮由 `200ecb2` 引入，直接用旧 `tools/apl_ticks.lua` 跑基线会"全绿假象"） | **未关闭**：交接包内固定带 runner，或在报告里写明"须拷新 runner 到基线" |

**打回意见**：无"必须返工才能合入集成分支"的项。D-1、D-4 已关闭；D-2、D-3、D-5 是测试与门禁的长期债；
**真机冒烟未做 → 仍不得发版、不得合 `main`**。

---

## 10. 未测与不确定项（如实登记）

| 项 | 状态 |
| --- | --- |
| 四端真机（加载、切专精、木桩/战斗、旧存档迁移、功能提示） | **未测**（沙箱无游戏客户端） |
| Node 静态 API 检查 | **跳过**（事实库 `api_facts.json` 不入库，不伪造） |
| Era `12472/11958` 真实语义 | 只核到文件内自洽，未对客户端 Spell 数据核对 |
| A8 去缓存的那一拍 | 离线不可观测（18 拍与 3000 拍均 diff=0） |
| `/hgd perf` 探针 | 本轮任务未要求，未跑（离线桩无真实帧耗时） |
| ElvUI 等 UI 替换下的点击穿透 | 未测（mock 只覆盖原生路径） |

---

## 11. 交付物与校验

```
交付目录（工作区 docs/qa/integration-5.0.0-fixes/ 与 /home/trae/huaguduo-integration-5.0.0-fixes/）
├── QA-REPORT-integration-5.0.0-fixes.md     本报告
├── huaguduo-integration-5.0.0-fixes.bundle  集成分支 + 两修复分支 + main + 8 tag
├── HuaGuDuo-5.0.0.zip                       候选包（**未发布**，与正式包不同 SHA）
├── SHA256SUMS.txt                           逐文件 SHA256（含分支 HEAD 与各提交 SHA）
├── evidence/                                首次复验 32 份原始读数（12 组门禁、逐拍、负向对照、A8 双进程 dump）
└── evidence-rerun/                          收口复跑读数（门禁 12 组、1998 拍、11 拍 diff、候选包清单）

仓库内（集成分支）：仅 `QA-REPORT-*.md` + `evidence/` + `evidence-rerun/`；
zip 与 bundle 为 8 MB 级二进制，只放交付目录，不进 git 树。
```

仓库内新增文档（随集成分支提交）：

| 文件 | 作用 |
| --- | --- |
| `docs/design/rfc-r1-frozen-apl-2026-12-30.md` | R1 四文件批准记录（含用户批准、质检签字、"批准≠已发布"） |
| `docs/qa/apl-data-audit-5.0.0.md` | A1–A9 审计记录 + A8 存档迁移说明 |
| `docs/release/m6-release-notes.md` | §5 升级告知（A8）+ §6 候选包段落（未发布） |

分支 ref（bundle 内）：

| ref | 指向 |
| --- | --- |
| `refs/heads/integration/5.0.0-fixes` | 合并结果 `2e5ed1b` + 2 个文档提交（`docs(qa)` 质检报告、`docs(rfc/qa/release)` 批准记录与 A8 说明；HEAD，SHA 见同目录 `SHA256SUMS.txt` 末行；**代码内容等同 `2e5ed1b`**） |
| `refs/heads/fix/data-audit-5.0.0-rebuild` | `200ecb2` |
| `refs/heads/fix/hud-p0-5.0.0` | `b7bf6e4` |
| `refs/heads/main` | `ff58b02` |
| `refs/tags/v5.0.0`（及 7 个 m* tag） | `ff58b02` |

**边界声明**：未合并 `main`、未打 tag、未推送、未发布；未改任何产品逻辑（除合并本身）；`docs/qa/` 下的质检文档是集成分支上唯一的非合并提交，`git diff 2e5ed1b <HEAD> -- ':!docs/qa'` 为空。

## 12. 复现命令

```bash
# 取集成结果（bundle 自包含）
git clone docs/qa/integration-5.0.0-fixes/huaguduo-integration-5.0.0-fixes.bundle repo
cd repo && git log --oneline -4

# 12 组门禁（预期 rc=1，唯一失败项为 vanilla 11 拍）
bash /home/trae/huaguduo-m5-handoff/runner/gates.sh /tmp/out .

# 1998 拍 / 装载闭包 / 3000 拍
for p in titan mop tbc vanilla; do COMPAT_PROFILE=$p APL_DIR=APL/$p /home/trae/m5-tools/lua tools/apl_ticks.lua; done
for p in titan mop tbc vanilla; do COMPAT_PROFILE=$p APL_ALL=1 /home/trae/m5-tools/lua tools/apl_ticks.lua; done
COMPAT_PROFILE=titan APL_DIR=APL/titan HGD_TICKS=100 /home/trae/m5-tools/lua tools/apl_ticks.lua

# 四端审计 / 导入 / 装载器 / 数据审计
for p in titan mop tbc vanilla; do COMPAT_PROFILE=$p /home/trae/m5-tools/lua tools/apl_audit.lua; done
/home/trae/m5-tools/lua tools/apl_import_test.lua
/home/trae/m5-tools/lua tools/apl_loader_nodes_test.lua
HGD_LUA=/home/trae/m5-tools/lua /home/trae/m5-tools/lua tools/apl_data_audit_test.lua

# 负向对照（旧 UI + 新断言；须拷新 ui_smoke.lua 到基线工作树）
git worktree add --detach /tmp/base ff58b02 && cp tools/ui_smoke.lua /tmp/base/tools/
cd /tmp/base && COMPAT_PROFILE=titan HGD_TOC=HuaGuDuo.toc /home/trae/m5-tools/lua tools/ui_smoke.lua  # 400 通过 / 33 失败

# A8 行 ID 确定性
HGD_DUMP_IDS=1 COMPAT_PROFILE=titan APL_DIR=APL/titan /home/trae/m5-tools/lua tools/apl_ticks.lua | grep '^@IDS PRIEST:HOLY'

# 候选包（打包 + 复算）
python3 tools/package.py --out /tmp/candidate
python3 tools/package.py --verify /tmp/candidate/HuaGuDuo-5.0.0.zip
```

---

## 13. 收口记录（R1 批准 · A8 说明 · 复跑 · 候选包）

> 本节为收口追加；§1–§12 的首次复验结论不变。

### 13.1 R1 批准记录已落库

`docs/design/rfc-r1-frozen-apl-2026-12-30.md`：

| 项 | 内容 |
| --- | --- |
| 文件清单（4 个） | `APL/vanilla/APL_FrostMage.lua`（A3，`69fdc64`）、`APL/titan/APL_FrostMage.lua`（A7，`88cb264`）、`APL/titan/APL_BMHunter.lua`（A6，`88cb264`）、`APL/titan/APL_RetPaladin.lua`（A6，`88cb264`） |
| 用户批准 | **2026-12-30**，口径「以 D-1 列出的四个为准」 |
| 质检技术复核签字 | 已签（复核 8 项，读数见 §4/§5/§7；保留意见：Era `12472/11958` 语义离线不可自证、`useColdSnap` 孤儿键无副作用、建议登记 D-3 白名单） |
| 未动冻结文件 | `APL_BalanceDruid.lua`（R1 第四个专精）本轮 0 改动 |
| 声明 | **批准 ≠ 已发布**：未合 `main`、未打 tag、未推远端、未替换正式包 |

### 13.2 A8 迁移说明已补两处

| 位置 | 内容 |
| --- | --- |
| `docs/qa/apl-data-audit-5.0.0.md` §3（审计文档） | 改了什么（`pairs(S)` → `SOrder`，276 行不变）；影响面（旧两进程仅 **13.0%** 一致、新老 **270/276** 行含义变化、无自动迁移）；用户处置（升级后复核神牧单位宏开关，**不丢配置但含义可能变**）；去上一拍缓存的真机观察点 |
| `docs/release/m6-release-notes.md` §5 + §6（发布说明） | §5 升级条目：泰坦神牧必读、指向审计文档 §3；§6 候选包段落：来源分支、RFC、A8、"批准≠已发布"、候选包读数、未发布声明 |

### 13.3 收口后全量复跑（HEAD = 本次文档提交，代码面仍等于 `2e5ed1b`）

| 项 | 读数 | 与首次复验比 |
| --- | --- | --- |
| `gates.sh` 12 组 | **rc=1**；第 5/6 组 `vanilla diff行=24`（11 拍），其余全绿；语法 142/0；TOC 4997；音频 4851/7.31MB | **一致** |
| 冰法 11 拍 | 仍是 `MAGE:FROST 07..17` `12472→10181`，`diff行=24`（`evidence-rerun/vanilla-frost-11beats.diff`） | **一致** |
| 1998 拍 | 540 + 612 + 486 + 360 = **1998**，`errors=0` | **一致** |
| 四端审计 | 810 + 918 + 729 + 540 = **2997**，`errors=0 unmapped=0 globalmiss=0` | **一致** |
| 导入 / 装载器 / 数据审计 | **26** / **8** / **32** 条，0 失败 | **一致** |
| 四端装载闭包 | 30 / 34 / 27 / 20，与单套 `diff=0` | **一致** |
| 3000 拍 × 四端 | 3000 + 3400 + 2700 + 2000 = **11 100** 拍，`@ERR=0 @LOADFAIL=0` | **一致** |
| UI 冒烟 / 预置存档 | 434/434/434/435/434；437/437/437/437/438 | **一致** |

### 13.4 候选包（未发布）

| 项 | 值 |
| --- | --- |
| 产物 | `HuaGuDuo-5.0.0.zip`（顶层 `HuaGuDuo/`，固定时间戳，可复算） |
| 文件数 | **5004** |
| 原始字节 | 11 614 593 |
| zip 字节 | **8 724 140** |
| SHA256 | `2ecba45132db9b70d918f039ab8fcb234cb51161216ad09df4be6bf7e77044f5` |
| 复算 | `python3 tools/package.py --verify` **通过**（结构、逐文件哈希、音频 4851 一一对应、无 `docs/tools/contracts/.git`） |
| 与正式包关系 | 正式包 `HuaGuDuo-5.0.0.zip` = 5005 文件 / sha256 `e417c5de…`，**未被替换**；候选包少 1 个文件 = 被 P0-03 删除的 `UI/HudModules.lua` |
| 可复算性 | 与门禁第 10 组两次独立构建的 SHA256 **完全相同**（固定时间戳生效） |

### 13.5 交付路径

| 文件 | 路径 |
| --- | --- |
| bundle | `/home/trae/huaguduo-integration-5.0.0-fixes/huaguduo-integration-5.0.0-fixes.bundle` |
| 候选包 | `/home/trae/huaguduo-integration-5.0.0-fixes/HuaGuDuo-5.0.0.zip` |
| 质检报告 | `/home/trae/huaguduo-integration-5.0.0-fixes/QA-REPORT-integration-5.0.0-fixes.md` |
| 校验清单 | `/home/trae/huaguduo-integration-5.0.0-fixes/SHA256SUMS.txt` |

### 13.6 仍未做（不写"通过"）

- 四端真机冒烟（加载 / 切专精 / 木桩与战斗 / 旧存档迁移 / 功能提示）——**未测**。
- Node 静态 API（事实库缺失，跳过）。
- D-2（HUD P0-01 断言空转）、D-3（门禁长期 rc=1）、D-5（负向对照须带新 runner）仍开放。
