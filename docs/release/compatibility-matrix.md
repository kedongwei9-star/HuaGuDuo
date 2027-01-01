# HuaGuDuo 兼容矩阵（M5 · 5.0.0）

> 一套源码 + 5 个 TOC + 1 个安装包。本表是"哪个客户端会加载哪个 TOC / 哪套循环数据"的唯一口径，
> 离线门禁读数与实机状态一起记；实机列在 M6 前一律为"未验证"。
> 维护规则：新增客户端/flavor、改 Interface、改 APL 池归属，必须同步本表 + `tools/check_toc.py` + 5 个 TOC。

## 1. flavor / TOC / 数据池

| flavor | 客户端（安装目录） | 客户端版本 | Interface | 选取的 TOC | APL 池目录 | 专精数 | 池内文件 | TOC 内 .lua |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Vanilla 经典旧世 | `_classic_era_` | 1.15.9 | 11509 | `HuaGuDuo_Vanilla.toc` | `APL/vanilla/` | 20 | 20 | 46 |
| TBC 燃烧远征 | `_anniversary_` | 2.5.6 | 20506 | `HuaGuDuo_TBC.toc` | `APL/tbc/` | 27 | 27 | 53 |
| Wrath 巫妖王 / 泰坦 | `_classic_titan_` | 3.80.2 | 38002 | `HuaGuDuo_Wrath.toc` | `APL/titan/` | 30 | 30 | 56 |
| Mists 熊猫人 | `_classic_` | 5.5.4 | 50504 | `HuaGuDuo_Mists.toc` | `APL/mop/` | 34 | 34 | 60 |
| （兜底） | 任意/未识别 | — | `11509,20506,38002,50504` | `HuaGuDuo.toc` | 四端全量 | 111 | 111 | 137 |

- 「TOC 内 .lua」= 该 TOC 里以 `.lua` 结尾的加载行数（与 `tools/check_toc.py` 同口径），
  2026-12-31 语音下线后实测值；历史轮次的数字与差值来源见 §6.1。
- `WOW_PROJECT_ID` 映射（`Core/Compat.lua`）：2=Vanilla、5=TBC、11=Wrath（泰坦 3.80.2）、19=Mists；
  缺失时用 `GetBuildInfo()` 的 Interface 号分档兜底（10000–19999 Vanilla / 20000–29999 TBC /
  30000–39999 Wrath / 50000–59999 Mists）。
- 客户端只加载**一个** TOC：命中 flavor TOC 就用它（只装本端池），否则加载兜底 TOC（装四端全量，
  由 `APL\APL_Loader.lua` 按 flavor 只挂本端那一池）。
- 不存在的职业/专精不删文件：TBC/Vanilla 池内没有 DK/武僧，由 Loader 在运行时按 flavor 跳过注册。

## 2. 离线门禁读数（2026-12-30 版本隔离修复轮，当轮日志 · 历史）

命令：`bash tools/gates.sh <out> <repo>`（完整日志随交付 `gates-isolation-fix.log`）。
**本节数字是该轮当时的日志快照，不是当前读数**；当前读数为 §5/§6.1/§6.2（2026-12-31 语音下线后重新实测）。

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
| TOC 内 .lua（本轮实测，`feat/feedback-snapshot`：在 P3 基础上 +`Core\Feedback.lua`） | 46 | 53 | 56 | 60 | 137 |
| APL 池文件 / 专精 | 20 | 27 | 30 | 34 | 111 |
| 兼容冒烟 | 55 / 0 | 68 / 0 | 72 / 0 | 74 / 0 | — |
| 逐专精逐拍（对 M3 基线） | 20 专精 / 360 拍 **diff=24（§6.3）** | 27 / 486 diff=0 | 30 / 540 diff=0 | 34 / 612 diff=0 | 111 专精 / 1998 拍（Vanilla 段 diff=24） |
| UI 加载冒烟（`ui_smoke`） | 966 / 0 | 965 / 0 | 965 / 0 | 965 / 0 | 965 / 0 |
| 预置存档回归（`HGD_SEED_SV=1`） | 969 / 0 | 968 / 0 | 968 / 0 | 968 / 0 | 968 / 0 |
| 实机（M6 四端） | 待 QA 签字 | 待 QA 签字 | 待 QA 签字 | 待 QA 签字 | — |

- §5 的「UI 加载冒烟 / 预置存档回归」两行为**本分支 `feat/feedback-snapshot` 实测读数**（含 §20 实机采集 124 条新增断言），
  不与基线混写：基线 `c528e5b` 同口径为 842 / 841 ×4 与 845 / 844 ×4；复验前 `8c84440` 为 927 / 926 ×4 与 930 / 929 ×4；
  增量复验后（`c810546`）为 952 / 951 ×4 与 955 / 954 ×4；`895627f` 为 962 / 961 ×4 与 965 / 964 ×4；§2 表是 2026-12-30 历史快照，勿引用。
- 实机采集文本口径：全文预算 **48000 字符**（120 s 真实强度实测 32943 字符，未截断），按 **4000 字符**切段
  （48000 满文本按行边界实际切 13 段；满环长名灌入实测 47983 字符）；超过预算**只按整行**丢头、只保留尾部窗口，
  头部 `truncated=1` + `kept_from=<窗口起点秒>`，面板提示"仅保留最近 X 秒"（`keptSecs` 1 位小数）。
- 安装包口径：**156 文件** = 137 `.lua` + 12 `.tga` + 5 个 TOC + 2 个根级合规物（`LICENSE`、`THIRD_PARTY_NOTICES.md`），
  五 TOC 版本 5.0.0，**包内音频 0 个**；`docs/ tools/ contracts/ .git/ *.ps1 *.json` 一律不进包。
- 历史值更正：版本隔离轮候选包实测 **5003** 文件（133 `.lua` + 12 `.tga` + 4851 音频 + 5 TOC + 2 合规物），
  旧稿写 5005（多算 2，其算法未能复现）；本轮 150 = 5003 − 4851（音频）− 2（`Data\VoiceIndex.lua`、`UI\Voice.lua`）。
- 合规物是 readiness 补丁新增的白名单项（此前只留在仓库与发布页，M5-R4 遗留项），按文件名精确放行。
- 兜底 TOC 仍是四端全量，因此"flavor 识别失败"只损失体积、不损失功能（回退口径见 §1 末条）。

---

## 6. 版本隔离修复轮实测口径（2026-12-30，`fix/version-isolation`）

> 本节把此前按"上一轮包"抄下来的读数换成**本轮真跑出来的数字**，并保留审计稿口径以便对账。
> 两套数字的差异逐项写明来源，不合并、不四舍五入。

### 6.1 文件数与专精数

| 口径 | Vanilla | TBC | Wrath | Mists | 兜底 |
| --- | --- | --- | --- | --- | --- |
| 审计稿 `c04a3f1`（无 `UI\Settings6.lua`、无 `Data\HealSpells.lua`） | 40 | 47 | 50 | 54 | 131 |
| 集成基线 `ac9e7a6`（含 `UI\Settings6.lua`） | 41 | 48 | 51 | 55 | 132 |
| 版本隔离轮 `fix/version-isolation`（`dc6c070`，含 `Data\HealSpells.lua`） | 42 | 49 | 52 | 56 | 133 |
| P1 轮实测（`feat/hud-p1`，基于 `refactor/remove-voice`：+`Core\Vehicle.lua` +`Data\SpecRole.lua` +`UI\HudLayout.lua`） | 43 | 50 | 53 | 57 | 134 |
| P2 轮实测（`feat/hud-p2`，基于 `feat/hud-p1`：+`UI\HudPanels.lua`） | 44 | 51 | 54 | 58 | 135 |
| 本轮实测（`feat/feedback-snapshot`，基于 `feat/hud-p3`：+`Core\Feedback.lua`（实机一键采集）；基底仍为 `refactor/remove-voice`） | 46 | 53 | 56 | 60 | 137 |
| APL 池文件 / 可加载专精 | 20 | 27 | 30 | 34 | 111 |

- 逐段差值（四端与兜底同步，每个 flavor 段各登记一次）：
  `c04a3f1` 40 → `ac9e7a6` 41 = `UI\Settings6.lua`（`ff4f05b` 引入）；
  `ac9e7a6` 41 → `dc6c070` 42 = `Data\HealSpells.lua`（A01 治疗表迁出引擎）；
  `dc6c070` 42 → 本轮 40 = 删 `Data\VoiceIndex.lua` 与 `UI\Voice.lua` 两行（−2）。
  P1 轮 43 → P2 轮 44 = 新增 `UI\HudPanels.lua`（动态状态行：目标状态行 + 追踪光环行）。
  P2 轮 44 → P3 轮 45 = 新增 `Core\HudProfile.lua`（HUD 版本化配置档：导出/预览/应用/取消）。
- **旧稿更正**：旧稿把 `41 | 48 | 51 | 55 | 132` 标成审计稿 `c04a3f1`，实测该组是集成基线 `ac9e7a6`；
  `c04a3f1` 实测为 `40 | 47 | 50 | 54 | 131`。旧稿把版本隔离轮兜底写成 `134`，实测 `133`（差 1，
  旧算法未能复现），现统一以 TOC 行数为准。
- "文件"= TOC 里以 `.lua` 结尾的加载行数（`tools/check_toc.py` 与本表同口径，均含 `Libs\LibStub\LibStub.lua`）。
  复核：`for f in HuaGuDuo{,_Vanilla,_TBC,_Wrath,_Mists}.toc; do printf "%s " "$f"; grep -cE '^[^#].*\.lua$' "$f"; done`。

### 6.2 表现层冒烟（`tools/ui_smoke.lua`）

| 口径 | Vanilla | TBC | Wrath | Mists | 兜底 |
| --- | --- | --- | --- | --- | --- |
| 审计稿（`ac9e7a6`） | 573 | 573 | 573 | 574 | 573 |
| 版本隔离轮实测 | 581 | 580 | 580 | 580 | 580 |
| 本轮实测（P3：删语音 68 条 + A06/A04 新增 11 条 + P3 §19 配置档 54 条） | 842 | 841 | 841 | 841 | 841 |

- 读数命令：`COMPAT_PROFILE=<vanilla|tbc|titan|mop> HGD_TOC=<对应 TOC> lua tools/ui_smoke.lua`
  （包内复跑因无 `docs/` 会跳过 §13.6 的文档对拍，计数比源码树少 8 条：包内 833/834 vs 源码树 841/842，属预期）
  （预置存档口径再加 `HGD_SEED_SV=1`；兜底口径用 `HGD_TOC=HuaGuDuo.toc`）。
- 版本隔离轮的差值来自新增的 §13（A04 门控 5 条 + A06 文档读数 2 条）；桩同时补了 `Disable`/`Enable`/`IsEnabled`
  的启用态读回（此前落到"未知键空实现"，置灰行为无法断言）。
- 本轮计数下降 68 条：删除语音音频/播报/音色用例（§5/§6/§7.5/§7.6/§11.5/§12.7/§12.13–.14），
  另以 §12.7「已删键零命中 / 零残留」负向断言替代；预置存档口径同步为 845 / 844 / 844 / 844 / 844，0 失败。
  A06 轮又把 §13.6 从「写死文档数字」改成「文档值 == 现算值」并补 A04 P2 能力位用例，故 +11。

### 6.3 Vanilla 逐拍：是 diff=24，不是 diff=0（方向与技能名已更正）

- 实测：`COMPAT_PROFILE=vanilla APL_DIR=APL/vanilla lua tools/apl_ticks.lua` 与 M3 交接基线
  `/home/trae/huaguduo-m3-handoff/verification/new-vanilla.txt` 比对，**diff=24**；
  本端 flavor TOC 与兜底 TOC 之间互 diff=0。
- 24 行 = 2 行区段头 + 11 行基线值 + 11 行当前值，对应 **`MAGE:FROST` 第 07–17 拍**（共 11 拍）。
- **方向**：基线（M3）= `12472`（急速冷却 Cold Snap，旧数据把它当爆发技每拍推荐）；
  当前 = `10181`（寒冰箭 Frostbolt）。旧稿写成「基线 10181 / 现版 12472」，方向写反，
  且把 `10181` 认成冰霜新星（Frost Nova）——`10181` 是寒冰箭，冰霜新星是 `122`，与本案无关。
- 证据：`docs/qa/integration-5.0.0-fixes/evidence-rerun/vanilla-frost-11beats.diff`。该文件由
  `diff 当前 基线` 生成，因此 `<` 侧=**当前**（10181）、`>` 侧=**基线**（12472）；
  不能按常规 `diff 旧 新` 的顺序读，否则方向会颠倒（旧稿的错就出在这里）。
- 该差异在版本隔离轮就存在且同为 24；本轮未改任何 `APL/` 数据与推荐逻辑，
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

### 6.6 读数口径与复现（2026-12-31 语音下线后重新实测）

| 读数 | 唯一来源（命令） | 消费者 |
| --- | --- | --- |
| 各 TOC 的 `.lua` 行数 | `python3 tools/check_toc.py`（§0 组打印逐 TOC 行数） | 本表 §1 / §5 / §6.1 |
| UI 冒烟通过数 | `tools/ui_smoke.lua` 的 `结果:` 行（gates 第 9/11 组） | 本表 §6.2 |
| Vanilla 逐拍 diff | `tools/apl_ticks.lua` 输出 `diff行=N`（gates 第 5/6 组） | 本表 §2/§5/§6.3 |
| 包体文件数/哈希 | `tools/package.py --out dist --label candidate` + `--verify` | 本表 §5 |
| Node 静态 API | `tools/api_static_check.js` 退出码 3 = `N/A-未构建` | 本表 §6.4 |
| 关键字残留 | `tools/check_audio_removed.py`（英文 6 词 + 中文 4 词；运行期 0 命中，文档例外登记） | 本表 §6.7、报告 §12 |
| 包内文本关键字 | `tools/package.py --verify`（包内复算必须 0） | 本表 §5 |

- 以上四类数字都由 `tools/ui_smoke.lua` §13.6 在运行时**从仓库实测值反查文档**：
  TOC 行数由 TOC 文件现算、包体总数由「唯一 `.lua` + `Media/*.tga` + 5 TOC + 2 合规物」现算、
  逐拍 diff 与技能 ID 由证据 diff 文件现算、冒烟数由本轮断言计数自校。
  文档写错（例如把 133 写成 134、把方向写反）会直接让门禁 FAIL，不再依赖人工对表。
- 历史数字一律标注轮次与 commit；未标注轮次的数字视为错误。

### 6.7 A04 P2：设置能力位按当前 flavor 判定

- 旧实现：`SETTINGS.caps.Dispel.test()` 判 `next(Compat.DispelMatrix()) ~= nil`。`DispelMatrix()` 返回**四端整张矩阵**，
  任何一端有表就恒 true → 经典旧世（`VANILLA = {}`）的「一键驱散」永远不会被置灰，flavor 门控形同单保险。
- 现实现：取 `Compat.DispelMatrix()[Compat.Flavor]` 判本端子表是否非空（不回落 TITAN）；`flavors` 仍保留为第一道门。
- 负向（`ui_smoke` §13.8）：把当前 flavor 的子表抹掉、其它端保留 → 只带 `caps={"Dispel"}` 的条目必须置灰；
  恢复后判定须回到实测值。旧实现在该用例下会放行，故这条用例就是本次回归的哨兵。
