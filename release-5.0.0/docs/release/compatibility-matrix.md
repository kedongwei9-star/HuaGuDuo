# HuaGuDuo 兼容矩阵（M5 · 5.0.0）

> 一套源码 + 5 个 TOC + 1 个安装包。本表是"哪个客户端会加载哪个 TOC / 哪套循环数据"的唯一口径，
> 离线门禁读数与实机状态一起记；§3 实机列由质检填写，**签字前一律为"未验证"**。
> 维护规则：新增客户端/flavor、改 Interface、改 APL 池归属，必须同步本表 + `tools/check_toc.py` + 5 个 TOC。

## 1. flavor / TOC / 数据池

| flavor | 客户端（安装目录） | 客户端版本 | Interface | 选取的 TOC | APL 池目录 | 专精数 | 池内文件 | TOC 内 .lua |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Vanilla 经典旧世 | `_classic_era_` | 1.15.9 | 11509 | `HuaGuDuo_Vanilla.toc` | `APL/vanilla/` | 20 | 20 | 43 |
| TBC 燃烧远征 | `_anniversary_` | 2.5.6 | 20506 | `HuaGuDuo_TBC.toc` | `APL/tbc/` | 27 | 27 | 50 |
| Wrath 巫妖王 / 泰坦 | `_classic_titan_` | 3.80.2 | 38002 | `HuaGuDuo_Wrath.toc` | `APL/titan/` | 30 | 30 | 53 |
| Mists 熊猫人 | `_classic_` | 5.5.4 | 50504 | `HuaGuDuo_Mists.toc` | `APL/mop/` | 34 | 34 | 57 |
| （兜底） | 任意/未识别 | — | `11509,20506,38002,50504` | `HuaGuDuo.toc` | 四端全量 | 111 | 111 | 134 |

> `TOC 内 .lua` 为各 TOC 实际装载的 `.lua` 条目数（2026-12-30 发布评审对 `HuaGuDuo-5.0.0.zip` 逐行实测）。
> 构成：本端专精池 N + 共享层 5（`APL_Loader`/`APL_Importer`/`APL_ImportDecode`/`HGD_APLUtil`/`HGD_HealerCore`）
> + `Core` 7 + `Data` 4 + `Libs` 2 + `UI` 5。旧版本表记为 38/45/48/52/129，是 M6 新增
> `Core/Dispel.lua`、`Core/HudData.lua`、`UI/HudManager.lua`、`UI/Voice.lua`、`Data/VoiceIndex.lua`
> 之前的值，已按实测更正。

- `WOW_PROJECT_ID` 映射（`Core/Compat.lua`）：2=Vanilla、5=TBC、11=Wrath（泰坦 3.80.2）、19=Mists；
  缺失时用 `GetBuildInfo()` 的 Interface 号分档兜底（10000–19999 Vanilla / 20000–29999 TBC /
  30000–39999 Wrath / 50000–59999 Mists）。
- 客户端只加载**一个** TOC：命中 flavor TOC 就用它（只装本端池），否则加载兜底 TOC（装四端全量，
  由 `APL\APL_Loader.lua` 按 flavor 只挂本端那一池）。
- 不存在的职业/专精不删文件：TBC/Vanilla 池内没有 DK/武僧，由 Loader 在运行时按 flavor 跳过注册。

## 2. 离线门禁读数（5.0.0 最终提交，2026-12-30 复跑）

| 门禁 | Vanilla | TBC | Wrath | Mists |
| --- | --- | --- | --- | --- |
| 兼容冒烟 `tools/compat_smoke.lua` | 55 通过 / 0 失败 | 68 / 0 | 72 / 0 | 74 / 0 |
| 核心层逐拍 `tools/core_ticks.lua` | 全部节拍无报错 | 无报错 | 对 M0 基线 diff=0 | 无报错 |
| 逐专精逐拍（兜底 TOC） | 20 专精 / 360 拍 diff=0 | 27 / 486 diff=0 | 30 / 540 diff=0 | 34 / 612 diff=0 |
| 逐专精逐拍（本端 flavor TOC） | diff=0（且与兜底一致） | diff=0 | diff=0 | diff=0 |
| 表现层加载冒烟 `tools/ui_smoke.lua` | **363 通过 / 0 失败** | **362 / 0** | **362 / 0** | **362 / 0** |
| 预置存档回归（`HGD_SEED_SV=1`） | **366 / 0** | **365 / 0** | **365 / 0** | **365 / 0** |
| 随包音频 `tools/check_voice.py` | 四端共用 539 名 / 4851 文件 / 7.31 MB（红线 8 MB），一一对应 | 同左 | 同左 | 同左 |
| 包内复跑（解压后同口径） | 全部通过 | 全部通过 | 全部通过 | 全部通过 |

（逐拍合计 111 专精 × 18 拍 = **1998 条**，对 M3 交接基线 diff=0。）

> 2026-12-30 发布评审用 `runner/gates.sh` 在独立环境复跑 12 组，总体 `rc=0`，上表读数与之逐项一致；
> 表现层冒烟旧记录为 15/0，是 M4 单 TOC 口径（仅 15 条断言），M6 扩到 362/363 条后未回填，现已更正。
> 门禁 #8（Node 静态 API）因缺 `docs/qa/api_factbase/api_facts.json` **跳过**，不属"通过"。

## 3. 实机状态

记号：`未验证` = 无任何实机证据；`离线✔` = 该列有对应的离线门禁覆盖并已通过，**不等于实机通过**；
`不适用` = 该端不存在此场景。**本表实机列只能由质检在对应客户端填写并签字**，发布评审（2026-12-30）未把任何一格判为"通过"。

| flavor | 加载/无 Lua 错误 | TOC 选取符合上表 | 切专精 | 木桩推荐 | 旧存档迁移 | 贴图/浮雕/HUD |
| --- | --- | --- | --- | --- | --- | --- |
| Vanilla | 未验证／离线✔（语法 0 错；`Executor.lua` BOM 待实机确认） | 未验证／离线✔（重点 M5-R1） | 未验证／离线✔ | 未验证／离线✔（20 专精 × 18 拍 diff=0） | 未验证／离线✔（`LianYunDB` 已声明，迁移逻辑有回归） | 未验证／离线✔（UI 冒烟 363/0） |
| TBC | 未验证／离线✔（语法 0 错；`Executor.lua` BOM 待实机确认） | 未验证／离线✔（重点 M5-R1） | 未验证／离线✔ | 未验证／离线✔（27 专精 × 18 拍 diff=0） | 不适用（该端从无旧版插件，故 TOC 不声明 `LianYunDB`） | 未验证／离线✔（UI 冒烟 362/0） |
| Wrath/泰坦 | 未验证／离线✔（语法 0 错） | 未验证／离线✔（重点 M5-R1） | 未验证／离线✔ | 未验证／离线✔（30 专精 × 18 拍对 M0 基线 diff=0） | 不适用（同上） | 未验证／离线✔（UI 冒烟 362/0） |
| Mists | 未验证／离线✔（语法 0 错） | 未验证／离线✔（重点 M5-R1） | 未验证／离线✔ | 未验证／离线✔（34 专精 × 18 拍 diff=0） | 不适用（同上） | 未验证／离线✔（UI 冒烟 362/0） |

> 四端实机一栏为空是本次发布评审的 **P0 阻塞项**（见 `docs/release/release-notes-5.0.0.md` §4）：
> 质检未签字前不得发布。填写时请注明客户端 build、加载的 TOC 名与 `/hgd diag` 截取读数。

## 4. 已知限制与回退

| 限制 | 触发条件 | 回退动作（都可逆） |
| --- | --- | --- |
| flavor TOC 未被客户端识别 | 老客户端只认 `-Flavor` 连字符写法 | 删除四个 `HuaGuDuo_*.toc`，只保留兜底 → 行为等价 M4（功能不丢） |
| TOC 与 `WOW_PROJECT_ID` 不一致 → APL 未挂载 | 识别错端 | 同上（兜底 TOC 装全量池，靠 Loader 挂载）；随后修 `Core/Compat.lua` 的映射 |
| 泰坦 3.80.2 的 Interface 号变动 | 客户端升级 | 只改 `HuaGuDuo_Wrath.toc` + 兜底逗号列表 + 本表 + `check_toc.py` 的期望值 |
| 新客户端（如未来 Forever） | 新增 flavor | 新增 `APL/<new>/` 池 → 新增 `HuaGuDuo_<New>.toc` → 更新 5 处（TOC/校验器本表/Compat 映射/Loader `SPEC_AVAIL`） → 打包 |
| **Vanilla/TBC/Mists 无对应回滚包** | 5.0.0 是这三端首个受支持版本；`rollback/` 内 4.9.0 包只有泰坦 TOC（Interface 38002） | 只能走 L1（删四个 flavor TOC 留兜底，功能不丢）或 L4（卸载插件）；**不得**让这三端用户装 4.9.0 回滚包（跑不起来）。详见 `docs/release/m5-rollback-drill.md` §3.3 |
