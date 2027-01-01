# ISOLATION-FIX-REPORT（四端版本隔离审计 P0/P1 修复 · `fix/version-isolation`）

| 项 | 值 |
| --- | --- |
| 基线 | `/home/trae/huaguduo-settings6/fix-settings-6page.bundle`（`feat/settings-6page`，HEAD `ac9e7a6`） |
| 分支 | `fix/version-isolation`（从 `ac9e7a6` 拉出；**不合并 main、不推送、不发布、不打 tag**） |
| 范围 | A01(P0)、A02(P0)、A03(P1)、A04(P1)、A06(P1)；**A05 本轮不做**（见 §7） |
| 结论 | 五项全部落地，离线可复现；门禁总体 **rc=1**，唯一失败项是**基线就存在**的 Vanilla 逐拍 `diff=24`（§5.2），不得表述为"门禁全部通过" |
| 实机 | 四端均 **未实测**（无客户端环境），见 §6 |

---

## 1. 提交与改动面

| 提交 | 内容 |
| --- | --- |
| `9b5e1d6` | A01 治疗技能表按 flavor 迁到 `Data/HealSpells.lua` + 加载期登记 + 契约 §9 + 隔离用例 |
| `292188e` | A02 缺事实库时 `api_static_check.js` 显式 `N/A-未构建`（退出码 3） |
| `80dc4a3` | 门禁第 8 组改显式 N/A，新增第 12 组版本隔离断言；`tools/gates.sh` 入仓 |
| `29a837c` | A03 未识别客户端一次性日志 + `/hgd diag` 红色高亮 |
| `355650e` | A04 `SETTINGS.keys` 的 `flavors`/`caps` 门控（两套面板置灰 + 原因） |
| `db77ce4` | A01 补充：flavor 键名兼容小写写法（`titan/mop/tbc/vanilla`），未知值仍兜底 |
| 本提交 | A06 兼容矩阵改实测读数 + 发布说明/开发指引 + 本报告 |

改动文件：

- 新增：`Data/HealSpells.lua`、`tools/isolation_fix_test.lua`、`tools/gates.sh`、`docs/qa/ISOLATION-FIX-REPORT.md`
- 修改：`Core/Engine.lua`、五个 `.toc`、`APL/APL_Loader.lua`、`UI/UI.lua`、`UI/Settings6.lua`、
  `tools/api_static_check.js`、`tools/ui_smoke.lua`、`contracts/engine_api.md`、
  `docs/release/compatibility-matrix.md`、`docs/release/m6-release-notes.md`、`DEVELOPMENT.md`
- **未改**：`APL/**/APL_*.lua` 推荐逻辑、`Libs/`、`Executor` 施法与推荐链路、任何默认玩法行为

---

## 2. 逐项结论（已修 / 未修 / 未实测）

| 编号 | 结论 | 证据 |
| --- | --- | --- |
| A01 TBC 治疗判定 | **已修** | TBC 31 条治疗技能按 APL 治疗行反推并逐条注明 `文件:行`；加载期 `registerHealSpell` 真实调用；5 个专精端到端命中；Titan/MoP 24 条逐条不变；Vanilla 空表不报错；负向对照复现恒 false |
| A02 门禁假跳过 | **已修** | 缺库 → `N/A-未构建` + exit 3；gates 第 8 组记为「显式 N/A」并单独计数；未伪造/未入库事实库；`--facts` 入口保留 |
| A03 未知客户端 | **已修** | `PoolName()` 回落 TITAN 只打 1 条日志；`UnknownFlavor()` 可查；`/hgd diag` 红色高亮；`COMPAT_PROFILE=unknown` 用例 7/7 |
| A04 设置 flavor 门控 | **已修** | Vanilla 一键驱散；TBC/Vanilla/MoP 自动种族爆发/自动药水；两套面板都置灰并显示「本端不适用：原因」；支持端默认值/行为未改 |
| A06 文档读数 | **已修** | 兼容矩阵改为实测（§4），Vanilla 逐拍写明 `diff=24` 与 `FROST 07–17 10181→12472`，明确"不是 diff=0" |
| 四端实机 | **未实测** | 无客户端环境；需按 §6 逐端确认 |

---

## 3. A01：治疗判定（P0）

### 3.1 根因

- `Core/Engine.lua` 只有 `HEAL_SPELL_BASE`（24 个 WotLK rank）直接写入 `healSpells`；
- `Engine.registerHealSpell` **全仓零调用**；
- TBC 五个治疗专精 APL 的 `beingHealed()` 调 `isTargetBeingHealed`，但 25222/27136/26979 等 ID
  不在表内 → 命中恒 false → 重复治疗、顶掉大治疗。

### 3.2 修复

- 新增 `Data/HealSpells.lua`：`TITAN/MOP/TBC/VANILLA` 四张表，加载期 `RegisterCurrent()`
  按 `Compat.Flavor` 逐条 `Engine.registerHealSpell`；未知 flavor 与 APL 池同口径回落 TITAN。
- TBC 31 条来源（每行都有 `文件:行` 注释，例）：
  `25222 恢复` ← `APL/tbc/APL_DiscPriest.lua` Spell:41 / 行动行 106 / pickHeal 258-260；
  `25213/10963/2060 强效治疗术三档` ← Spell:43-45 / 行动行 108-110；
  `27136/25292 圣光术 r11/r9`、`27137/19943 圣光闪现 r7/r6` ← `APL_HolyPaladin.lua` Spell:38-41；
  `26979/26982/26980/33763/18562/26983` ← `APL_RestoDruid.lua` Spell:37-43；
  `25396/10396/25420/10468/25423/32594/25567` ← `APL_RestoShaman.lua` Spell:35-41。
- **没有凭空猜 ID**：表里没有任何一个 ID 在对应 APL 里找不到出处；盾/吸收（真言术：盾、大地之盾）
  与原泰坦表口径一致计入；增益/驱散/回蓝（韧、祝福、智慧圣印、驱散魔法、激活、法力之潮等）不计入。
- MoP 沿用泰坦 24 条：MoP 治疗 APL 目前未调用 `isTargetBeingHealed`，为满足"MoP 行为不变"
  不换 ID；端专属 ID 表属于 A05，**不用空表充数**。
- `Core/Engine.lua` 删除 `HEAL_SPELL_BASE`，新增只读 `isHealSpellRegistered(id)`；
  五个 TOC 同步登记 `Data\HealSpells.lua`（先于治疗 APL、晚于 `Core\Engine.lua`）。
- `contracts/engine_api.md` 增 §9（契约版本 c1.2）。

### 3.3 断言与负向对照

`tools/isolation_fix_test.lua`（`tools/gates.sh` 第 12 组逐档跑）：

| 档位 | 断言 |
| --- | --- |
| `COMPAT_PROFILE=tbc` | 33/33 通过：表 ≥31 条、5 个专精代表技能 + 6 个降级 rank 全部已登记；CLEU 读条后 `isTargetBeingHealed` 为 true，10s 后回落 false |
| `titan` / `mop` | 各 28/28：24 条与迁移前**逐条同值同序**、每条仍登记、`48071` 仍能命中 |
| `vanilla` | 5/5：表为空、登记 0 条、CLEU 不报错且恒 false |
| `HGD_NO_HEAL_REG=1`（负向） | 3/3：不加载治疗表 → 未登记 → `isTargetBeingHealed` **复现恒 false**（证明原缺陷与修复点一致） |

---

## 4. A02：门禁假跳过（P0）

- `tools/api_static_check.js`：缺 `docs/qa/api_factbase/api_facts.json` 时
  打印 `N/A-未构建` + 重建入口，**exit 3**；不读库、不产出 findings、不写 JSON、不打印通过。
- 退出码写进文件头：`0` 无 findings / `1` 有 findings / `3` N/A-未构建。
- `tools/gates.sh` 第 8 组不再用 shell `if` 静默跳过：固定调用脚本，`3` → 「显式 N/A」，
  `SUMMARY.txt` 单独计数「显式 N/A 组数=1」；`0` 才叫通过，其它为失败。
- 发布说明（`docs/release/m6-release-notes.md`）与 `DEVELOPMENT.md §6.2` 同步写 `N/A-未构建` 口径。
- **未伪造事实库**：仓库里没有新增/修改任何 `api_facts.json`；`--facts <path>` 入口保留。
- 负向对照（第 12 组）：`node tools/api_static_check.js --facts /tmp/hgd-no-facts/api_facts.json`
  → `exit 3` 且输出含 `N/A-未构建`。

---

## 5. A03：未知客户端（P1）

- `APLLoader.PoolName()`：Flavor 缺失/不认识 → 回落 `TITAN`，**只打一条**红色日志
  （`unknownFlavorLogged` 去重），写明原值与 `Core/Compat.lua` 的补映射位置。
- 新增 `APLLoader.UnknownFlavor()`；`APLLoader.Debug()` 增客户端标签 / APL 池 / 被裁专精。
- `/hgd diag` 在未知客户端额外红色高亮一行（不依赖加载期日志是否被顶掉）。
- 用例 `COMPAT_PROFILE=unknown`：7/7 通过，断言 `Flavor=UNKNOWN`、`FlavorLabel` 含「未知客户端」、
  加载不崩、`PoolName=TITAN`、日志恰 1 条。

---

## 6. A04：设置 flavor 门控（P1）

- `UI.SETTINGS.keys` 新增 `flavors`（TITAN/MOP/TBC/VANILLA，缺省=全端）与 `caps`（能力位，缺省=无），
  新增 `SETTINGS.applicable(e)` 单一判定；`SETTINGS.caps.Dispel` 按 `Compat.DispelMatrix()` 是否为空判定。
- 覆盖（只呈现，不改默认值/运行期行为）：

| 键 | 不适用端 | 原因文案 |
| --- | --- | --- |
| `dispelEnabled` | Vanilla（另加 `Dispel` 能力位） | 经典旧世没有治疗专精循环数据，驱散动作无处插入 |
| `autoRacial` | TBC / Vanilla / MoP | 本端没有对应的种族爆发技能 ID（引擎 ID 表只覆盖泰坦） |
| `autoPotion` | TBC / Vanilla / MoP | 本端没有对应的爆发药水 ID（引擎 ID 表只覆盖泰坦） |

- 经典面板：`makeCheck` 保存标签与原文，构建末尾 `UI.applyFlavorGates()` 统一 `Disable` +
  灰色标签「（本端不适用：原因）」。
- 六页面板：`baseRow/addBool/addEnum/addSlider` 共用 `SETTINGS.applicable`，徽标显示「不可用」，
  tooltip 追加原因；新增只读 `S6.rowInfo(key)` 供离线断言。
- 断言（`tools/ui_smoke.lua` §13，四档 + 兜底全跑）：不适用键集精确匹配、经典控件 `IsEnabled()==false`、
  标签含原因、六页行文案一致、三项 `def` 未改；**支持端反向断言**（泰坦不得被置灰/被误标）。
  `dispelEnabled` 的默认值仍为 `false`、`autoRacial/autoPotion` 仍为 `true`，支持端行为零变化。

---

## 7. A06：文档读数（P1）

`docs/release/compatibility-matrix.md` 已改为实测（新增 §6，并修正 §2/§5 的旧稿数字）：

| 口径 | Vanilla | TBC | Wrath | Mists | 兜底 |
| --- | --- | --- | --- | --- | --- |
| 审计稿文件数（`c04a3f1`） | 41 | 48 | 51 | 55 | **132** |
| 本轮实测文件数 | 42 | 49 | 52 | 56 | **134** |
| 审计稿 UI 冒烟 | **573** | **573** | **573** | **574** | **573** |
| 本轮 UI 冒烟 | 581 | 580 | 580 | 580 | 580 |
| APL 池文件 / 专精 | 20 | 27 | 30 | 34 | 111 |

- 文件数差 2 的来源逐条写明：`UI\Settings6.lua`（审计稿未计）+1、本轮 `Data\HealSpells.lua` +1。
- UI 冒烟差的来源写明：本轮新增 §13（A04 5 条 + A06 2 条），并给出门禁桩补 `Disable/Enable/IsEnabled` 读回。
- Vanilla 逐拍：**diff=24，不是 diff=0**；24 行 = 2 行区段头 + 11 旧 + 11 新，对应
  `MAGE:FROST 07–17` 的 `10181`（冰霜新星）→ `12472`（急速冷却）；证据
  `docs/qa/integration-5.0.0-fixes/evidence-rerun/vanilla-frost-11beats.diff`；本轮未改 APL，故与基线一致。
- Node 静态 API 一栏写 `N/A-未构建`（§4）。

---

## 8. 回归与门禁（真实 rc）

命令：`bash tools/gates.sh /home/trae/hgd-isolation-fix/gates /home/trae/work-iso-fix`
日志：`gates-isolation-fix.log`（随交付）。**总体 rc=1**。

| 组 | 结果 |
| --- | --- |
| 0 多 TOC | 通过：五 TOC 无缺失/多余/重复，共享段逐行一致；文件数 42/49/52/56/134 |
| 1 Lua 语法 | 143 文件，0 error，0 BOM |
| 2 flavor 纪律 | 通过（含 core-zero） |
| 3 兼容冒烟 | 72 / 74 / 68 / 55，全 0 失败 |
| 4 核心层逐拍 | titan diff=0；mop/tbc/vanilla 无报错 |
| 5 逐专精逐拍 | titan/mop/tbc diff=0；**vanilla diff=24**（基线同值） |
| 6 本端 TOC 逐拍 | 四端对兜底互 diff=0；vanilla 对 M3 基线 diff=24 |
| 7 四套数据同端加载 | 四端 diff=0 |
| 8 Node 静态 API | **N/A-未构建**（exit 3，显式 N/A；不计通过） |
| 9 表现层冒烟 | 580 / 580 / 580 / 581 / 580，0 失败（含 §13 A04/A06） |
| 10 打包 + 包内复跑 | 5003 文件 / 原始 11 716 135 字节 / zip 8 759 620 字节；包内 UI 579/579/579/580，逐拍同源码树（vanilla diff=24） |
| 11 预置存档 | 583 / 583 / 583 / 584 / 583，0 失败 |
| 12 版本隔离断言 | A01/A03 五档全过（33/28/28/5/7）；A01 负向 3/3；A02 负向 exit 3 + N/A-未构建 |

**rc=1 的唯一原因**：Vanilla 逐拍 `diff=24`（第 5/6/10 组），基线 `gates-final.log` 同样为 24；
本轮未改任何 `APL/` 数据与推荐逻辑。

---

## 9. 未实测 / 风险

1. **四端实机全部未验证**：本轮无客户端环境，只做离线桩。需确认：
   - TBC 五个治疗专精：队友读条时不再重复顶治疗（用 `/hgd diag` + 木桩组队复现）；
   - A04 置灰观感：六页/经典两套面板的灰字与 tooltip 可读性、72%/4K 布局；
   - A03 未知客户端：真实非四端环境下日志与 `/hgd diag` 高亮的可见性。
2. A01 的治疗表只覆盖 TBC 五个治疗专精的**当前** APL 技能；后续新增/改 rank 必须同步登记。
3. MoP 仍是泰坦 24 条（A05 未做）；MoP 治疗 APL 若将来接入 `isTargetBeingHealed`，会得到泰坦 ID 的错配。
4. 门禁仍是 rc=1（Vanilla diff=24 为已知基线差异），发布前必须按此口径向 QA 说明。

---

## 10. 下一项：A05（共享层端专属 ID 表）

**本轮不做**（按要求）。现状：共享层仍有端专属 ID 表散落在 `Core/Engine.lua`
（`RACIAL_BURST_IDS`、`BURST_POTION_*`、`SPEC_SPELLS` 等）与 `Core/Compat.lua` 部分矩阵里，
形态与 A01 修掉的 `HEAL_SPELL_BASE` 相同：一套 ID 服务四端，非泰坦端静默失效。

建议做法（下一轮）：照 `Data/HealSpells.lua` 的模式，把这些表按 flavor 分键迁到 `Data/`，
加载期按本端注册/选取；**不得用空表占位**，每条 ID 需按对应端 APL 反推并注明来源；
同时补"非泰坦端 ID 不在表内即不生效"的显式诊断，避免继续出现 A01 这类静默恒 false。

---

## 11. 交付物

| 文件 | 说明 |
| --- | --- |
| `fix-version-isolation.bundle` | `fix/version-isolation` 分支 git bundle（含本报告提交） |
| `HuaGuDuo-5.0.0-isolation-fix-candidate.zip` | 白名单候选包（5003 文件，未发布） |
| `HuaGuDuo-5.0.0-isolation-fix-candidate-SHA256SUMS.txt` | 与 zip 并排的逐文件 sha256 清单（zip 内不含清单） |
| `HuaGuDuo-5.0.0-isolation-fix-candidate.zip.sha256` | 包体 sha256 |
| `gates-isolation-fix.log` | 门禁完整日志（rc=1，原因见 §8） |
| `ISOLATION-FIX-REPORT.md` | 本报告 |

复算：`python3 tools/package.py --verify <zip>`；清单与 zip 并排、不随包进入游戏目录。
