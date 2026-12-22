<p align="center">
  <img src="docs/assets/icon.png" width="256" alt="花咕朵 HuaGuDuo 插件图标">
  <br>
  <sub>上图是花咕朵 HuaGuDuo 的插件图标（金环猫头鹰 + 莲花纹样）</sub>
</p>

# 花咕朵输出助手 HuaGuDuo · 多版本自适应版 v2.0

一键输出 / 技能循环助手（Hekili 风格）。同一套 Lua 核心按客户端 `WOW_PROJECT_ID` 运行时分支，覆盖三个怀旧服客户端的**全部 DPS 输出专精**。

## 一、版本与接口号

| 客户端 | TOC Interface | WOW_PROJECT_ID | 安装目录 | DPS 专精数 |
|---|---|---|---|---|
| 熊猫人之谜怀旧服（5.5.4） | 50504 | 115 | `_classic_\Interface\AddOns\HuaGuDuo` | 23 |
| 燃烧的远征怀旧服（2.5.6） | 20506 | 5 | `_anniversary_\Interface\AddOns\HuaGuDuo` | 20 |
| 经典旧世怀旧服（1.15.9） | 11509 | 2 | `_classic_era_\Interface\AddOns\HuaGuDuo` | 20 |

- 每个客户端独立一份完整插件目录（核心六文件 + 对应版本 APL 集合 + TOC），互不干扰。
- 核心文件：`Engine.lua / VFCompat.lua / APL_Loader.lua / Executor.lua / UI.lua / HuaGuDuoIDCheck.lua`，三版本字节一致，内部按 `WOW_PROJECT_ID` 分支（分支点 15 处，见 `Core\COMPAT-REPORT.md`）。
- 专精识别：`C_SpecializationInfo` 优先 → 技能名匹配 → `IsSpellKnown` 关键技能 → 天赋树兜底（经典客户端旧天赋 API 仅 CVar 开启时存在）。

## 二、循环数据来源

- **熊猫人**：开源社区 Hekili 的 MoP fork（Smufrik/Hekili）正版 APL（38 个 .simc + 36 职业包），法术 ID 以其职业包定义为准。
- **TBC**：wowsims/tbc 模拟器 rotation 与法术定义（Go 文件 `SpellID` 字段）；惩戒骑另有 himea-saito/hekili-tbc 正版 Hekili fork 交叉。
- **经典60**：Hekili 从未支持香草60；以 wowsims/classic(SoD) 法术定义（剔除符文技能）+ NGA 经典60公认循环自建。
- 中文技能名与循环标注按 NGA 各职业区公认循环。

## 三、安装方法

把对应版本目录**整个**复制到对应客户端的 `Interface\AddOns\HuaGuDuo`（zip 根目录必须是 HuaGuDuo 文件夹，解压即用）：

```powershell
# 熊猫人（首次需新建 Interface\AddOns 链）
Copy-Item -Recurse -Force MoP "<WoW 安装目录>\_classic_\Interface\AddOns\HuaGuDuo"
# TBC
Copy-Item -Recurse -Force TBC "<WoW 安装目录>\_anniversary_\Interface\AddOns\HuaGuDuo"
# 经典60
Copy-Item -Recurse -Force Era "<WoW 安装目录>\_classic_era_\Interface\AddOns\HuaGuDuo"
```

进游戏后 `/reload`，插件自动按客户端版本加载对应专精识别与循环。

## 四、使用说明

- `/hgd` 主命令；`/hgd diag` 查看当前专精诊断；`/lyid` 法术 ID 遍历核验（IDCheck）。
- 爆发宏：APL 内建 9000001 占位，Executor 用 SecureActionButtonTemplate + Messenger 池注入，含 `(种族特长)` 动态行（种族爆发自动按种族拼装，施放前剥离标记还原真实技能名）。
- 爆发开关：UI「爆发」面板逐专精勾选（config.autoBurst）；决策开关见「决策」面板。
- 自动攻击：每个 APL 内置 6603 `/startattack` 兜底。

## 五、已知边界（诚实声明）

1. **待核法术 ID 清单**：部分 proc/buff/天赋 ID 在数据源间有冲突或未收录，已按研究数据取主值并在文件注释标注；完整清单见各 APL 文件内「待核」注释与 `VERIFY-REPORT.md`（安装版自带）。进游戏可用 `/lyid` 复核。
2. **经典60 GetHaste**：源码无法证实存在性，引擎已存在性判断兜底（读不到按 1.5s GCD）。
3. **API 核实状态**：工具链 api_validator 结果 confirmed=33 / deprecated=1（UI 的 `SetBackdrop`，已按知识库方案 Mixin BackdropTemplateMixin + pcall 保护）/ needs_verify=7（GetHaste、IsEncounterInProgress、C_Item 等，均有存在性判断兜底）。
4. **治疗辅助**：本版覆盖全部 DPS 专精；治疗专精的辅助施放需各 APL `registerHealSpell` 登记（未实现，属后续扩展），治疗专精下不加载 DPS 循环。
5. **经典60 无 DPS 爆发药水**：`BURST_POTION_BY_PROJECT[ERA]` 为空表；TBC=毁灭药水；MoP 法系=碧玉蛇药水，近战敏捷药水待核。

## 六、EULA 合规

- 插件侧**零联网**、只读 API、仅 UI 展示。
- 不自动操作角色：所有施放走 `SecureActionButtonTemplate` 安全信道（防 taint）；APL 内禁止 `CastSpellByName/UseAction/RunMacroText`。
- 经典怀旧客户端施放信道已按跨版本机制适配；战斗中不创建/销毁帧。

## 七、质检记录（guguagent 工具链 run_all_checks.py）

| 版本 | validate_toc | audit_lua | api_validator | eula_scan |
|---|---|---|---|---|
| MoP 50504 | 通过 | 0 错误 | 通过 | critical=0 |
| TBC 20506 | 通过 | 0 错误 | 通过 | critical=0 |
| Era 11509 | 通过 | 0 错误 | 通过 | critical=0 |

全部 Lua 文件 `luac -p` 通过；UTF-8 无 BOM。
