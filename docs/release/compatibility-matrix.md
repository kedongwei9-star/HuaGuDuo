# HuaGuDuo 兼容矩阵（M5 · 5.0.0）

> 一套源码 + 5 个 TOC + 1 个安装包。本表是"哪个客户端会加载哪个 TOC / 哪套循环数据"的唯一口径，
> 离线门禁读数与实机状态一起记；实机列在 M6 前一律为"未验证"。
> 维护规则：新增客户端/flavor、改 Interface、改 APL 池归属，必须同步本表 + `tools/check_toc.py` + 5 个 TOC。

## 1. flavor / TOC / 数据池

| flavor | 客户端（安装目录） | 客户端版本 | Interface | 选取的 TOC | APL 池目录 | 专精数 | 池内文件 | TOC 内 .lua |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Vanilla 经典旧世 | `_classic_era_` | 1.15.9 | 11509 | `HuaGuDuo_Vanilla.toc` | `APL/vanilla/` | 20 | 20 | 38 |
| TBC 燃烧远征 | `_anniversary_` | 2.5.6 | 20506 | `HuaGuDuo_TBC.toc` | `APL/tbc/` | 27 | 27 | 45 |
| Wrath 巫妖王 / 泰坦 | `_classic_titan_` | 3.80.2 | 38002 | `HuaGuDuo_Wrath.toc` | `APL/titan/` | 30 | 30 | 48 |
| Mists 熊猫人 | `_classic_` | 5.5.4 | 50504 | `HuaGuDuo_Mists.toc` | `APL/mop/` | 34 | 34 | 52 |
| （兜底） | 任意/未识别 | — | `11509,20506,38002,50504` | `HuaGuDuo.toc` | 四端全量 | 111 | 111 | 129 |

- `WOW_PROJECT_ID` 映射（`Core/Compat.lua`）：2=Vanilla、5=TBC、11=Wrath（泰坦 3.80.2）、19=Mists；
  缺失时用 `GetBuildInfo()` 的 Interface 号分档兜底（10000–19999 Vanilla / 20000–29999 TBC /
  30000–39999 Wrath / 50000–59999 Mists）。
- 客户端只加载**一个** TOC：命中 flavor TOC 就用它（只装本端池），否则加载兜底 TOC（装四端全量，
  由 `APL\APL_Loader.lua` 按 flavor 只挂本端那一池）。
- 不存在的职业/专精不删文件：TBC/Vanilla 池内没有 DK/武僧，由 Loader 在运行时按 flavor 跳过注册。

## 2. 离线门禁读数（2026-12-30 版本隔离修复轮，实测）

命令：`bash tools/gates.sh <out> <repo>`（完整日志随交付 `gates-isolation-fix.log`）。

| 门禁 | Vanilla | TBC | Wrath | Mists |
| --- | --- | --- | --- | --- |
| 兼容冒烟 `tools/compat_smoke.lua` | 55 通过 / 0 失败 | 68 / 0 | 72 / 0 | 74 / 0 |
| 核心层逐拍 `tools/core_ticks.lua` | 全部节拍无报错 | 无报错 | 对 M0 基线 diff=0 | 无报错 |
| 逐专精逐拍（兜底 TOC） | 20 专精 / 360 拍 **diff=24（见 §6.3）** | 27 / 486 diff=0 | 30 / 540 diff=0 | 34 / 612 diff=0 |
| 逐专精逐拍（本端 flavor TOC） | 与兜底一致（互 diff=0），对 M3 基线 diff=24 | diff=0 | diff=0 | diff=0 |
| 表现层加载冒烟 `tools/ui_smoke.lua` | 581 / 0 | 580 / 0 | 580 / 0 | 580 / 0（兜底 580 / 0） |
| 预置存档回归（`HGD_SEED_SV=1`） | 584 / 0 | 583 / 0 | 583 / 0 | 583 / 0（兜底 583 / 0） |
| 包内复跑（解压后同口径） | 通过（逐拍 diff=24 同源码树） | 通过 | 通过 | 通过 |
| Node 静态 API | **N/A-未构建**（事实库缺失，退出码 3；见 §6.4） | 同左 | 同左 | 同左 |

（逐拍合计 111 专精 × 18 拍 = **1998 条**；Wrath/TBC/Mists 对 M3 交接基线 diff=0，
Vanilla 为 diff=24 且与基线完全一致 —— 不是 diff=0，原因见 §6.3。）

## 3. 实机状态

| flavor | 加载/无 Lua 错误 | TOC 选取符合上表 | 切专精 | 木桩推荐 | 旧存档迁移 | 贴图/浮雕/HUD |
| --- | --- | --- | --- | --- | --- | --- |
| Vanilla | 未验证（M6） | 未验证（重点 M5-R1） | 未验证 | 未验证 | 未验证 | 未验证 |
| TBC | 未验证（M6） | 未验证（重点 M5-R1） | 未验证 | 未验证 | 未验证 | 未验证 |
| Wrath/泰坦 | 未验证（M6） | 未验证（重点 M5-R1） | 未验证 | 未验证 | 未验证 | 未验证 |
| Mists | 未验证（M6） | 未验证（重点 M5-R1） | 未验证 | 未验证 | 未验证 | 未验证 |

## 4. 已知限制与回退

| 限制 | 触发条件 | 回退动作（都可逆） |
| --- | --- | --- |
| flavor TOC 未被客户端识别 | 老客户端只认 `-Flavor` 连字符写法 | 删除四个 `HuaGuDuo_*.toc`，只保留兜底 → 行为等价 M4（功能不丢） |
| TOC 与 `WOW_PROJECT_ID` 不一致 → APL 未挂载 | 识别错端 | 同上（兜底 TOC 装全量池，靠 Loader 挂载）；随后修 `Core/Compat.lua` 的映射 |
| 泰坦 3.80.2 的 Interface 号变动 | 客户端升级 | 只改 `HuaGuDuo_Wrath.toc` + 兜底逗号列表 + 本表 + `check_toc.py` 的期望值 |
| 新客户端（如未来 Forever） | 新增 flavor | 新增 `APL/<new>/` 池 → 新增 `HuaGuDuo_<New>.toc` → 更新 5 处（TOC/校验器本表/Compat 映射/Loader `SPEC_AVAIL`） → 打包 |

---

## 5. M6 集成后更新（2026-12-30）

集成提交 `e147677`（merge `5b196b3`，84 提交）：`audit/apl-bugs` 合入 `refactor/unified`，
`tools/` 完整、`Core/Executor.lua` BOM 已清（`bom=0`）、`tools/__pycache__` 已清并加 `.gitignore`。

| 项 | Vanilla | TBC | Wrath | Mists | 兜底 |
| --- | --- | --- | --- | --- | --- |
| Interface | 11509 | 20506 | 38002 | 50504 | `11509,20506,38002,50504` |
| TOC 内 .lua（本轮实测，语音下线后） | 40 | 47 | 50 | 54 | 131 |
| APL 池文件 / 专精 | 20 | 27 | 30 | 34 | 111 |
| 兼容冒烟 | 55 / 0 | 68 / 0 | 72 / 0 | 74 / 0 | — |
| 逐专精逐拍（对 M3 基线） | 20 专精 / 360 拍 **diff=24（§6.3）** | 27 / 486 diff=0 | 30 / 540 diff=0 | 34 / 612 diff=0 | 111 专精 / 1998 拍（Vanilla 段 diff=24） |
| UI 加载冒烟（`ui_smoke`） | 513 / 0 | 512 / 0 | 512 / 0 | 512 / 0 | 512 / 0 |
| 预置存档回归（`HGD_SEED_SV=1`） | 516 / 0 | 515 / 0 | 515 / 0 | 515 / 0 | 515 / 0 |
| 实机（M6 四端） | 待 QA 签字 | 待 QA 签字 | 待 QA 签字 | 待 QA 签字 | — |

- 安装包口径：**150 文件**（148 运行文件 + 根级合规物 `LICENSE`、`THIRD_PARTY_NOTICES.md`），
  五 TOC 版本 5.0.0，**包内音频 0 个**（音频播报下线）；`docs/ tools/ contracts/ .git/ *.ps1 *.json` 一律不进包。
- 合规物是 readiness 补丁新增的白名单项（此前只留在仓库与发布页，M5-R4 遗留项），按文件名精确放行。
- 兜底 TOC 仍是四端全量，因此"flavor 识别失败"只损失体积、不损失功能（回退口径见 §1 末条）。

---

## 6. 版本隔离修复轮实测口径（2026-12-30，`fix/version-isolation`）

> 本节把此前按"上一轮包"抄下来的读数换成**本轮真跑出来的数字**，并保留审计稿口径以便对账。
> 两套数字的差异逐项写明来源，不合并、不四舍五入。

### 6.1 文件数与专精数

| 口径 | Vanilla | TBC | Wrath | Mists | 兜底 |
| --- | --- | --- | --- | --- | --- |
| 审计稿（`c04a3f1`，未含 `UI\Settings6.lua` 与本轮 `Data\HealSpells.lua`） | 41 | 48 | 51 | 55 | 132 |
| 版本隔离轮实测（`fix/version-isolation`） | 42 | 49 | 52 | 56 | 134 |
| 本轮实测（`refactor/remove-voice`：两个 TOC 行删除） | 40 | 47 | 50 | 54 | 131 |
| APL 池文件 / 可加载专精 | 20 | 27 | 30 | 34 | 111 |

- 差值 2 的来源逐条可查：`UI\Settings6.lua`（`ff4f05b` 引入，审计稿未计）+1；
  本轮 `Data\HealSpells.lua`（A01 治疗表迁出引擎）+1。两个 flavor 段各登记一次，故四端与兜底同步 +2。
- "文件"= TOC 里的 `.lua` 加载项条数（`tools/check_toc.py` 与本表同口径，均含 `Libs\LibStub\LibStub.lua`）。

### 6.2 表现层冒烟（`tools/ui_smoke.lua`）

| 口径 | Vanilla | TBC | Wrath | Mists | 兜底 |
| --- | --- | --- | --- | --- | --- |
| 审计稿（`ac9e7a6`） | 573 | 573 | 573 | 574 | 573 |
| 版本隔离轮实测 | 581 | 580 | 580 | 580 | 580 |
| 本轮实测（删语音用例 68 条） | 513 | 512 | 512 | 512 | 512 |

- 版本隔离轮的差值来自新增的 §13（A04 门控 5 条 + A06 文档读数 2 条）；桩同时补了 `Disable`/`Enable`/`IsEnabled`
  的启用态读回（此前落到"未知键空实现"，置灰行为无法断言）。
- 本轮计数下降 68 条：删除语音音频/播报/音色用例（§5/§6/§7.5/§7.6/§11.5/§12.7/§12.13–.14），
  另以 §12.7「已删键零命中 / 零残留」负向断言替代；预置存档口径同步为 516 / 515 / 515 / 515 / 515，0 失败。

### 6.3 Vanilla 逐拍：是 diff=24，不是 diff=0

- 实测：`COMPAT_PROFILE=vanilla APL_DIR=APL/vanilla lua tools/apl_ticks.lua` 与 M3 交接基线
  `/home/trae/huaguduo-m3-handoff/verification/new-vanilla.txt` 比对，**diff=24**；
  本端 flavor TOC 与兜底 TOC 之间互 diff=0。
- 24 行 = 2 行区段头 + 11 行旧值 + 11 行新值，对应 **`MAGE:FROST` 第 07–17 拍**：
  基线推荐 `10181`（冰霜新星），现版推荐 `12472`（急速冷却），共 11 拍。
- 证据：`docs/qa/integration-5.0.0-fixes/evidence-rerun/vanilla-frost-11beats.diff`（逐拍全文）。
- 该差异在基线 `gates-final.log` 就存在且同为 24；本轮未改任何 `APL/` 数据与推荐逻辑，
  故门禁总体 `rc=1` 的唯一原因仍是它，**不得写成"门禁全部通过"**。

### 6.4 Node 静态 API：N/A-未构建

- 事实库 `docs/qa/api_factbase/api_facts.json` 是构建产物、不入库；本轮未伪造、未入库空表。
- `tools/api_static_check.js` 缺事实库时输出 `N/A-未构建` 并以**退出码 3** 结束，不打印 findings/通过；
  `tools/gates.sh` 第 8 组把退出码 3 记为 `显式 N/A`（不计通过、不计失败），`SUMMARY.txt` 单独计数。
- 接入入口不变：`node tools/build_api_factbase.js --client-dir "<WoW 安装目录>\_classic_titan_"`；
  也可 `--facts <path>` 指向已建好的事实库。

### 6.5 实机状态

本轮全部为离线门禁，四端实机仍为 **未验证**（见 §3）；版本隔离的界面置灰观感、
未识别客户端提示的实际可见性需进客户端确认。
