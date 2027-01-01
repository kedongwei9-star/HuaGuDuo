# 专精认领表（SPEC_OWNERS）

一个专精一行：**谁负责这个专精的循环与法术 ID，改动该专精时找谁对**。

## 怎么认领

- 想认领某个专精：开一个 [APL 建议 issue](https://github.com/kedongwei9-star/HuaGuDuo/issues/new?template=apl_suggestion.yml)，标题写「认领：<职业> <专精>」，说明你在该专精上的实测经验（客户端 + 装等 + 已测场景）。
- 认领后你就是该专精的**复核人**：别人改这个 `APL_*.lua`，需要你实机打一轮木桩并回一句结论。
- 一个专精可以多人认领（表格里用 `、` 分隔）；原作者默认在全部专精上，可随时转交。
- 长期不响应（> 60 天且 issue 里 @ 不到）视为自动释放，改回原作者。

## 当前状态

| 状态 | 含义 |
| --- | --- |
| 已实现 | 文件在本仓库、已注册到 `HuaGuDuo.APLs[CLASS][SPEC]` |
| 已实现 · 冻结 | 同上，且属 `contracts/apl_schema.md` §9 的「四专精冻结」，改动需 RFC 双签 |
| 已实现 · 无爆发项 | 同上，且 `APL_Loader.lua` 的 `BurstDefs` 里该专精是空表（没有爆发技能项可选） |

> 「已实现」只表示代码与循环数据在库内并且注册成功，**不代表每个客户端都已逐专精实测**。法术 ID 复核进度见 [ROADMAP.md](ROADMAP.md)。
>
> [2026-12-29 M4 目录归位] 下表「主文件路径」列写的是**文件名**，实际位置按客户端分池：
> `APL/titan/<文件名>`（泰坦）、`APL/mop/<文件名>`（熊猫人）、`APL/tbc/`、`APL/vanilla/`。
> 同一专精在四端各有一份数据文件（M3 决定，禁止文本级合并），改动前先确认改的是哪一端。

## 表格（泰坦 30 个专精 + 熊猫人追加 4 个）

| 专精 | 当前状态 | 认领人 | 主文件路径 |
| --- | --- | --- | --- |
| 圣骑士 · 神圣 | 已实现 · 无爆发项 | @kedongwei9-star | `APL_HolyPaladin.lua` |
| 圣骑士 · 防护 | 已实现 | @kedongwei9-star | `APL_ProtPaladin.lua` |
| 圣骑士 · 惩戒 | 已实现 · 冻结 | @kedongwei9-star | `APL_RetPaladin.lua` |
| 战士 · 武器 | 已实现 | @kedongwei9-star | `APL_ArmsWarrior.lua` |
| 战士 · 狂怒 | 已实现 | @kedongwei9-star | `APL_FuryWarrior.lua` |
| 战士 · 防护 | 已实现 | @kedongwei9-star | `APL_ProtWarrior.lua` |
| 猎人 · 野兽控制 | 已实现 · 冻结 | @kedongwei9-star | `APL_BMHunter.lua` |
| 猎人 · 射击 | 已实现 | @kedongwei9-star | `APL_MarksmanHunter.lua` |
| 猎人 · 生存 | 已实现 | @kedongwei9-star | `APL_SurvivalHunter.lua` |
| 死亡骑士 · 鲜血 | 已实现 · 无爆发项 | @kedongwei9-star | `APL_BloodDK.lua` |
| 死亡骑士 · 冰霜 | 已实现 | @kedongwei9-star | `APL_FrostDK.lua` |
| 死亡骑士 · 邪恶 | 已实现 | @kedongwei9-star | `APL_UnholyDK.lua` |
| 萨满祭司 · 元素 | 已实现 | @kedongwei9-star | `APL_ElementalShaman.lua` |
| 萨满祭司 · 增强 | 已实现 | @kedongwei9-star | `APL_EnhancementShaman.lua` |
| 萨满祭司 · 恢复 | 已实现 · 无爆发项 | @kedongwei9-star | `APL_RestoShaman.lua` |
| 牧师 · 戒律 | 已实现 · 无爆发项 | @kedongwei9-star | `APL_DiscPriest.lua` |
| 牧师 · 神圣 | 已实现 · 无爆发项 | @kedongwei9-star | `APL_HolyPriest.lua` |
| 牧师 · 暗影 | 已实现 | @kedongwei9-star | `APL_ShadowPriest.lua` |
| 潜行者 · 刺杀 | 已实现 | @kedongwei9-star | `APL_MutilateRogue.lua` |
| 潜行者 · 战斗 | 已实现 | @kedongwei9-star | `APL_CombatRogue.lua` |
| 潜行者 · 敏锐 | 已实现 | @kedongwei9-star | `APL_SubRogue.lua` |
| 德鲁伊 · 平衡 | 已实现 · 冻结 | @kedongwei9-star | `APL_BalanceDruid.lua` |
| 德鲁伊 · 野性战斗 | 已实现 | @kedongwei9-star | `APL_FeralDruid.lua` |
| 德鲁伊 · 恢复 | 已实现 · 无爆发项 | @kedongwei9-star | `APL_RestoDruid.lua` |
| 术士 · 痛苦 | 已实现 | @kedongwei9-star | `APL_AfflictionWarlock.lua` |
| 术士 · 恶魔学识 | 已实现 | @kedongwei9-star | `APL_DemoWarlock.lua` |
| 术士 · 毁灭 | 已实现 | @kedongwei9-star | `APL_DestroWarlock.lua` |
| 法师 · 奥术 | 已实现 | @kedongwei9-star | `APL_ArcaneMage.lua` |
| 法师 · 火焰 | 已实现 | @kedongwei9-star | `APL_FireMage.lua` |
| 法师 · 冰霜 | 已实现 · 冻结 | @kedongwei9-star | `APL_FrostMage.lua` |
| 德鲁伊 · 守护 | 已实现（仅熊猫人） | @kedongwei9-star | `APL/mop/APL_GuardianDruid.lua` |
| 武僧 · 酒仙 | 已实现（仅熊猫人） | @kedongwei9-star | `APL/mop/APL_BrewmasterMonk.lua` |
| 武僧 · 踏风 | 已实现（仅熊猫人） | @kedongwei9-star | `APL/mop/APL_WindwalkerMonk.lua` |
| 武僧 · 织雾 | 已实现（仅熊猫人） | @kedongwei9-star | `APL/mop/APL_MistweaverMonk.lua` |

## 数量怎么来的

**泰坦 30 个**（本表上方 30 行，主文件在 `APL/titan/`），不是估算：

- `git ls-tree -r --name-only main` 里 `APL_*.lua` 共 33 个；
- 剔除 3 个非专精文件 `APL_Loader.lua`（装载器）、`APL_Importer.lua`（导入执行）、`APL_ImportDecode.lua`（导入解码），剩 **30**；
- 逐文件核对注册行 `HuaGuDuo.APLs.<CLASS>.<SPEC> = ...`，30 个文件各命中一行、无重复、无缺失（10 职业 × 3 专精）。
- 专精中文名取自 `APL_Loader.lua` 的 `SPEC_MAP`，冻结名单取自 `contracts/apl_schema.md` §9，无爆发项名单取自 `APL_Loader.lua` 的 `BurstDefs` 空表项。

> M3（2026-12-29）起四端 APL 已归入同一仓库：`APL/titan`（30）、`APL/mop`（34，含武僧三系与守护德）、
> `APL/tbc`（27，无 DK/武僧）、`APL/vanilla`（20，无 DK/武僧），由 `APL/APL_Loader.lua` 按 flavor 裁剪。
> 上表 30 行的文件名均在 `APL/titan/` 下；追加的 4 行只在熊猫人端注册。

## 本表维护规则

1. 新增/删除 `APL_*.lua` 必须同步改本表，并在 PR 自检清单里勾选。
2. 认领人变更只改「认领人」列，不动其它列。
3. 状态变化（例如补上了爆发项、解冻某专精）要同时更新 [ROADMAP.md](ROADMAP.md)。
