# HuaGuDuo 统一单包重构方案（一份代码 · 一个安装包 · 极简功能 · 双层体验）

> 本文件是**架构重构工程方案**，只定方案与计划，不含代码改动、不提交代码；评审通过后再按第 11 节分阶段实施。
> 目标：把当前四个客户端、四份代码、四个分支，收敛为**一套源码、一个安装包、四端通用**；砍掉一切装饰性冗余，专注「下一个该按什么」的核心功能；默认傻瓜开箱即用，同时给高端玩家保留完整自定义能力。

---

## 1. 背景与问题

现状（2026-12-29 核实）：

| 客户端目录 | 版本 | Interface | 当前分支 | 文件数 | APL | TGA |
| --- | --- | --- | --- | --- | --- | --- |
| `_classic_era_` | 1.15.9 | 11509 | `client/vanilla` | 30 | 21 | 1 |
| `_anniversary_` | 2.5.6 | 20506 | `client/tbc` | 57 | 29 | 13 |
| `_classic_titan_` | 3.80.2 | 38002 | `main` | 95 | 33 | 13 |
| `_classic_` | 5.5.4 | 50504 | `client/mop` | 66 | 36 | 13 |

痛点：
1. 同一插件维护四份不同代码，修一个 bug 要在多分支重复处理，极易漏改、回归。
2. 视觉资产重：13 个 TGA 约 **2.2MB**（Stone 1MB、Panel 512KB 等），玻璃拟态、HUD、发光等装饰占比高，与核心功能无关。
3. 发布要出四个包，用户也容易下错版本。
4. 傻瓜用户觉得选项多，高端玩家又需要深度自定义——当前没有清晰分层。

---

## 2. 可行性结论（已实证，技术上成立）

### 2.1 单包多端靠「多 TOC + 运行时适配」，本机已有成熟实证

- 本机所装 **163UI_Info、DBM、LibRangeCheck** 均在同一个插件目录内放置多套 flavor TOC，同一套 Lua 被四个客户端分别加载，客户端按自身版本自动挑选对应 TOC。
- 163UI 的 `*-Wrath.toc` 显式列出 `30403,30404,30405,38000`，**官方就是用 Wrath flavor 覆盖泰坦 38000 系**；其 TOC 支持**逗号并列多个 Interface**。
- 权威资料（CurseForge Multi-TOC、Wowpedia、Blizzard 官方论坛）确认：Multi-TOC 是暴雪自 TBC 后内置的标准能力；`WOW_PROJECT_ID` 可在运行时判断 flavor。

### 2.2 关键边界（来自 Blizzard 官方说明）

- 逗号多 Interface 只解决「过期提示」，**代码本身不兼容仍会报错**——因此差异必须由统一兼容层在运行时吸收，不能只靠 TOC 号。
- 现代后缀命名规范用**下划线**（`_Vanilla/_TBC/_Wrath/_Mists`），与本机 DBM 一致；连字符为旧写法，同样能识别。

### 2.3 结论

**一个安装包通吃四端完全可行**，标准做法 = 同一套文件 + 多个 flavor TOC + 一个运行时兼容层 + 数据驱动并按客户端裁剪的 APL。

---

## 3. 默认决策（用户暂未选择，先按其原话取最贴合假设，待确认）

| 决策点 | 采用假设 | 依据 |
| --- | --- | --- |
| 视觉精简程度 | **彻底原生极简**：删全部皮肤/HUD/发光，仅留 1 个 logo，面板用暴雪原生控件 | 「尽可能摒弃一切花里胡哨的冗余，专注功能」 |
| 功能提示 | **保留**冷却/爆发、资源溢出/斩杀等功能性提示；**砍掉**独立 HUD、按钮发光等纯装饰 | 区分「功能」与「装饰」 |
| 自定义空间 | **完整保留**：APL 编辑器、导入导出、全部开关、多键位；但默认折叠、开箱即用 | 「傻瓜式操作 + 高端玩家自定义」 |

> 以上若与你的预期不符，确认后我按实际调整，不影响整体架构。

---

## 4. 目标架构总览

一套代码分五层，层间只通过全局表 `HuaGuDuo.*` 通信，单一职责、可独立替换（契合工厂化流水线）：

```
┌──────────────────────────────────────────────┐
│ 表现层 UI   原生控件面板(傻瓜区 + 高级折叠区) + APL编辑器 │
├──────────────────────────────────────────────┤
│ 执行层 Executor  安全按钮/序列推进/键位（只消费结果）      │
├──────────────────────────────────────────────┤
│ 引擎层 Engine + AuraQuery  状态机/事件/主循环/光环查询     │
├──────────────────────────────────────────────┤
│ 兼容层 Compat  flavor检测 + 统一内部API + 能力降级（最优先加载）│
├──────────────────────────────────────────────┤
│ 数据层 APL_* + Boss/Burst/Mechanism + ID映射（纯数据）      │
└──────────────────────────────────────────────┘
        多 TOC：HuaGuDuo.toc + _Vanilla/_TBC/_Wrath/_Mists
```

铁律不变：**只推荐、不代打**——不模拟点击、不自动施法、不自动选目标/移动（BOARD R4 红线）。

---

## 5. 目标目录结构（发布包内）

文件间靠 `HuaGuDuo.*` 全局表通信、不依赖路径，移动文件只影响 TOC 引用，故可在重构中一次性归类：

```text
HuaGuDuo/
├── HuaGuDuo.toc                 # 兜底 TOC（无对应 flavor 时加载）
├── HuaGuDuo_Vanilla.toc         # 11509
├── HuaGuDuo_TBC.toc             # 20506
├── HuaGuDuo_Mists.toc           # 50504
├── HuaGuDuo_Wrath.toc           # 38002
├── Core/
│   ├── Compat.lua               # 统一兼容层（合并 HGD_Expansion/VFCompat/HuaGuDuoIDCheck）
│   ├── Engine.lua
│   ├── AuraQuery.lua            # 四端统一走此，vanilla 由 Compat 兜底
│   └── Executor.lua
├── Data/
│   ├── BossLibrary.lua          # HGD_BossLibrary
│   ├── BurstPolicy.lua          # HGD_BurstPolicy
│   ├── Mechanism.lua           # HGD_Mechanism
│   └── SpellIDMap.lua          # 跨端法术/物品 ID 映射（仅在名称无法覆盖时）
├── APL/
│   ├── APL_Loader.lua
│   ├── APL_Importer.lua
│   ├── APL_ImportDecode.lua
│   ├── APL_RetPaladin.lua … APL_WindwalkerMonk.lua   # 全部专精（含武僧三系）
├── UI/
│   ├── UI.lua                   # 极简原生面板
│   └── APL_Editor.lua           # 高级 APL 编辑器（原 HGD_APLEditor）
└── Media/
    └── HuaGuDuo.tga             # 仅 1 个 logo（约 16KB）
```

工程资产 `docs/ tools/ contracts/ CHANGELOG.md` 保留在仓库但**不进发布包**（白名单打包，见第 9 节）。

---

## 6. 多 TOC 设计

### 6.1 flavor 映射（WOW_PROJECT_ID 取值需逐端实测确认）

| flavor | 后缀 TOC | Interface | WOW_PROJECT_ID（源码常量） |
| --- | --- | --- | --- |
| 经典旧世 | `HuaGuDuo_Vanilla.toc` | 11509 | 2（WOW_PROJECT_CLASSIC） |
| 燃烧远征 | `HuaGuDuo_TBC.toc` | 20506 | 5（BURNING_CRUSADE_CLASSIC） |
| 巫妖王/泰坦 | `HuaGuDuo_Wrath.toc` | 38002 | 11（WRATH_CLASSIC） |
| 熊猫人 | `HuaGuDuo_Mists.toc` | 50504 | 19（MISTS_CLASSIC） |

### 6.2 设计要点

1. 每个 flavor TOC 头部声明本端 Interface，**正文引用同一套核心文件清单**；仅当某端确实需要不同文件时才在该 TOC 区分。
2. 不存在的职业/专精（如 TBC 无 DK、vanilla 无武僧）不删文件，由 `APL_Loader` 在运行时按 flavor 跳过注册——文件加载期只定义、不调用，避免引用缺失 API。
3. 兜底 `HuaGuDuo.toc` 采用逗号多 Interface（`11509,20506,38002,50504`），保证任何漏网环境也不提示过期。
4. 所有 TOC 的 `## Version` 写同一个纯点分数字；新增/移动文件必须同步全部 TOC，加载顺序统一。
5. 备选（暂不依赖）：Aurora 已验证的单 TOC + `AllowLoadGameType` 行级指令更简洁，但属较新客户端能力，待四端实测支持后再评估切换。

---

## 7. 兼容层 Compat 设计（本方案的工程核心）

把现有 `HGD_Expansion.lua`（MoP/TBC）、`VFCompat.lua`、`HuaGuDuoIDCheck.lua` 收敛为一个 `Core/Compat.lua`，**TOC 中第一个加载**。

### 7.1 职责

1. **flavor 检测**：优先 `WOW_PROJECT_ID`，缺失时用 `GetBuildInfo()` 解析兜底，输出 `HGD.flavor` 与能力位。
2. **统一内部 API 表**：业务代码只调 `HGD.C.*`，不直接调客户端 API。屏蔽差异：
   - 光环：`UnitAura` 与 `C_UnitAuras.*` 差异（含来源限定、层数 applications 语义）；
   - 冷却：`C_Spell.GetSpellCooldown` / `GetSpellCooldown(ID)` / `GetSpellCooldown(名)` 三路读取（已验证）；
   - 法术/物品信息、天赋页、专精、施法信息、距离档位等。
3. **能力检测与降级**：某 API 缺失时给安全降级（如发光缺失→不高亮、查询缺失→默认放行），用 `pcall` 隔离，绝不硬报错。
4. **面板背景统一**：老客户端无 `BackdropTemplate`，由 Compat 提供 `HGD.MakeBackdrop(frame)`——优先 `Mixin(BackdropTemplateMixin)`，最稳妥用 `CreateTexture` 手动拼底/边框，避免 `SetBackdrop` nil 报错。

### 7.2 纪律

- 版本差异**只允许写在 Compat**，禁止散落到业务文件（对齐 PROCESS `Compat` 模块约束）。
- 任何纳入的 API 先在 `D:\wow-ui-source-titan` 源码核实存在与签名，禁止凭记忆；新客户端（如未来 Forever）需先备对应源码再扩展。

---

## 8. APL 统一与运行时裁剪

1. **全部专精 APL 入包**（含 MoP 武僧三系、守护德），命名与结构对齐 `contracts/apl_schema.md`。
2. **名称绑定优先**（已验证铁律）：spell 行 payload 绑技能名字符串、客户端自行解析最高 rank，item 行才绑数字；跨端重编号差异优先靠名称吸收，残余 ID 差异进 `SpellIDMap`。
3. **Loader 按 flavor 注册**：启动时根据 `HGD.flavor` 只挂载该客户端真实存在的职业/专精；切换专精/角色时重新装载，残留按既有 `_specSwitching` 机制清理。
4. 纯数据文件（Boss/Burst/Mechanism）保持无逻辑；首领库按客户端可用 BOSS 子集生效。
5. 治疗/坦克/宠物/读条等已验证范式（同拍快照、断鞭、宠物攻击并入、读条状态机等）原样保留，重构只改「调用入口」（改走 `HGD.C`），不改判定逻辑。

---

## 9. 精简清单（量化）

### 9.1 砍掉（装饰/冗余）

| 对象 | 现状 | 处置 |
| --- | --- | --- |
| 皮肤 TGA | 13 个 / 约 2.2MB | 仅留 1 个 logo（约 16KB），其余删除 |
| 独立 HUD | `HGD_HudModules.lua` | 删除 |
| 发光特效 | `HGD_Glow.lua` + 整个 `Libs/`（LibCustomGlow、LibStub） | 删除（核心不依赖 LibStub，已核实） |
| 玻璃/拟态皮肤逻辑 | UI 内染色/九宫格/特效 | 移除，面板改原生控件 |
| 多份兼容垫片 | Expansion/VFCompat/IDCheck | 合并进单一 Compat |
| 多分支/多发布包 | 4 分支、4 个 zip | 收敛为 1 主线、1 个安装包 |

### 9.2 保留（功能本体）

- 主推荐图标 + 技能名显示；冷却/爆发、资源溢出/斩杀的**功能性**提示（文字/原生图标，无特效）；
- 全职业全专精 APL、Boss 库、爆发策略、机制判定；
- 键位绑定（含多键位）、导入导出、APL 编辑器、功能开关；
- 单一 SavedVariables 与配置迁移。

### 9.3 精简前后预期

| 指标 | 前 | 后（目标） |
| --- | --- | --- |
| 发布包数量 | 4 | **1** |
| 活跃代码分支 | 4 | **1**（client/* 转历史归档） |
| TGA 数量 / 体积 | 13 / ≈2.2MB | **1 / ≈16KB** |
| 第三方库 | LibStub + LibCustomGlow | **0**（发光移除后） |
| 兼容入口 | 3 处分散 | **1 个 Compat** |

---

## 10. 双层体验设计（傻瓜 + 高端）

### 10.1 傻瓜层（默认，零配置可用）

- 进游戏 `/reload` 即工作：内置合理默认值，主面板只显示一个推荐图标，无需打开设置。
- 面板默认只露最少必要项：**启用/暂停、键位绑定、模式（单体/AOE 自动）**，其余全部收起。
- 复杂能力默认关闭或自动（如 AOE 自动判定、爆发/斩杀提示默认开、特效类默认无）。

### 10.2 高级层（折叠，按需展开）

- 一个「高级设置」折叠区，内含：APL 编辑器（手动改循环）、导入/导出字符串、逐技能开关、第二/三键位、求值下限、距离/显示微调等。
- 高级项不干扰默认界面；改动即时生效并可一键「恢复默认」。
- 导入导出与 APL  schema 保持兼容，外部方案继续可用。

### 10.3 配置迁移

- 单一 `HuaGuDuoDB`，新增 `schemaVersion`；启动时按版本**单向、幂等**迁移，**老配置只补不改**，pcall 包裹不阻断加载。
- 四端共用结构、按 flavor 分节点存放，避免互相覆盖。
- 发布前用各端**旧真实存档**升级验证，确认键位、开关、APL 选择不丢。

---

## 11. 分阶段落地计划（里程碑 + 验证门 + 回滚点）

每个里程碑结束都必须过验证门：`luac -p` 全量 0 错误、`node tools/api_static_check.js` 通过、`run_all_checks.py` 退出码 0，并打可回滚 tag。

| 里程碑 | 内容 | 验证门 | 回滚点 |
| --- | --- | --- | --- |
| **M0 基线冻结** | 四分支现状各打备份 tag，建 `refactor/unified` 分支，归档旧 zip | 工作区干净、清单核对 | 保留全部旧 tag/zip |
| **M1 Compat 层** | 新建 `Core/Compat.lua`：flavor 检测、统一 API、背景/降级；离线桩验证四 flavor | 离线桩四端通过、0 错误 | tag `pre-m1` |
| **M2 引擎统一** | Engine/AuraQuery/Executor 收敛一套，调用改走 `HGD.C`，vanilla 并入 AuraQuery | 静态检查 + 离线桩 | tag `pre-m2` |
| **M3 APL 统一** | 全 APL 归类入 `APL/`，名称绑定、ID 映射、Loader 按 flavor 裁剪 | 逐专精离线序列比对一致 | tag `pre-m3` |
| **M4 极简表现层** | 原生控件重写面板（傻瓜区+高级折叠）、接入 APL 编辑器、砍 TGA/HUD/Glow/Libs | 静态检查 + 面板控件核对 | tag `pre-m4` |
| **M5 多 TOC + 打包** | 4 flavor TOC + 兜底，白名单单包打包脚本，输出清单/MD5 | 包内无 docs/tools/contracts，结构正确 | tag `pre-m5` |
| **M6 四端实机冒烟** | 每端加载、切专精、木桩/战斗、旧存档迁移、功能提示逐项验证 | 四端 Lua 错误 0、迁移无丢失 | 稳定发布 tag |

实施纪律：
1. 一次只推进一个 M，验证不过不进入下一阶段；问题在分支内修复，不夹带。
2. 所有代码改动处继续带时间戳注释；契约/文档与代码同步更新。
3. M6 必须四端**逐端实机**，离线全绿不能替代实机（老客户端存在模拟器盲区，已有教训）。

---

## 12. 风险登记

| ID | 风险 | 影响 | 应对 |
| --- | --- | --- | --- |
| U-01 | 老客户端 flavor TOC / WOW_PROJECT_ID 差异 | TOC 未被选中或判断错 | 163UI/DBM 已实证 + GetBuildInfo 兜底 + M6 逐端实测 |
| U-02 | 跨端法术 ID/重编号 | 技能放不出 | 名称绑定优先 + ID 映射 + 实机复核 |
| U-03 | 大重构回归（治疗/读条/宠物） | 推荐错误 | 分阶段、离线桩逐拍比对、只改入口不改判定、可回滚 |
| U-04 | 老客户端无 Backdrop/模板 | 面板透明/报错 | Compat 统一背景，CreateTexture 兜底 |
| U-05 | 无远端、单点存储 | 资产丢失 | M0 离线备份，尽快落地远端/定期备份 |
| U-06 | 单人巴士因子 | 中断停更 | 文档/知识库/流程可复原，里程碑留痕 |
| U-07 | LICENSE 未补 | 分发合规 | 发布前补 LICENSE，未补不再分发 |
| U-08 | 高级功能折叠后入口过深 | 高端玩家找不到 | 高级区固定入口、保留命令直达（`/hgd` 子命令） |

---

## 13. 待你确认的事项

1. 第 3 节三条默认决策（**原生极简 / 留功能提示砍装饰 / 完整自定义折叠**）是否照此执行？
2. 目录是否按第 5 节**归类到 Core/APL/UI/Data/Media**（结构更清晰），还是保持根目录扁平（改动更小）？
3. 发布节奏：M0–M6 是连续推进，还是先做到 M3（核心统一）给你验证一轮再继续？
4. 旧 `client/*` 分支确认转为只读历史归档、不再活跃维护？

确认后我即从 M0 开始执行，并在每个里程碑给你可验证的产物与回滚点。
