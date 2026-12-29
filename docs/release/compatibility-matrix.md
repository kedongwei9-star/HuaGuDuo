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

## 2. 离线门禁读数（M5 最终提交）

| 门禁 | Vanilla | TBC | Wrath | Mists |
| --- | --- | --- | --- | --- |
| 兼容冒烟 `tools/compat_smoke.lua` | 55 通过 / 0 失败 | 68 / 0 | 72 / 0 | 74 / 0 |
| 核心层逐拍 `tools/core_ticks.lua` | 全部节拍无报错 | 无报错 | 对 M0 基线 diff=0 | 无报错 |
| 逐专精逐拍（兜底 TOC） | 20 专精 / 360 拍 diff=0 | 27 / 486 diff=0 | 30 / 540 diff=0 | 34 / 612 diff=0 |
| 逐专精逐拍（本端 flavor TOC） | diff=0（且与兜底一致） | diff=0 | diff=0 | diff=0 |
| 表现层加载冒烟 `tools/ui_smoke.lua` | 15 / 0 | 15 / 0 | 15 / 0 | 15 / 0 |
| 包内复跑（解压后同口径） | 全部通过 | 全部通过 | 全部通过 | 全部通过 |

（逐拍合计 111 专精 × 18 拍 = **1998 条**，对 M3 交接基线 diff=0。）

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
| TOC 内 .lua | 43 | 50 | 53 | 57 | 134 |
| 兼容冒烟 | 55 / 0 | 68 / 0 | 72 / 0 | 74 / 0 | — |
| 逐专精逐拍（对 M3 基线） | 20 专精 / 360 拍 diff=0 | 27 / 486 diff=0 | 30 / 540 diff=0 | 34 / 612 diff=0 | 111 专精 / 1998 拍 diff=0 |
| UI 加载冒烟（`ui_smoke`） | 363 / 0 | 362 / 0 | 362 / 0 | 362 / 0 | 362 / 0 |
| 预置存档回归（`HGD_SEED_SV=1`） | 366 / 0 | 365 / 0 | 365 / 0 | 365 / 0 | 365 / 0 |
| 实机（M6 四端） | 待 QA 签字 | 待 QA 签字 | 待 QA 签字 | 待 QA 签字 | — |

- 安装包口径：**5005 文件**（5003 运行文件 + 根级合规物 `LICENSE`、`THIRD_PARTY_NOTICES.md`），
  五 TOC 版本 5.0.0，音频 4851 个 / 7.31 MB；`docs/ tools/ contracts/ .git/ *.ps1 *.json` 一律不进包。
- 合规物是 readiness 补丁新增的白名单项（此前只留在仓库与发布页，M5-R4 遗留项），按文件名精确放行。
- 兜底 TOC 仍是四端全量，因此"flavor 识别失败"只损失体积、不损失功能（回退口径见 §1 末条）。
