# M2 前置 · 直调原生 API 收敛建议（v1，供拍板）

| 项目 | 内容 |
| --- | --- |
| 结论 | 采用**混合方案 C**：核心层逐点桥接（A）+ APL 数据层"环境注入一行法"（B）+ 少量语义不同者逐点改 |
| 本轮范围 | 只出建议，**未改任何调用点**（`9a070ba` 只补 `Compat` 新接口） |
| 计数基准 | `refactor/unified` @ `9a070ba`，正则 `(?<![.\w])API\s*\(`（排除 `C_Spell.xxx(` 形式） |
| 原文依据 | `UNIFY_SINGLE_PACKAGE.md` §7.2（只写 Compat）、§8（APL 统一与裁剪） |

---

## 1. 范围与计数

### 1.1 口径说明

用户口径「约 211 处」接近 `GetSpellInfo(110) + GetSpellCooldown(42) + 光环类(22) + IsSpellKnown(15)`
的合计；本机按 14 个跨版本敏感 API 全量统计为 **592 处**（差额集中在该口径未含的
`GetSpellTexture(272)`、`UnitCastingInfo/ChannelInfo(91)`、`IsSpellInRange(36)`）。
两个口径不矛盾，下面的实施按 592 的全量口径排期。

### 1.2 按文件分组

| 分组 | 处数 | 特征 |
| --- | --- | --- |
| `APL_*.lua`（30 个专精数据文件） | **451** | 数据 + 少量判定函数；其中 4 个为冻结项（法师/平衡德/惩戒骑/兽王猎） |
| `Executor.lua` | **72** | 释放层禁区，改动需双人评审；读多写少 |
| `UI.lua` | **43** | 图标/文本/冷却显示，表现层 |
| `Engine.lua` | **12** | M1 已迁走大部分；剩余为 `GetSpellInfo`/`UnitCastingInfo` 等只读 |
| `AuraQuery.lua` | **9** | 光环扫描内部 |
| `HGD_*.lua` | **5** | 机制/爆发策略的少量查询 |

### 1.3 按 API 与「是否已进 Compat」

| API | 处数 | Compat 现状 | 缺失端（基线实证） |
| --- | --- | --- | --- |
| `GetSpellTexture` | 272 | `Compat.SpellTexture` ✅ | 熊猫人（无旧全局） |
| `GetSpellInfo` | 110 | `Compat.SpellInfo/SpellName` ✅ | 熊猫人 |
| `UnitChannelInfo` | 46 | `Compat.ChannelInfo` ✅（新增） | 需实测 |
| `UnitCastingInfo` | 45 | `Compat.CastInfo` ✅（新增） | 需实测 |
| `GetSpellCooldown` | 42 | `Compat.SpellCooldown` ✅ | 熊猫人 |
| `IsSpellInRange` | 36 | **无包装（缺口）** | 需实测（现代为 `C_Spell.IsSpellInRange`） |
| `IsSpellKnown` | 15 | `Compat.SpellIsKnown` ✅ | 熊猫人 |
| `UnitBuff/UnitDebuff/UnitAura` | 22 | `Compat.AuraScan/AuraRaw` ✅ | 熊猫人（无原生元组） |
| `GetItemSpell` / `GetInventoryItemCooldown` | 4 | `Compat.ItemSpell/InventoryCooldown` ✅ | 熊猫人 |

> 缺口 1 项：`Compat.SpellInRange(spell, unit)` 需在 M2 Step 1 补（36 处，含 4 处引擎判定）。

### 1.4 Step 0 冻结快照（工具口径，实施前的基线）

`tools/check_flavor_discipline.js` 已内置「直调原生 API 清单」段，为避免口径漂移，冻结如下：

- **API 集合**：上表 14 个跨版本敏感 API（`GetSpellTexture` / `GetSpellInfo` / `UnitChannelInfo` /
  `UnitCastingInfo` / `GetSpellCooldown` / `IsSpellInRange` / `IsSpellKnown` / `UnitBuff` / `UnitDebuff` /
  `UnitAura` / `GetItemSpell` / `GetInventoryItemCooldown` / `GetSpellCharges` / `GetSpellPowerCost`）。
- **正则**：`(?<![.\w])API\s*\(`，按出现次数计（一行两处算两处），排除 `C_Spell.xxx(` 形式。
- **排除项**：纯注释行（`^\s*--`）与 `--@compat-allow` … `--@compat-end` 之间的诊断只读探测。

| 分组 | 冻结值 | 说明 |
| --- | --- | --- |
| 合计 | **551** | 本文档 §1.2 的 592 是"含注释行与诊断块"的宽口径，两者差 43 处（注释提及 + 诊断探测），不是漏计 |
| `APL_*.lua` | 446 | M3 处理（环境注入 + 少量逐点改）；与 §1.2 的 451 差 5 处，全部落在注释/诊断块 |
| `Executor.lua` | 62 | M2 Step 2，分三批清零 |
| `Engine.lua` | 10 | M2 Step 1 清零 |
| `AuraQuery.lua` | 9 | M2 Step 1 清零；其中 1 处是 `local UnitAura = Compat.AuraRaw` 别名的调用点，Step 1 改成直呼 `Compat.AuraRaw` 后自然归零 |
| `UI.lua` | 19 | M4 处理（§1.2 的 43 同为宽口径差额） |
| `HGD_*.lua` | 5 | 非 M2 范围，留后续 |

工具输出即为后续每步的对拍依据：默认 warning 级只打印计数，加 `--core-zero` 时
`Engine/AuraQuery/Executor` 非 0 即判失败（M2 收口门禁用）。

---

## 2. 方案取舍

| 方案 | 做法 | 优点 | 代价 / 风险 |
| --- | --- | --- | --- |
| **A 逐点桥接** | 592 处全部改成 `Compat.*`（或 `HuaGuDuo.C.*`） | 完全符合 §7.2「业务只调 C」；静态可查；无运行时魔法；lint 可升 error | APL 数据文件 diff 巨大（451 处），逐条审阅不现实；冻结 4 项都要 RFC；易在批量替换中改错语义（如 `GetSpellCharges` 与冷却的语义差别） |
| **B 环境注入** | 每个 APL 文件头加 1 行 `setfenv(1, HuaGuDuo.APLEnv)`；`APLEnv.__index` 指向 `_G`，只覆盖缺失的 6–8 个 API 名 | 不写 `_G`、不是全局注入（不产生 taint）；APL 正文零改动，diff 仅 30 行；冻结项只需 1 行 | ① 依赖 `setfenv` 在四端的可用性（**待实测**）；② 掩盖"哪些 API 真的缺失"，可维护性差；③ 环境转发必须完整（`HuaGuDuo.*`、`wipe`、`math` 等），写漏会在战斗中才暴露；④ lint/静态检查对 APL 失效（字面不改）；⑤ 与 §7.2 字面要求相悖 |
| **C 混合（推荐）** | 核心层（Engine/AuraQuery/Executor/UI/HGD_*，共 141 处）走 A；APL 层 451 处走 B 的"环境注入"，**只对语义不同的极少数**（预估 ≤20 处，如 `GetSpellCharges`、`IsSpellInRange`）走 A | 核心层可测可控、diff 可读；APL 层改动面最小、不破坏数据文件可读性；冻结项成本降到 1 行/项 | 需要一次"环境注入可用性"实测作为前置门；两套机制并存，需在文档与 lint 里写清适用范围 |

**推荐 C**，理由：APL 文件是**数据**，451 处机械替换会把"数据文件"变成"代码文件"，
既难审阅也难以在 M3 按端裁剪时做 diff；而核心层 141 处是真正的业务代码，逐点改造成本可控。

---

## 3. 分步实施（每步独立可回滚）

| 步 | 范围 | 内容 | 验收 |
| --- | --- | --- | --- |
| **0** | 全仓 | 固化本文件 §1 计数快照；`check_flavor_discipline.js` 增加"直调原生 API"清单（先 warning 级，列出 592 处） | `node tools/check_flavor_discipline.js` 输出计数与分组，可与本文件对拍 |
| **1** | 核心层 21 处 | `Engine`(12) / `AuraQuery`(9) 剩余只读调用改 `Compat.*`；补 `Compat.SpellInRange` | 三门禁 + 实机木桩：单目标/多目标/移动战各 3 分钟推荐序列 diff = 0 |
| **2** | `Executor` 72 处 | 分 3 批：②-1 只读判定（射程/读条/图标）；②-2 文本与提示；②-3 释放前置（禁区，双人评审） | 每批单独提交 + 实机木桩（含工程手套/饰品/药水/CD 判定段落） |
| **3** | `UI` 43 处 | 图标/倒计时/文本取数；与 M4 表现层工作合并批次 | 实机看面板/HUD 无异常、脱战构建不报错 |
| **4** | `APL_*.lua` 451 处 | 先做 3 个试点（1 冻结外 DPS / 1 治疗 / 1 冻结项待 RFC）验证环境注入 → 全量 30 个各加 1 行，并把 ≤20 处语义不同者逐点改 | 试点专精木桩 5 分钟输出 diff = 0 后再铺开；冻结项单独提交 |
| **5** | 冻结 4 项 | 法师/平衡德/惩戒骑/兽王猎：提 RFC（改动点 = 1 行环境注入 + 可能的 `GetSpellCharges`） | RFC 通过 + 双签 + 独立提交 |
| **6** | 收口 | lint 的"直调原生 API"由 warning 升 error（APL 层保留白名单）；更新 §7.2 纪律文档 | CI/本地门禁全绿；残留 white-list 只有 `APL_Importer` 沙箱 |

预估工作量：Step 1 ≈ 半天，Step 2 ≈ 1 天，Step 3 ≈ 半天，Step 4 ≈ 1 天（含 3 次试点对拍），
Step 5 取决于 RFC 排期。**不建议把 Step 4 与 Step 2 并行**（同一套木桩对拍会互相干扰定位）。

---

## 4. 风险

| # | 风险 | 影响 | 缓解 |
| --- | --- | --- | --- |
| 1 | 推荐序列变化（改法错、语义错） | 循环卡死/漏技能，最高等级 | 单文件单提交；每步实机木桩 5 分钟推荐序列 diff；保留 `refactor/unified` 与 M0 tag 回滚 |
| 2 | `setfenv` 在四端不可用或被限制 | 方案 B 失效 | Step 4 试点前先做 1 个专精实测；不可用则退化为 A 并重排工作量 |
| 3 | 环境转发写漏（APL 里用到的全局） | 战斗中才报错，难定位 | `APLEnv.__index` 指向 `_G`，只在白名单键上覆盖；试点期开 `--@apl-env-audit` 记录未命中键 |
| 4 | 冻结 4 项被动改动 | 违反冻结纪律 | 单独 RFC + 双签 + 独立提交；等 RFC 期间其余 26 个先做 |
| 5 | 性能：桥接多一层调用 | APL 求值每帧数百次 | 调用点用局部 upvalue 绑定（`local C = HuaGuDuo.C`）；Step 2 后跑 P95 复核 §7.2 预算 |
| 6 | 与 M3 的 APL 按端裁剪冲突 | 打包白名单要按文件切 | APL 文件边界与文件名不动（只加文件头 1 行），裁剪仍按文件粒度 |
| 7 | `IsSpellInRange`/`UnitCastingInfo` 的现代返回口径未实测 | 改完仍可能错 | Step 1 前先补实测记录（`/hgd env` 已有探针），结果回填 §1.3 表 |

---

## 5. 需要用户拍板

1. **APL 层方案**：选 C（环境注入，30 行改动）还是 A（451 处逐点改）？
2. **是否允许改 APL 文件头**（1 行/文件）：这是"数据文件"与"代码文件"的边界，需你确认不算破坏冻结精神。
3. **冻结 4 项的 RFC 窗口**：M2 内开，还是推到 M2 之后？
4. **`Compat.SpellInRange` 是否纳入 M2 Step 1**（涉及 36 处，含 4 处引擎判定）。
5. **lint 升级为 error 的时点**（Step 6 一次到位，还是每步升一部分）。
6. **节奏**：接受"6 步 + 每步实机木桩"（周期变长、但每步可回滚）吗？
