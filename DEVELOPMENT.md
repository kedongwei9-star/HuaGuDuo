# 开发指南（DEVELOPMENT）

本文件只讲**怎么在本机把它跑起来、怎么改、怎么自查**。提交规矩见 [PROCESS.md](PROCESS.md)，接口约束见 [contracts/](contracts/)，贡献流程见 [CONTRIBUTING.md](CONTRIBUTING.md)。

> 第一件要认清的事：`main` 是**泰坦客户端（Interface 38002）**的源码，不是"通用版"。四个客户端的文件集合互不相同，详见 [PROCESS.md 第 0 节](PROCESS.md)。

## 1. 环境

| 需要 | 版本 / 位置 | 用来做什么 | 是否必需 |
| --- | --- | --- | --- |
| 泰坦怀旧客户端 | Interface 38002 | 唯一能真实验证施法与专精识别的地方 | **必需** |
| Windows PowerShell | 5.1+ | `sync.ps1` 导出到客户端目录 | 必需（同步时） |
| git | 2.x | 分支、`git archive` 导出 | 必需 |
| `luac` | Lua 5.1 或 5.4 | `luac -p` 语法检查（见 §6） | 建议 |
| Node.js | 18+ | `tools/*.js` 静态 API 检查 | 可选 |

不需要构建、不需要打包、没有依赖安装步骤：Lua 由客户端直接加载。

## 2. 拿到代码并跑起来

```powershell
git clone https://github.com/kedongwei9-star/HuaGuDuo.git
# 把整个目录放进客户端的 Interface\AddOns\HuaGuDuo
```

客户端目录**不写进仓库**。首次同步前先复制配置模板并填写本机各客户端根目录（该文件已被 `.gitignore` 忽略）：

```powershell
Copy-Item sync.config.example.ps1 sync.config.ps1   # 填 $ClientDirs 里的四个根目录
.\sync.ps1 -List                                    # 看四个目标与分支对应关系
.\sync.ps1 -Target titan                            # 仅预览差异（不加 -Apply 绝不写文件）
```

进游戏后自检：

```text
/reload          重新加载全部 Lua 与 SavedVariables
/hgd 或 /ly      打开配置面板
/hgd diag        专精识别诊断（职业、专精、循环是否已挂载）
/hgd status      实时状态（castRemain / castLock / dedup / gcdBase）
/hgd test        查看当前 APL 装载状态
/hgd help        全部诊断命令
```

`/hgd diag` 打出「职业=? 专精=? 循环已挂载」三行都对，才算环境通了。

## 3. 目录与模块职责（main）

> [2026-12-29 M4 目录归位] 发布包内的代码已按方案 §5 分层：`Core/`（兼容层与引擎）、`Data/`（纯数据）、
> `APL/`（循环数据，按客户端分池）、`UI/`（表现层）、`Media/`（贴图）。**只改了路径与文件名，
> 全局名（`HuaGuDuo.Engine` 等）和加载相对顺序完全不变**；下文表格已同步新路径。

| 路径 | 职责 | 什么时候要动 |
| --- | --- | --- |
| `HuaGuDuo*.toc` | Interface 号、版本号、**加载顺序**（兜底 1 个 + flavor 4 个） | 新增任何 `.lua` 都要加进 5 个 TOC 的对应段；顺序不许随意调整，改完跑 `tools/check_toc.py` |
| `Core/Compat.lua` | 跨端兼容层：flavor 检测、统一 API、能力降级、面板材质档 | 只有客户端 API 差异才写这里，禁止散落到业务文件 |
| `Core/APLEnv.lua` | APL 运行环境：按 flavor 的注册池 + 缺失 API 桥接（不写 `_G`） | APL 数据要用到某端缺失的全局时 |
| `Core/Engine.lua` | 冷却/光环/资源/目标读取，帧内缓存（`beginFrame` / `invalidate` / `getCacheEpoch`） | 要新增"读客户端状态"的能力时；不写职业逻辑 |
| `Core/AuraQuery.lua` | 光环与单位快照查询、索引缓存 | 光环查询方式要改时（业务文件不直接调 `UnitAura`） |
| `Data/BossLibrary.lua` | 首领战时间轴与阶段数据 | 纯数据表，补首领时 |
| `Data/Mechanism.lua` | 机制判定（可打断、需躲避等） | 机制规则调整 |
| `Data/BurstPolicy.lua` | 爆发判定策略与冷却时间线 | 爆发阈值调整 |
| `APL/<flavor>/APL_<Class><Spec>.lua` | **一个专精一个文件**：循环优先级与条件 | 绝大多数"技能推荐不对"的修复都在这里，见 §5 |
| `APL/APL_Loader.lua` | 专精识别（天赋页点数 + 特征技能指纹）、APL 挂载、爆发/决策项注册表 | 新增专精、新增爆发项或决策开关 |
| `APL/APL_Importer.lua` / `APL/APL_ImportDecode.lua` | 外部 APL 导入：解码 + 沙箱执行 | 导入格式变更（须同步 `contracts/apl_schema.md`） |
| `Core/Executor.lua` | 求值、推荐快照、安全按钮载荷、施放配对 | **顶部 1–5 条禁区不得改动**，见 §5.6 |
| `Core/HudData.lua` | HUD 只读数据层：场景快照（战斗/目标/队伍/单多/移动/危险）+ 推荐快照 + 能力探测 | 只读消费，不写 Engine/Executor、不施法；新增场景量先确认客户端可可靠获取 |
| `UI/HudManager.lua` | HUD 统一调度层：模块注册、P0–P3 排序/限额、密度、场景显隐、临时提示生命周期、性能账本（`/hgd hudstats`） | 新 HUD 元素按模块注册，不自行创建常驻 frame |
| `UI/UI.lua` | 主面板、决策/爆发勾选、斜杠命令与诊断输出 | 只做展示与开关，不写职业判断 |
| `Media/*.tga` | 九宫格窗框 / 蚀刻边框 / 徽记 / logo | 换皮肤素材；新增素材要同时登记 `Compat.Media.Files` |
| `Libs/LibStub` | 内嵌第三方库（APL 导入解码的可选 LibDeflate/LibSerialize 桥） | **只读**，升级整份替换并在 PR 说明版本 |
| `contracts/*.md` | 引擎/UI/APL/遥测接口契约 | 改接口先改契约再改代码 |
| `tools/*.js`、`tools/*.lua` | API 事实库构建与静态检查 | 工具自身能力的改动 |
| `sync.ps1`、`sync.config.example.ps1` | 分支 → 客户端目录导出 | 一般不需要动 |

核心链路（一次推荐的产生过程）：

```text
客户端事件 → Engine.invalidate / 置脏
          → Executor.updateRecommend(节流)
              ├─ Engine.beginFrame()       帧内缓存世代 +1
              ├─ APL.Callback()            返回法术 ID（或负数虚拟 ID = 宏行）
              ├─ Engine.canUse / pickFallback
              └─ 写推荐快照 lastSpellID / lastIcon / lastMacro / lastItemSlot
          → UI/HUD 读快照 → 玩家点击 → CLEU 回填 → 下一拍
```

## 4. APL 文件实际长什么样

契约（`contracts/apl_schema.md`）描述的是目标格式，**现行代码是命令式**，照抄契约会写不出能跑的循环。实际形态：

```lua
-- 1) 文件头取 Engine，重入保护
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_ArmsWarrior then return HuaGuDuo.APL_ArmsWarrior end

-- 2) 本专精决策开关：键会被 UI 自动生成勾选框
local config = { AutoBladestorm=true, autoBomb=true, SmartAOE=true }

-- 3) 法术 ID 表
local S = { MortalStrike = 47450, Execute = 47471, Attack = 6603, ... }

-- 4) ActionList：位置数组 { id, kind, name/宏体, icon }
--    宏行用负数虚拟 ID，避免和真实法术 ID 冲突
local ActionList = {
  { S_HS.MortalStrike, "macro", "/cast [stance:2/3] !战斗姿态\n/cast 致死打击\n/cast !英勇打击", GetSpellTexture("致死打击") },
  ...
}

-- 5) Callback：按优先级顺序 return 一个 ID，返回 nil/0 表示不推荐
local function APLCallback_ArmsWarrior()
  if cd(S.MortalStrike) <= win and rage >= 30 then return S.MortalStrike end
  ...
  return S.Attack            -- 平砍兜底必须是最后一行
end

-- 6) 文件尾部：注册对象 + 注册到 APLs 表（key 必须与注册位置一致）
HuaGuDuo.APL_ArmsWarrior = { enabled=true, ActionList=ActionList, Callback=APLCallback_ArmsWarrior,
  Name="武器战士", config=config, key="WARRIOR:ARMS" }
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.ARMS = HuaGuDuo.APL_ArmsWarrior
```

要点：

- 优先级 = Callback 里的 `if` 顺序，**先命中先返回**，没有声明式 condition 字符串。
- 宏行（换姿态、绑定英勇打击/顺劈斩）用负数虚拟 ID：`-100000 - 真实ID` 表示英勇打击宏组，`-200000 - 真实ID` 表示顺劈斩宏组；Callback 返回虚拟 ID 就是在推荐那一行宏。
- 每个文件末尾必须有平砍兜底（`6603` / `/startattack`）。
- 决定"推荐哪个技能"的判断写在 Callback 里，`ActionList` 只负责点击时真正按出去的东西。

## 5. 改一个技能推荐，要动哪些文件

按你要改的东西对号入座，**一次只做一件事**。

### 5.1 只调某个专精的循环顺序 / 加一个技能

只改 `APL_<Class><Spec>.lua` 一个文件：

1. 新技能加进文件头部的 `S` 表（ID 必须与客户端实际一致）。
2. 若要点击施放：在 `ActionList` 加一行（`spell` 或 `macro`）。
3. 在 `Callback` 里按优先级插入 `if ... then return S.技能 end`，位置就是优先级。
4. 不要动文件尾部的注册块（`key` 与 `HuaGuDuo.APLs[CLASS][SPEC]` 必须对得上）。

### 5.2 新增一个条件（"有某 buff 才放"）

优先用文件内已有的取法：多数 APL 文件顶部自带 `HGD_GetUnitBuff` / `HGD_GetUnitDebuff` / `HGD_cdOf` 的本地包装，沿用即可；需要跨专精通用的读法时用 `Engine.getBuff(unit, id, filter)` / `Engine.getDebuff`。**不要在 APL 里直接调 `UnitAura`**，否则绕过 `Engine.beginFrame()` 的帧内缓存。

### 5.3 新增一个决策开关（面板上多一个勾选框）

1. 在 `APL_<Class><Spec>.lua` 的 `config` 表加键（默认值）。
2. 在 `APL_Loader.lua` 的 `HuaGuDuo.DecisionMap` 加一行 `键 = { "中文显示名", 默认值 }`，否则 UI 上会直接显示英文键名。

### 5.4 新增一个爆发项

在 `APL_Loader.lua` 的 `HuaGuDuo.BurstDefs["CLASS:SPEC"]` 里追加 `{ "config键", "中文名" }`。空表 `{}` 表示该专精没有爆发项（当前有 6 个专精是空表）。

### 5.5 新增一个专精（最难，建议先开 issue 讨论）

需要同时改四处，缺一处就会加载失败或永远识别不到：

1. 在对应端的目录新建 `APL/<titan|mop|tbc|vanilla>/APL_<Class><Spec>.lua`（照 §4 的骨架），
   **文件头两行必须是注释 + `setfenv(1, HuaGuDuo.APLEnv.<SET>)`**（SET 与目录一致：
   titan→TITAN、mop→MOP、tbc→TBC、vanilla→VANILLA），否则缺旧全局的客户端会加载报错。
2. 5 个 TOC：`HuaGuDuo.toc`（兜底，全量池）+ 对应 flavor 的 `HuaGuDuo_<Flavor>.toc`，
   都要在 `APL\APL_Loader.lua` **之前**加一行；其余三个 flavor TOC 不动（`tools/check_toc.py` 会校验）。
3. `APL/APL_Loader.lua`：`SPEC_MAP`（中文专精名 → 大写 token）、`SPEC_SPELLS`（专精独占特征技能 ID）、
   `SPEC_IDX_ORDER`（天赋页顺序）三张表都要补；若该专精只在某一端存在，再在 `SPEC_AVAIL`
   的对应 flavor 里放开（否则会被裁剪掉）。
4. `SPEC_OWNERS.md`：加一行并写明主文件路径。

改完跑 `tools/apl_ticks.lua`（§6.4）确认 0 报错，并确认 `@REG` 里出现新专精。

### 5.6 改施放、目标、冷却判定

改 `Executor.lua` / `Engine.lua` 之前，先读 [contracts/engine_api.md §7](contracts/engine_api.md) 与 `Executor.lua` 顶部 1–5 条禁区注释。那 5 条是 taint 与"亮着按不出"问题的根因记录，**任何重构、性能优化、AI 自动改写都不得触碰**。

## 6. 本地自查（不启动游戏的部分）

### 6.1 Lua 语法检查

```powershell
Get-ChildItem -Recurse -Filter *.lua |
  Where-Object { $_.FullName -notmatch '\\Libs\\' } |
  ForEach-Object { luac -p $_.FullName; if ($LASTEXITCODE -ne 0) { "FAIL $($_.Name)" } }
```

- 2026-12-22 实测：main 分支 0 失败（Lua 5.4.6）。
- 注意：`luac 5.4` 会接受 Lua 5.1 没有的语法（`goto`、位运算、`//`），**通过 ≠ 客户端能跑**，最终以客户端加载为准。

### 6.2 API 静态检查（可选，需先建事实库）

```powershell
node tools/build_api_factbase.js --client-dir "<WoW 安装目录>\_classic_titan_"
node tools/api_static_check.js
```

- 事实库产物在 `docs/qa/api_factbase/`，**不入库**（见 `.gitignore`）。
- 缺 `api_facts.json` 时脚本输出 `N/A-未构建` 并**以退出码 3 结束**（不是 0，也不打印 findings/通过）；
  `tools/gates.sh` 第 8 组把 3 记为「显式 N/A」，在 `SUMMARY.txt` 单独计数。
  这是唯一允许的"没跑"表达方式 —— 不要用 shell 的 `if` 静默跳过，更不要入库空/假 JSON。
- 事实库依赖本机 `~/.wowdoc` 下的 `wow-ui-source` 镜像；没有镜像就保持 N/A-未构建，不要伪造事实库。
- 接入入口：`node tools/api_static_check.js --facts <已建好的 api_facts.json>`。

### 6.2.1 设置键改动守则（2026-12-30 起）

- 新增/删除设置键只改 `UI/UI.lua` 的 `SETTINGS.keys` 注册表：`kind / def / group / page / ctl / dep` 一次登记，
  "恢复默认 / `/hgd export` / `/hgd import` / `migrateConfig` / 控件映射"全部由它派生，**不得再手抄第二份清单**。
- `reset` 键集必须与 `export` 键集一致（`hideAutoAttack` 属按专精表的额外重置项，单独登记）。
- 新增控件时在 `buildConfig` 末尾把真控件回填进 `UI.ctl`，否则 `UI.settingsAudit().missingCtl` 会在离线冒烟里报错。
- 只在部分客户端有意义的键，必须登记 `flavors`（TITAN/MOP/TBC/VANILLA，缺省=全端）与可选的 `caps`
  （见 `SETTINGS.caps`）；五页面板与经典面板统一经 `SETTINGS.applicable(e)` 置灰并显示「本端不适用：原因」。
  **门控只改呈现**：不写存档、不改支持端的默认值与运行期行为。
- `caps` 的 `test()` 必须判**当前 flavor** 自己的能力（例如 `Dispel` 取 `Compat.DispelMatrix()[Compat.Flavor]`），
  不能判"整张表非空"——那样只要任一端有表就恒真，经典旧世永远不会置灰（A04 P2 已修，见 ui_smoke §13.8 负向）。
- 改完跑 `tools/ui_smoke.lua` §11（注册表/页号/控件/死资产）与 §13（flavor 门控）、
  `tools/check_audio_removed.py`（音频残留 + 负向对照）。

### 6.3 兼容层与核心层离线门禁（M2 起）

```bash
# 1) 层级纪律 + 直调原生 API 清单（14 个跨版本敏感 API 计数）
node tools/check_flavor_discipline.js            # warning 级：打印计数与冻结基线对拍
node tools/check_flavor_discipline.js --core-zero  # 核心层尚未清零时判失败，M2 收口用

# 2) 兼容层冒烟：四端桩各跑一遍
COMPAT_PROFILE=titan   lua tools/compat_smoke.lua
COMPAT_PROFILE=mop     lua tools/compat_smoke.lua
COMPAT_PROFILE=tbc     lua tools/compat_smoke.lua
COMPAT_PROFILE=vanilla lua tools/compat_smoke.lua

# 3) 核心层逐拍对拍：统一版 vs M0 基线（泰坦桩 diff 必须为 0）
#    基线取自 m0 标签的根目录平铺布局；统一版读 Core/ 下的新路径
git show m0-baseline-main:Engine.lua     > /tmp/hgd-baseline/Engine.lua
git show m0-baseline-main:AuraQuery.lua  > /tmp/hgd-baseline/AuraQuery.lua
HGD_BASE=/tmp/hgd-baseline ENGINE_IMPL=baseline COMPAT_PROFILE=titan lua tools/core_ticks.lua > /tmp/base.txt
ENGINE_IMPL=unified COMPAT_PROFILE=titan lua tools/core_ticks.lua > /tmp/new.txt
diff <(tail -n +2 /tmp/base.txt) <(tail -n +2 /tmp/new.txt)   # 第 1 行 impl= 标记不计

# 另三档只验证"能加载 + 每拍无 ERR"（基线在这三档依赖旧全局，本就跑不起来）
ENGINE_IMPL=unified COMPAT_PROFILE=mop lua tools/core_ticks.lua
```

- 无 `lua` 二进制时可用任意 Lua 5.1/5.4 解释器执行；本机用 Python ctypes 调 `liblua5.4` 的脚本替代（等价于 `lua <脚本>`）。
- `core_ticks.lua` 的桩布局必须与真实客户端一致（泰坦的 `GetSpellInfo` 带 rank 位、光环为 retail 10 值元组），改桩等于改结论，改动须在 PR 说明里写清依据。

### 6.4 APL 逐专精逐拍对拍（M3 起）

改 APL 数据或 `Core/APLEnv.lua` 前后都必须跑这一项：它把某个 flavor 的一整套 APL
用同一串 18 拍（稳态/冷却/资源/多目标/斩杀/光环清空/移动/读条/引导/首领开战结束/
法术命中/换目标/进出战斗/冷却转好/目标死亡）逐专精调用 `APL.Callback`，比对推荐序列。

```bash
# 统一版（按端只跑自己那一套）
COMPAT_PROFILE=titan APL_DIR=APL/titan lua tools/apl_ticks.lua > /tmp/new-titan.txt

# 基线（改动前的 APL 数据目录；老布局没有 setfenv 头时用 APL_ENV 让桩代加）
COMPAT_PROFILE=titan APL_DIR=/tmp/apl-base/titan APL_ENV=TITAN APL_LOADER=0 \
  lua tools/apl_ticks.lua > /tmp/base-titan.txt

diff /tmp/base-titan.txt /tmp/new-titan.txt   # 必须为空
```

- 输出只有三类有效行：`@REG <专精>`（注册结果）、`@TICK <专精> <拍号> <推荐>`、
  `@ERR/@LOADFAIL`（有则退出码 1，等同失败）。
- `APL_ALL=1` 会把四套数据按 TOC 顺序全部加载，用来验证"单包装在某一端时，
  别的端的 APL 加载不会报错"，装载结果应与只加载本端那一套完全一致。
- 仓库内的目录按 `HuaGuDuo.toc` 枚举（顺带检查 TOC 是否漏登记）；仓库外的基线目录
  退回 `ls`，Windows 上对拍基线请用 `APL_FILES=APL_RetPaladin.lua,...` 显式给清单。
- `APL_ONLY=MAGE:FROST` 可只跑一个专精；`APL_DEBUG=1` 额外打印每个专精的 ActionList 行数。
- 桩里的 `GetSpellInfo` 取位、光环元组布局与 `core_ticks.lua` 同口径；改桩等于改结论。
- Lua 5.4 没有 `setfenv`，脚本内置了 `debug.setupvalue` 等价实现，仅为离线对拍服务。

### 6.5 表现层加载冒烟（M4 起）

改动 `UI/`、`Media/`、`Core/Compat.lua` 的材质档或 TOC 顺序后必跑：它按 TOC 的真实顺序
把整套插件（含 Libs 与全部 APL）加载一遍，再派发
`ADDON_LOADED` / `VARIABLES_LOADED` / `PLAYER_LOGIN` / `PLAYER_ENTERING_WORLD`
与 `/hgd` 的空参（打开设置面板，会构建全部页签）/`diag`/`status`/`test`/`cd`。

```bash
COMPAT_PROFILE=titan lua tools/ui_smoke.lua        # 桩模拟泰坦 38002（无 C_* 命名空间，最难档）
UI_SMOKE_VERBOSE=1 COMPAT_PROFILE=titan lua tools/ui_smoke.lua   # 逐文件打印加载结果

# [2026-12-29 M5] 逐 flavor TOC 冒烟：HGD_TOC 指定 TOC，COMPAT_PROFILE 必须是配对的那一端
COMPAT_PROFILE=titan   HGD_TOC=HuaGuDuo_Wrath.toc   lua tools/ui_smoke.lua
COMPAT_PROFILE=mop     HGD_TOC=HuaGuDuo_Mists.toc   lua tools/ui_smoke.lua
COMPAT_PROFILE=tbc     HGD_TOC=HuaGuDuo_TBC.toc     lua tools/ui_smoke.lua
COMPAT_PROFILE=vanilla HGD_TOC=HuaGuDuo_Vanilla.toc lua tools/ui_smoke.lua

# [2026-12-29 M6] 开关零复位回归：加载前预置一份"用户已把开关关掉"的存档（等价一次 /reload），
# 断言显式 false 不被默认值重置、废弃键（alpha / db.hud / skin / skinCustom）被清理、设置页不再出现已删元素文案
HGD_SEED_SV=1 COMPAT_PROFILE=titan lua tools/ui_smoke.lua

# [2026-12-29 HUD 增强] 同一套冒烟内含：角标五项菜单（外部点击/Esc 关闭）、3 槽 + hudSideScale、
# 整槽 alpha 渐变、角标悬停可见/战斗中 EnableMouse(false)、hideHud、
# 以及"无主题设置/无皮肤资源引用/无空菜单/无语音残留"负向断言
```

- 控件是宽容 mock（任何方法可调、取尺寸返回数值），所以它**只挡 nil 调用 / 字段错位 /
  兼容层签名不匹配**这类会真机报错的问题，挡不住"显示错位"这类纯视觉问题——那仍然只能靠 §7 实机。
- `GetTexture` 恒返回 nil，等价于"没装高清图标包"，`HuaGuDuo.hdIcon` 的高清映射自动关闭。
- `HGD_SEED_SV=1` 时脚本在加载前把 `HuaGuDuoDB` 预置成"开关全关 + 旧版残留键"的存档，
  与无预置的一轮合起来覆盖"缺省补默认值"和"显式 false 跨重载保持"两条路径。
- 缺全局时脚本会直接报 `attempt to call a nil value (global 'Xxx')`：要么是真 bug，要么是桩缺 API，
  两种情况都要在 PR 里写清楚是哪一种。

### 6.6 多 TOC 校验与白名单打包（M5 起）

```bash
python3 tools/check_toc.py                 # 5 个 TOC：编码/Interface/Version/加载清单一一对应/共享段一致
python3 tools/package.py --out dist        # 白名单打包 + 结构校验 + 逐文件哈希复算
python3 tools/package.py --verify dist/HuaGuDuo-5.0.0.zip   # 只复算已有安装包
python3 tools/check_audio_removed.py       # 音频播报下线：零音频、零播报模块、五页面板（含 --negative 负向对照）
```

- 主包**不分发任何音频**（本次重构起音频播报功能整体下线）：运行目录或包里出现任何音频后缀文件、
  语音索引表/播放器模块、或对已删播放器出口的引用，都判失败。
- 关键字扫描覆盖 `voice|tts|mp3|朗读|试听|音色` 与 `语音|播报|口播|音频`：运行期零容忍；
  文档/门禁实现只允许出现在 `tools/check_audio_removed.py` 的 `TOKEN_EXCEPTIONS` 登记过的文件里，
  新增命中即失败（登记失效也会失败）。包内由 `tools/package.py` 独立复算为 0。
  整包 zip 红线 12MB（当前约 1MB）；`tools/check_audio_removed.py --negative all` 用五条负向对照
  证明"加回去一定被抓"。

- 新增/移动/删除任何运行文件，**必须同时改 5 个 TOC**（兜底 `HuaGuDuo.toc` + 四个 flavor TOC），
  否则 `check_toc.py` 会报"漏登记/多余/共享段不一致"。
- 打包白名单只有 `HuaGuDuo*.toc` + `Core/ APL/ UI/ Data/ Media/ Libs/`；
  `docs/ tools/ contracts/ .git/ .github/ verification/` 与任何 `*.md/*.ps1/*.json` 出现在包里即判失败。
- 包名与 TOC 的 `## Version` 必须一致（当前 5.0.0），否则拒绝打包。

## 7. 木桩测试流程（必须实机）

静态检查只能挡语法和 API 用法，**改循环必须打木桩**。

1. 登录，`/hgd diag` 确认职业 / 专精 / "循环已挂载"。
2. 上木桩，正常输出 60 秒：
   - 图标随 GCD 变化，不长时间停在同一个技能；
   - 点击能正常施放，不出现 `Call failed`；
   - 聊天框没有 Lua 报错（有则先修错误再看循环）。
3. `/hgd status` 看 `castLock` / `dedup` 是否长时间非零（卡施放），`cbErrors` 是否增长（Callback 抛错）。
4. 切专精 / 切双天赋：`ACTIVE_TALENT_GROUP_CHANGED` 应自动重挂，`/hgd test` 确认新 APL 已生效。
5. `/reload` 一次，确认 SavedVariables（`HuaGuDuoDB`）里的决策开关、爆发勾选仍在。
6. 若改了 `Profiles` 相关结构：用旧存档升级一次，确认旧配置不丢。

记录格式（PR 里必须写）：**哪个客户端 + 哪个专精 + 什么操作 + 看到什么结果**。

## 8. PR 前不回归清单

- [ ] `luac -p` 全量通过
- [ ] 只改了声明的那一个模块（`git diff --stat` 自查）
- [ ] 没有临时 `print`、没有注释掉的死代码、没有本机绝对路径
- [ ] 四专精冻结未被触碰：`APL_FrostMage.lua`、`APL_BalanceDruid.lua`、`APL_RetPaladin.lua`、`APL_BMHunter.lua`（见 `contracts/apl_schema.md` §9）
- [ ] `Executor.lua` 顶部 1–5 条禁区未动
- [ ] 新增文件已写进 5 个 TOC，`python3 tools/check_toc.py` 通过
- [ ] 发版前 `python3 tools/package.py --out dist` 通过（白名单 + 哈希复算）
- [ ] 旧 `client/*` 分支已转只读归档，不再需要同步（2026-12-29 M5 起）
- [ ] 改成治疗 / 坦克专精时，`BurstDefs` 是否该同步
- [ ] 专精归属有变化时，`SPEC_OWNERS.md` 同步更新

## 9. 分支怎么用

| 分支 | 内容 | 改法 |
| --- | --- | --- |
| `main` | 泰坦 38002 源码（唯一合并目标） | 在这里开发 |
| `client/mop` | 熊猫人 5.5.4 快照 + 该端热修 | 只在单端热修时改 |
| `client/tbc` | 燃烧的远征 2.5.6 快照 + 热修 | 同上 |
| `client/vanilla` | 经典旧世 1.15.9 精简线 | 同上 |

想看别的客户端分支又不污染本目录，用独立工作区：

```powershell
git worktree add $env:TEMP\hgd-mop client/mop
git worktree remove $env:TEMP\hgd-mop --force
```

**不要**用 `main` 去覆盖 `client/*` 对应目录：四份代码的 TOC、核心文件、APL 集合都不同。
