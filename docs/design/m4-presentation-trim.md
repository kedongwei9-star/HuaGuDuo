# M4 表现层精简（目录归位 · API 收敛 · 装饰/死代码盘点）

> 里程碑：M4（方案 §11）。范围只含**表现层与目录**，不碰 APL 数据口径、推荐逻辑与版本号。
> 本文记录：做了什么、依据是什么、哪些**故意没做**、以及凭什么说没伤到立体浮雕 / HUD / 跑马灯。

---

## 1. 边界与判定口径

已确认边界（用户原话）与方案原文冲突处，一律**以用户边界为准**：

| 方案原文要求 | 用户边界 | M4 处置 |
| --- | --- | --- |
| §9.1 删除独立 HUD（`HGD_HudModules.lua`） | 保留 HUD | **不删**，只归位到 `UI/HudModules.lua` |
| §9.1 删除发光（`HGD_Glow.lua` + 整个 `Libs/`） | 保留发光与 Libs（"Libs/ 无确证无用则保留"） | **不删**，只归位到 `UI/Glow.lua` |
| §9.1 删除 13 个 TGA，只留 1 个 logo | 保留立体浮雕风格 | **保留 12 个**在用素材，只删 1 个确证无引用的弃用素材 |
| §3 彻底原生极简、面板改原生控件 | 保留立体浮雕与 HUD，只砍冗余装饰 | **不重写面板**，只做"确证无引用"的删除 |
| §5 目录 `Core/APL/UI/Data/Media` | 同 | **执行**（本次主体） |
| 版本号 | 留 M5 | 未改（TOC 仍是 `4.9.0`） |

判定"可删"的三条硬标准（缺一不删）：

1. **零引用**：全仓词法引用计数 ≤1（仅声明本身），或用 luaparse AST 确认无调用点；
2. **无绘制点**：贴图在生产路径里没有 `SetTexture` / `Media.Texture` 取用；
3. **可回滚**：单独一个提交，`git revert <sha>` 即可原样恢复。

拿不准的一律保留并写进 §7。

---

## 2. 目录归位（提交 `c09e523`）

只改路径，**全局名与加载相对顺序逐行不变**（`HuaGuDuo.Engine` / `.Executor` / `.BossLibrary` 等都没有跟着改）。
仓库 `.gitattributes` 是 `* -text`（入库字节 = 磁盘字节），`UI/UI.lua` 原本是 CRLF，改动时已原样保留，
否则整文件 5000+ 行的行尾变化会把真实改动（86 行）淹掉。

| 原路径 | 新路径 | 说明 |
| --- | --- | --- |
| `Engine.lua` | `Core/Engine.lua` | 引擎 |
| `AuraQuery.lua` | `Core/AuraQuery.lua` | 光环索引 |
| `Executor.lua` | `Core/Executor.lua` | 求值/施放 |
| `HGD_BossLibrary.lua` | `Data/BossLibrary.lua` | 纯数据，去 `HGD_` 前缀 |
| `HGD_Mechanism.lua` | `Data/Mechanism.lua` | 纯数据 |
| `HGD_BurstPolicy.lua` | `Data/BurstPolicy.lua` | 纯数据 |
| `UI.lua` | `UI/UI.lua` | 主面板 |
| `HGD_HudModules.lua` | `UI/HudModules.lua` | HUD 宿主（保留，见 §7.1） |
| `HGD_Glow.lua` | `UI/Glow.lua` | 发光封装（保留，见 §7.1） |
| `*.tga`（13 个） | `Media/*.tga` | 贴图 |

连带同步（漏一处就会真机报错或工具假绿）：

- `HuaGuDuo.toc`：全部路径改写，`Core/Compat.lua` 仍第一个加载、`APL/*` 仍在 `Executor` 之前；
- `Core/Compat.lua`：`Media.Root` 加一级 → `...\HuaGuDuo\Media\`；
- `HuaGuDuo.toc` 的 `## IconTexture` 指向 `Media\HuaGuDuo.tga`；
- `tools/apl_ticks.lua`、`tools/core_ticks.lua`（统一版走 `Core/`，基线仍读 m0 的根目录平铺布局）、
  `tools/check_flavor_discipline.js`（`CORE_ZERO_FILES` 与 TOC 正则）、`tools/compat_smoke.lua`（贴图路径断言）。

---

## 3. 直调原生 API 收敛（提交 `80da48b`）

口径：`core-zero` 只要求核心层清零，但方案 §7.2 要求"版本差异只写在 Compat"，所以表现层与数据层也一并收口。

| 位置 | 处数 | 原调用 | 改后 |
| --- | --- | --- | --- |
| `UI/UI.lua` | 19 直调 + 2 处 `pcall` 包装 | `UnitCastingInfo` / `UnitChannelInfo` / `GetSpellInfo` / `GetSpellTexture` / `GetSpellCooldown` | `Compat.CastInfo` / `Compat.ChannelInfo` / `Compat.SpellName` / `Compat.SpellTexture` / `Compat.SpellInfo` / `Compat.SpellCooldown` |
| `Data/BossLibrary.lua` | 1 | `UnitCastingInfo` 第 9 位取 `castingSpellID` | `Compat.CastInfo` 第 2 位（已归一） |
| `Data/Mechanism.lua` | 1 直调 + 2 处 `pcall` | `UnitCastingInfo` / `UnitChannelInfo`（第 8/9 位差异）、`GetSpellInfo` | 同上 + `Compat.SpellName` |
| `Data/BurstPolicy.lua` | 3 | `UnitBuff`（多布局硬猜）、`UnitCastingInfo`、`UnitChannelInfo` | `Compat.AuraScan`（元组归一）、`Compat.CastInfo` / `Compat.ChannelInfo` |

纪律工具读数（`tools/check_flavor_discipline.js`）：

| 指标 | M3 末 | M4 末 |
| --- | --- | --- |
| 违规 | 0 | 0 |
| `--core-zero` | 通过 | 通过 |
| 其余 UI/HGD_* 直调 | 30 | **6** |

剩下 6 处的去向（**故意不动**，见 §7.4）：`APL/APL_Importer.lua` 1 处（导入沙箱解码边界，已登记例外）、
`APL/HGD_APLUtil.lua` 5 处（熊猫人治疗公共层，属 M3 的 APL 范围）。

行为不变的关键：只换**取数入口**，不改阈值/优先级/返回值消费方式；冷却圈仍是"只画 GCD、不画技能自身 CD"
（`UI/UI.lua` 的 `if remG > 0 and remG <= 2 then c1, c2 = gs, gd`，技能自身 CD 只用于 `dimmedCD` 暗化判断）。

---

## 4. 冗余装饰盘点（13 张素材 + 逐项结论）

| 素材 | 尺寸 | 体积 | 生产路径引用 | 结论 |
| --- | --- | --- | --- | --- |
| `HGD_Stone.tga` | 512×512 | 1.0 MB | 设置窗底纹 `cPanelBg:SetTexture` | 保留（浮雕底） |
| `HGD_WinFrame.tga` | 256×256 | 256 KB | 设置窗九宫格 `makeNineSlice(cfg, ...)` | 保留（浮雕窗框） |
| `HGD_HudFrame.tga` | 128×128 | 64 KB | HUD 主面板九宫格 `makeNineSlice(panel, ...)` | 保留（浮雕 HUD 框） |
| `HGD_Header.tga` | 512×64 | 128 KB | 设置窗标题饰纹 | 保留（浮雕题头） |
| `HGD_Socket.tga` | 128×128 | 64 KB | 技能图标银质镶嵌底座 | 保留（立体感核心） |
| `HGD_Owl.tga` | 128×128 | 64 KB | 设置窗徽记 | 保留（品牌徽记） |
| `HGD_Seal.tga` | 128×128 | 64 KB | 设置窗印章饰纹 | 保留（品牌徽记） |
| `HGD_Btn.tga` | 128×32 | 16 KB | 按钮底 | 保留 |
| `HGD_Tab.tga` | 128×32 | 16 KB | 页签底 | 保留 |
| `HGD_Check.tga` | 32×32 | 4 KB | 复选框勾 | 保留（交互必需） |
| `HGD_Thumb.tga` | 32×32 | 4 KB | 滑杆滑块 | 保留（交互必需） |
| `HuaGuDuo.tga` | 64×64 | 16 KB | TOC `IconTexture` + 插件列表 logo | 保留 |
| **`HGD_Panel.tga`** | 256×512 | **512 KB** | **无任何引用**（仅登记在 `Compat.Media.Files`） | **删除** |

逐项依据：

- 12 张在用素材都逐常量核对过绘制点（不是"登记了就算用了"）：`TEX_*` → `SetTexture` / `makeNineSlice` 实参 → 具体帧。
- `HGD_Panel`：`UI/UI.lua:1575` 注释写明"原 HGD_Panel 整张拉伸会导致边框粗细随窗口高度变形，且烘死的暖棕底色与冷银皮肤冲突，已弃用"；
  全仓无 `Media.Texture("HGD_Panel")`、无 `SetTexture` 指向它。它是 13 张里**唯一**满足"零引用 + 无绘制点"的素材。
- 没有字节级重复文件（13 张 md5 全不相同；`HGD_Owl/Seal/Socket/HudFrame` 同为 65554 字节但内容各异），
  所以"重复资源"这一类实际不存在——原以为的重复只是同分辨率。

### 4.1 已确认要留的"看着像装饰其实是功能"的项

| 项 | 为什么不能当装饰删 |
| --- | --- |
| 图标银底座 + 1.5px 描边 + 蚀刻九宫格（三层叠在图标外） | 这是"立体浮雕"本体，用户明确保留 |
| 四边资源条（左血/右能量/下施法/上符文或连击） | 契约 `contracts/ui_api.md` §4.4 定义的现行"跑马灯"，是关键信息显示 |
| 三套皮肤（默认/暗夜/金辉） | 【2026-12-29 已下架】用户决定只保留默认外观：皮肤预设/applySkin/skinWidgets 与设置页皮肤行全部删除，旧存档 skin/skinCustom 清理；此处保留为历史结论 |
| 模式切换钮（嵌在上边框） | 交互入口，删了等于砍功能 |
| HUD/Glow 两个模块文件本身 | 用户边界明确保留（详见 §7.1）。**[2026-12-30 更新]** Glow 经用户总览复核后删除；HudModules 已于 5.0.1 P0-03 删除 |

### 4.2 UI 约束核对（本阶段必须不被破坏）

| 约束 | 现状 | 证据 |
| --- | --- | --- |
| 跑马灯（四边资源条）完整环绕图标 | 左/右/下三条贴图标三边成 L 形闭环，上条（符文/连击）仅在 DK/盗贼/德鲁伊出现 | `UI/UI.lua` `layoutResBars`：`hpTrack` 贴 `icon LEFT`、`pwTrack` 贴 `icon RIGHT`、`castTrack` 贴 `panel BOTTOMLEFT` 且宽度=图标宽+条厚、`topTrack` 贴 `icon TOPLEFT` |
| 未点亮状态完全隐藏 | 填充/高光按比例高度，高光 `SetShown(fillH > 0)`；施法条 idle 时填充/高光/文字全 `Hide` | `updateResBars`：`hpHigh/pwHigh:SetShown(...>0)`、`castFill/castHigh/castText:Hide()` |
| 冷却圈只显示 GCD 节奏 | 只取探针 61304 且剩余 ≤2s 才画；技能自身 CD 只参与暗化 | `UI/UI.lua`："推荐永远是此刻可施放的技能…冷却圈不画技能CD, 只画GCD" 注释 + `remG <= 2` 分支 |
| 不新增失败点击 / 无效点击 | M4 未新增任何可点控件；`cooldown:EnableMouse(false)`；主面板点击仍走既有安全按钮载荷 | 本次 diff 内无 `SetScript("OnClick"` 新增 |

两处**如实记录、未擅自改**的细节（要不要动属视觉取舍，按规矩等用户确认）：

1. 下边施法条的**凹槽（track）**在未施法时仍可见（只有填充/高光/文字隐藏）——它是蚀刻边框的一部分，不是"点亮"元素；
2. 符文/连击**未点亮的槽位**以 0.2–0.35 透明度显示（提示"还有几个槽"），不是完全不可见。

---

## 5. 死代码清单（提交 `207c59e`）

方法：`luaparse` AST 逐文件收集 `local` / 局部函数声明点，再对全仓做词法引用计数，只处理"声明后零引用"的项。
APL 数据文件**排除在外**（不得改 APL 数据口径；它们的 `WAParam` / `burstDb` 等是数据契约的一部分）。

| 位置 | 标识 | 判定 | 处置 |
| --- | --- | --- | --- |
| `UI/UI.lua` | `mouseBindMap` | 全仓词频 1（仅声明）；绑定实际走 `applyBind` 的 `combos` 分支 | 删除 |
| `UI/UI.lua` | `healY0` | 全仓词频 1；治疗块只用 `healCbs`/`healNone` | 删除 |
| `UI/UI.lua` | `buildExcludeNames()` | 0 调用点；其产物 `exNames` 已被 2026-11 的"不再排除爆发/治疗辅助页已有独立开关的技能"改造取代（见 `rebuildCastList` ①/② 注释） | 删函数本体，`AUX_NAME_KEYS`/`isAuxSkillName` 保留 |
| `UI/UI.lua` | `isRawID()` | 0 调用点 | 删除 |
| `UI/UI.lua` | 诊断 dump 里的 `source` 变量 | 多返回值解包后从未使用 | 去掉该变量名 |

清理后同一分析器在 `UI/UI.lua`、`UI/HudModules.lua`、`UI/Glow.lua`、`Data/*.lua` 上 `UNUSED_TOTAL=0`。

**一次真实的自我纠错**：第一版删除把 `AUX_NAME_KEYS` 表一起带走了（它在被删函数上方），
UI 加载冒烟立刻在 `/hgd`（打开设置面板）上报 `attempt to index a nil value` —— 说明这套离线冒烟确实能挡住
"删多了"这类错误。已恢复该表并复跑全绿。

---

## 6. 精简批次（最小可回滚）

| 批次 | 提交 | 内容 | 回滚 |
| --- | --- | --- | --- |
| T1 | `207c59e` | UI 5 处零引用死代码 | `git revert 207c59e` |
| T2 | `7653c62` | 删 `Media/HGD_Panel.tga`（512 KB）+ 注销 `Compat.Media.Files` 条目 | `git revert 7653c62` |

两批互不依赖，也可单独 revert；两批合起来的净变化 = −512 KB 素材 + −30 行代码，视觉与推荐零变化。

---

## 7. 保留清单与理由（"拿不准就保留"）

### 7.1 HUD 宿主与发光封装（整模块保留）

静态事实：`UI/HudModules.lua` 的 `HudModules.Register` 与 `HuaGuDuo.Glow` 目前**全仓 0 调用点**
（`grep` 无任何 `HudModules.` / `Glow.` 引用），也就是说：

- 现在的"横排 HUD"其实完全由 `UI/UI.lua` 直接绘制（九宫格边框 + 图标 + 四边资源条 + 冷却圈 + 技能名 + 模式钮），
  `HudModules` 只是一个空注册表 + 0.08s 调度壳；
- 发光封装在 2026-11 的"移除就绪呼吸灯"后已无调用方，`Libs/LibCustomGlow-1.0` 只被它引用。
  **[2026-12-30 更新]** 总览复核确证 `UI/Glow.lua` 与 `Libs/LibCustomGlow-1.0` 全树零调用，已在 `fix/overview-5.0.0` 删除（5 个 TOC 同步摘除，`THIRD_PARTY_NOTICES.md` 同步撤下），本节保留为历史结论。

**为什么还是保留**：用户边界明确写了保留 HUD 与发光，且方案把它列为 M4 删除项——这正是"边界冲突不执行"的那一类。
它们不影响任何功能（零调用 = 零运行成本，除加载一次 9 KB 脚本）。是否在 M5/M6 用一个独立决策砍掉，留给用户拍板，
M4 只如实记录事实。

### 7.2 其它保留项

| 项 | 理由 |
| --- | --- |
| `applySkin` 的 `custom` 分支（`db.skinCustom`） | 【2026-12-29 已删除】随主题/皮肤整体下架；旧存档 `skinCustom` 在 applyDefaults 中清空，配色回落到唯一默认外观（用户已确认不再需要皮肤） |
| `edges` 空表 + `db.showBorder` | 四边框贴图早已移除，`edges` 恒空、`borderCb` 恒 `nil`（两处 `if borderCb then` 都是空转）；但 `showBorder` 仍在旧存档导入白名单里，删键会动到配置兼容 |
| `Executor.lua` 的 `HuaGuDuo.APLEditor` 分支 | 本仓没有该模块（属其它分支/未来 APL 编辑器），但分支已有 `nil` 守卫；删了会挡住 M5 接编辑器 |
| `Core/APLEnv.lua` 的 `SetAPLEnvAudit` / `APLEnvAudit` | 仓内 0 引用，但是 M3 设计文档里登记的对外审计接口 |
| 12 张在用贴图 | 见 §4 |

### 7.3 没有做的事

- 没有改 APL 数据、没有改推荐逻辑、没有改 `Executor.lua` 顶部 1–5 条禁区、没有改版本号；
- 没有重写面板控件（方案 §3 的"原生极简"与用户边界冲突）；
- 没有动 `Libs/`。

### 7.4 留待后续

| 项 | 处数 | 建议 |
| --- | --- | --- |
| `APL/HGD_APLUtil.lua` 直调 `UnitCastingInfo/UnitChannelInfo` | 5 | 属熊猫人治疗公共层，按 M3 文档 §9 R4 "单专精单次改造 + 四端逐拍对拍"推进 |
| `APL/APL_Importer.lua` 直调 `GetSpellCooldown` | 1 | 导入沙箱的解码边界，已在纪律工具登记为例外 |
| 符文/连击未点亮槽位的可见度、施法条凹槽常显 | 2 | 视觉取舍，等用户确认后单独改 |

---

## 8. 验证数据

| 门禁 | 结果 |
| --- | --- |
| Lua 语法（真 Lua 5.1 编译，剥 BOM） | 134 文件 / **0 失败**（`Core/Executor.lua` 带 BOM，客户端会跳，已单列） |
| flavor 层级纪律 | 违规 **0**；`--core-zero` 通过；其余 UI/HGD 直调 30 → **6** |
| 兼容冒烟四档 | 泰坦 72 / 熊猫人 74 / 远征 68 / 经典旧世 55，全 0 失败 |
| 核心层逐拍（对 M0 基线） | 泰坦 6 拍 diff **0**；另三档"全部节拍无报错" |
| 逐专精逐拍（主门） | 30+34+27+20 = **111 专精 / 1998 条，diff 全 0**，0 报错 |
| 四套数据同端同时加载 | 四端 0 加载错误，且与"只加载本端那一套"逐字节一致 |
| UI 加载冒烟（新增） | 按 TOC 加载 129 个文件 0 报错；事件 ×4 + 命令 ×5 全过；**15 通过 / 0 失败** |
| Node 静态 API 检查 | 跳过（缺 `docs/qa/api_factbase/api_facts.json`，`DEVELOPMENT.md` §6.2；事实库不入库、不伪造） |
| 实机 | 未做（留 M6） |

复跑命令见 `DEVELOPMENT.md` §6.3–§6.5。

---

## 9. 风险

| ID | 风险 | 影响 | 处置 |
| --- | --- | --- | --- |
| M4-R1 | 目录归位移库后四端实机未验证 | 客户端找不到文件 / 贴图发白 | TOC 相对顺序逐行核对 + `Media.Root` 同步 + M6 四端必须实机确认贴图与面板 |
| M4-R2 | UI 读取改走 `Compat.SpellName` 后，`GetSpellInfo` 的**多返回值**语义变了（缓存版只保证 name/icon/castTime/range/id） | 若某处依赖第 7 位之后的字段会取到 nil | 本次改的点只消费 name/icon/id/GCD，已逐点核过；`Compat.SpellInfo` 的返回顺序与旧全局一致 |
| M4-R3 | `BurstPolicy` 光环改走 `Compat.AuraScan`（归一化元组） | 泰坦 rank 布局下若归一判错，饰品触发判定会偏 | 逐拍门禁覆盖了带饰品的节拍（diff=0）；另有 M6 实机爆发验证 |
| M4-R4 | 删 `HGD_Panel.tga` 后若某路径仍在用 | 贴图发白 | 全仓 0 引用（含 `Media.Texture`）；`Media.Has` 变 false 时 `Media.Texture` 会回退 `WHITE8X8` 纯色，不会报错 |
| M4-R5 | 离线 UI 冒烟是宽容 mock | 挡不住布局错位 | 只作"会被真机报错"的防线；视觉仍以 M6 实机为准 |
