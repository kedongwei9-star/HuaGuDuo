# HuaGuDuo 5.0.0 · 非 HGD 命名/品牌/元数据 只读扫描与改名映射

> 只读扫描，未改动任何源码。配套可执行清单：[HGD-rename-map-5.0.0.csv](computer:///workspace/HuaGuDuo-4l2gdxax/HGD-rename-map-5.0.0.csv)（82 条，含分类/文件/行号/当前值/建议值/风险/动作/替换规则）。

## 0. 基线与方法

| 项 | 值 |
| --- | --- |
| 首选基线 | `/home/trae/huaguduo-m5-handoff/huaguduo-5.0.0-refs.bundle` |
| 基线提交 | **`ff58b0211c3aabd2fcdc9646c80738221ff08d12`**（`main` = `refactor/unified` = `ff58b02`，91 提交，tag `v5.0.0`） |
| 导出方式 | `git archive ff58b02` → 只读树 `/tmp/hgd-src`（**5061** 文件 / 29 MB） |
| 随包口径 | **5005** = 5003 运行文件 + `LICENSE` + `THIRD_PARTY_NOTICES.md`；`docs/ tools/ contracts/ .github/` 与 `*.md` 不进包（`tools/package.py` 白名单） |
| 工作区仓库 `main` | `56086c3` = **4.9.0 / 88 文件 / 平铺结构**（M4 归位前）→ **不是**本轮基线；与 bundle 无共同历史（`ff58b02` 对象不存在），故未使用 |

盘点：142 `*.lua` / 5 `*.toc` / 27 `*.md` / 12 `*.tga` / 4851 `*.mp3` / 5 `*.png` / 4 `*.yml` / 4 `*.py` / 3 `*.js` / 2 `*.ps1` / 2 `*.txt` / `LICENSE`。

检索面：外部项目名（Hekili / wowsims / NGA / TalentEmuX / WeakAuras / ElvUI / Masque / SimulationCraft …）、`LianYun`/`VF`/`HGD_Expansion`/`HuaGuDuoIDCheck`、URL 与邮箱、`Copyright`/`致谢`/`基于`/`来自`/`原版`/`移植`、`_G` 直写、`CreateFrame` 命名字段、`SLASH_*`、`SetBinding`/`Bindings.xml`、`GetCVar`/`SetCVar`、`Interface\…` 纹理音频字体路径、TOC 全部 `##` 元数据、`SavedVariables`。

---

## 1. 结论速览

| # | 问题 | 规模 | 是否随包 | 分类 | 优先级 |
| --- | --- | --- | --- | --- | --- |
| 1 | `LianYunDB` 旧插件存档变量残留 | 2 TOC + 1 代码分支 + 1 门禁脚本 + 6 文档行 | **是** | 必须改 | P0 |
| 2 | `/ly` 旧插件斜杠命令 | `UI/UI.lua:4836` + 2 处文档 | **是** | 必须改 | P0 |
| 3 | APL 方案显示名里的外部项目名 | **40 条**（tbc 20 / vanilla 20） | **是** | 必须改 | P0 |
| 4 | APL 文件头出处注释（Hekili / wowsims / NGA / TalentEmuX） | 48 个 APL 文件 | **是** | 待确认（授权归属） | P1 |
| 5 | `getSpellCDHubert` / `getItemCDHubert`（外部作者人名） | 2 个**死函数** | **是** | 必须改 | P1 |
| 6 | `HuaGuDuo.Shadow` 死命令 + 帮助行（模块未随包） | `UI/UI.lua:5142-5145,4862` | **是** | 必须改 | P1 |
| 7 | `/lyid`、`/lydiag` 旧诊断命令名（仅注释） | 2 处 | **是** | 必须改 | P2 |
| 8 | `VF_*` 内部局部常量（非导入契约部分） | 2 处定义 + 12 处引用 | **是** | 必须改 | P2 |
| 9 | 第三方高清图标包目录名（CleanIcons*/HDIcons/Aptech） | 10 条 | **是** | **必须保留** | — |
| 10 | 第三方库 / GPL / MIT 版权与致谢 | LibStub、LibCustomGlow+LICENSE、LICENSE、THIRD_PARTY_NOTICES | **是** | **必须保留** | — |
| 11 | TOC `Title/Notes/Author` 用中文品牌「花咕朵 / 大咕咕」 | 5 个 TOC + 169 行 UI 文案 | 是 | 待确认 | P2 |

**总体判断**：HGD 自有代码骨架已经很干净——全局命名空间只有 `HuaGuDuo.*` 与 17 个 `HGD_*` 全局，frame 名、纹理名、TOC 扩展字段全部带 HGD 特征。残留集中在**三条历史线**：旧插件（LianYun，含存档变量与 `/ly`）、**外部 APL 生态**（VF 格式 / WeakAuras 沙箱 / Hekili-wowsims-NGA 出处）、以及**未随包的 Shadow 模块**。

---

## 2. 命名面体检（正面结论，供验收对照）

| 面 | 现状 | 判定 |
| --- | --- | --- |
| 全局表 | 仅 `HuaGuDuo`（及 `_G.HuaGuDuoDB`）；`UI/Executor/Glow/HudManager/Voice/APLLoader` 均为 `local` | 合规 |
| 全局函数 | 17 个 `HGD_*` 全局：`HGD_GetUnitBuff`/`HGD_GetUnitDebuff` 与 14 个桥接（`Core/AuraQuery.lua:33-293`：`HGD_getSpellCD`/`HGD_getBuff`/`HGD_getRange` 等）+ `HGD_castOffMask`（`Core/Executor.lua:820,825`） | 合规 |
| frame 名 | `HuaGuDuoPanel`/`HuaGuDuoCooldown`/`HuaGuDuoCornerBadge`/`HuaGuDuoBadgeMenu(Catcher)`/`HuaGuDuoConfig`/`HGDAPLImportDialog`/`HuaGuDuoBridge` + 17 个 `HuaGuDuo_<Spec>_Manager` | 合规 |
| 事件 handler | 匿名 frame + `OnEvent` 闭包，无名 handler 字符串 | 合规 |
| SavedVariables | 主 `HuaGuDuoDB`；历史 `LianYunDB`（见 §7） | 1 处残留 |
| 斜杠命令 | `SLASH_HUAGUDUO1="/hgd"`、`SLASH_HUAGUDUO2="/ly"` | 1 处残留 |
| CVar | 只读 `SpellQueueWindow`（`UI/UI.lua:5607`、`Core/Engine.lua:215`、`Core/Compat.lua:561`、`APL/HGD_APLUtil.lua:17` 等）；**无 `SetCVar`**（仅 `tools/` 桩） | 合规 |
| 绑定/宏 | 无 `SetBinding` / `Bindings.xml`；宏文本为 APL 预生成 `/cast`、`/use` 行，无外部插件命令 | 合规 |
| 纹理 | `Media/`：`HGD_Btn/Check/Header/HudFrame/Owl/Seal/Socket/Stone/Tab/Thumb/WinFrame.tga` + `HuaGuDuo.tga` | 合规 |
| 代码内资源路径 | 自家 `Interface\AddOns\HuaGuDuo\…`、暴雪 `Interface\Icons\…` 与 `Interface\Buttons\…`、**10 条第三方图标包目录**（必留） | 见 K10 |
| 音频 | `Media/Voice/{female_calm,female_bright,male_calm}/{low,mid,high}/<hash>.mp3` 共 4851 | 合规（无品牌） |
| 字体 | **不随包**，全部用暴雪 `GameFontNormal*` | 合规 |
| TOC 元数据 | `Title/Notes/Notes-zhCN/Author/Version` 自家中文；`X-HGD-Flavor/APLPool/BaseToc` 自家前缀；`Dependencies` 无；`OptionalDeps` 仅 `LibCustomGlow-1.0`；`IconTexture` 指向自家 tga | 合规（品牌语言待确认） |
| 邮箱 | 全树 0 条 | 合规 |

---

## 3. 必须改（HGD 自有代码/配置/界面/发布物里的外部命名）

> 逐条（含 40 条 APL 显示名）见 CSV 编号 **M01–M21**。下表为要点摘录。

### 3.1 旧插件存档变量 `LianYunDB`

| 文件:行 | 当前值 | 为什么非 HGD | 建议 HGD 值 | 风险 | 动作 |
| --- | --- | --- | --- | --- | --- |
| `HuaGuDuo.toc:11` | `## SavedVariables: LianYunDB` | 旧插件（练云/LianYun）的存档变量名进了随包 TOC，玩家可见 | 删除该行（迁移窗口期内保留，见 §7） | 低（删早则迁移失效） | 改 |
| `HuaGuDuo_Vanilla.toc:8` | 同上 | 同上 | 删除（与上同步） | 低 | 改 |
| `HuaGuDuo.toc:12-13`、`HuaGuDuo_Vanilla.toc:9-11` | `# …LianYunDB(M0 基线…原样保留)…` | 注释把旧插件名写进发布物 | 改写为「历史遗留变量，勿改名」 | 极低 | 改 |
| `UI/UI.lua:5794` | `if _G.HuaGuDuoDB == loadTimeDB and type(LianYunDB)=="table" and next(LianYunDB)~=nil then` | 运行时唯一读旧全局处 | 显式 `_G.LianYunDB` + 常量 `LEGACY_SV_NAME`（语义不变，便于整体摘除） | **中**（改错丢迁移/误覆盖存档） | 改（按 §7 顺序） |
| `UI/UI.lua:5802` | `HuaGuDuoDB = deepCopy(LianYunDB)` | 同上 | `deepCopy(_G.LianYunDB)` | 中 | 改 |
| `UI/UI.lua:36,38,5793` | `--[…LianYunDB迁移原在文件加载期执行…]` | 随包注释写旧插件名 | 去掉旧名，保留时序说明 | 极低 | 改 |
| `tools/check_toc.py:46-53,142,336-339` | `LEGACY_SV = {'LianYunDB': {...}}` | 门禁把旧插件变量名固化为常量 | 随 §7 第 3 步整段删除 | 低 | 改 |
| `docs/design/m5-multitoc-packaging.md:89,99-101,108,111,113,115-116`；`docs/design/m1-compat-layer.md:252`；`docs/release/m6-release-notes.md:52` | 旧变量名叙述 | 文档（不进包） | 改称「历史变量」 | 极低 | 改 |

> **关键禁忌**：不要把 `LianYunDB` 全局替换成 `HuaGuDuoDB`——`type(HuaGuDuoDB)` 会让迁移条件恒假（或自我深拷贝），迁移直接报废。

### 3.2 旧插件斜杠命令 `/ly`

| 文件:行 | 当前值 | 为什么非 HGD | 建议 HGD 值 | 风险 | 动作 |
| --- | --- | --- | --- | --- | --- |
| `UI/UI.lua:4836` | `SLASH_HUAGUDUO2 = "/ly"` | 旧插件命令名进入帮助与用户肌肉记忆 | 删除（如要过渡：保留一版并在首次使用 print「/ly 已弃用，请用 /hgd」） | 低 | 改 |
| `README.md:41` | 命令表中 `/hgd`、`/ly` 两条并列 | 文档把旧命令列成官方命令 | 只保留 `/hgd` | 极低 | 改 |
| `DEVELOPMENT.md:38` | `/hgd 或 /ly      打开配置面板` | 同上 | `/hgd              打开配置面板` | 极低 | 改 |

### 3.3 APL 方案显示名（用户可见）含外部项目名 —— 40 条

- 现状：`APL/tbc/*.lua` 20 条（`Name = "wowsims/tbc …"`、`"wowsims/tbc + NGA …"`），`APL/vanilla/*.lua` 20 条（`"NGA经典60…"`、`"wowsims/classic(纯60) + NGA…"`）。
- 对照：`APL/titan/*.lua` 与 `APL/mop/*.lua` **已是纯中文专精名**（如 `Name = "战斗潜行者"`）→ 四端不一致，属清洗未覆盖。
- 可见位置：`Core/Executor.lua:3839`（`循环已切换 -> <apl.Name>`）、`/hgd test`、导入方案下拉的 builtin 项（`APL/APL_Importer.lua:24` `BUILTIN_NAME="花咕朵内置"`）。
- 建议：逐文件改为与 titan/mop 同款纯中文名（CSV M13-01…M14-20 已给出每条的替换目标）。可选加端标（如「痛苦术士（TBC）」）——**属用户未拍板的显示取舍，默认不加**。
- 风险：低。`Name` 只用于显示，不参与推荐/施法链路。

### 3.4 外部作者人名函数（且为死代码）

| 文件:行 | 当前值 | 为什么非 HGD | 建议 | 风险 | 动作 |
| --- | --- | --- | --- | --- | --- |
| `APL/titan/APL_BMHunter.lua:53` | `local function getSpellCDHubert(spellId)` | 沿用外部 APL 作者人名；全文件 **0 处调用** | 删除（或改名 `getSpellCDCompat`） | 低 | 删/改 |
| `APL/titan/APL_BMHunter.lua:71` | `local function getItemCDHubert(itemId)` | 同上 | 删除（或 `getItemCDCompat`） | 低 | 删/改 |
| `APL/APL_Importer.lua:240-241` | 注释引用了这两个人名函数 | 随包注释 | 改为「外部 APL 明文自带的 CD 口径垫片」 | 极低 | 改 |

### 3.5 未随包模块的死引用（Shadow / 旧诊断命令名）

| 文件:行 | 当前值 | 为什么非 HGD | 建议 | 风险 | 动作 |
| --- | --- | --- | --- | --- | --- |
| `UI/UI.lua:5142-5145` | `elseif msg:match("^shadow") then … HuaGuDuo.Shadow.cmd(...)` | `Shadow.lua` 未随 5.0.0 发布，命令恒打印「模块未加载」；功能本体是「与 WeakAuras 影子双跑」的外部集成残留 | 删除该分支（或恢复模块并更名 `HGD_Shadow.lua` 正式随包） | 低（当前恒不可用） | 删 |
| `UI/UI.lua:4862` | `print("…/hgd shadow start [WA区域名] 影子双跑…")` | 帮助文本承诺未随包功能并点名外部插件 | 删除该行 | 低 | 删 |
| `Core/Compat.lua:20` | `诊断命令（/hgd diag、/lyid）…` | `/lyid` 是已删除的旧诊断工具命令 | `诊断命令（/hgd diag）…` | 极低 | 改 |
| `APL/APL_Loader.lua:660` | `--@compat-allow …: /lydiag 如实报告…` | `/lydiag` 从未注册 | `/hgd diag` | 极低 | 改 |

### 3.6 `VF_*` 内部命名（**仅非契约部分**）

| 文件:行 | 当前值 | 为什么非 HGD | 建议 | 风险 | 动作 |
| --- | --- | --- | --- | --- | --- |
| `APL/APL_Importer.lua:256` | `local VF_CD_UNAVAILABLE = 999` | 内部局部常量以外部 APL 格式缩写命名 | `IMP_CD_UNAVAILABLE` | 低 | 改 |
| `APL/APL_Importer.lua:258` | `local VF_SPELL_KNOWN_PASS = { [61304]=true }` | 同上 | `IMP_SPELL_KNOWN_PASS` | 低 | 改 |
| `APL/APL_Importer.lua:271-332` | 上述常量引用（约 12 处） | 同上 | 同步 | 低 | 改 |

> `env.VF_Common`、`env.VF_getSpellCD/Buff/Debuff/ItemCD/TargetDeadTime`、`env.VF_registerAPL`、`env.WeakAuras`、`env.WA_GetUnitBuff/Debuff` **不准改名**——它们是用户导入的第三方 APL 文本的调用契约（见 K08/K09）。

---

## 4. 必须保留（删了违规或坏功能）

| 编号 | 位置 | 保留内容 | 原因 |
| --- | --- | --- | --- |
| K01 | `Libs/LibStub/LibStub.lua:1-4` | `$Id` 行、`wowace.com/addons/libstub/` URL、`Public Domain`、`Credits: Kaelten, Cladhaire, ckknight, Mikk, Ammo, Nevcairiel, joshborke` | 第三方库版权/公有领域声明 |
| K02 | `Libs/LibCustomGlow-1.0/LibCustomGlow-1.0.lua:1-4` | `Hendrick "nevcairiel" Leppkes`、`wowace.com/projects/libbuttonglow-1-0`、`Gethe/wow-ui-source` 参考链接 | MIT 要求保留版权与出处 |
| K03 | `Libs/LibCustomGlow-1.0/LICENSE` | `MIT, Copyright (c) 2022 Benjamin Staneck` | 声明「分发时不得删除」 |
| K04 | `THIRD_PARTY_NOTICES.md:3,9-11,17-24` | LibStub / LibCustomGlow / **Hekili（GPL-3.0）/ wowsims（MIT）** 归属 | 合规归属；删=侵权 |
| K05 | `LICENSE` | GPL-3.0 全文（含 FSF 版权行与 `fsf.org`） | 仓库自身许可 |
| K06 | 全树 | 暴雪 API 与资源名：`Interface\Icons\*`、`Interface\Buttons\*`、`GameFontNormal*`、`SpellQueueWindow`、`UnitAura`/`GetSpellInfo`/`C_*`、`PLAYER_LOGIN`/`VARIABLES_LOADED` 等事件 | 客户端契约 |
| K07 | 5 个 TOC | `## OptionalDeps: LibCustomGlow-1.0` | 库名必须与 LibStub MAJOR 一致 |
| K08 | `APL/APL_Importer.lua:467-473` | `env.VF_Common` 与 6 个 `VF_get*`/`VF_registerAPL` 别名 | 第三方 APL 文本的调用契约 |
| K09 | `APL/APL_Importer.lua:450-461,519-523,596-601` | `env.WeakAuras`、`WA_GetUnitBuff/Debuff`、`isVFStyleText` 探测标记 | 同上（导入生态兼容） |
| K10 | `UI/UI.lua:769-778` | 10 条 `Interface\AddOns\<图标包目录>\`（CleanIconsHD、CleanIcons、CleanIcons_WOTLK、HDIcons、Aptech_HDIcons，以及 MechagnomeEdition 的 5 种拼写） | **功能依赖**：探测本机是否装了第三方高清图标包；改名=映射失效 |
| K11 | `Media/`、`docs/assets/` | `HGD_*.tga`、`HuaGuDuo.tga`、`icon.png`、`favicon-*.png`、`social-preview.png` | 自家美术 |
| K12 | `Media/Voice/**` | 4851 个 `<hash>.mp3` + 音色/音量目录 | 生成物，无品牌；改名需重跑生成器 |
| K13 | `tools/gen_voice.py:4,27,32-35` | `espeak-ng` / `piper` / `ffmpeg` | 构建期工具，非发布物 |

---

## 5. 待确认（删改可能影响存档或法律归属，或属用户未拍板的取舍）

| 编号 | 位置 | 内容 | 待确认点 |
| --- | --- | --- | --- |
| P01 | 5 个 TOC `:2-5` | `## Title: 花咕朵输出助手` / `## Author: 大咕咕` / `## Notes…` | 「花咕朵」= HuaGuDuo 音译，**本身不是外部品牌**；是否要在发布元数据中同时出现拉丁名（如「花咕朵输出助手（HuaGuDuo）」）由用户拍板 |
| P02 | `UI/UI.lua` 等 169 行 | `print("花咕朵: …")`、`SetText("作者:大咕咕")` | 中文品牌与拉丁品牌在代码里混用，是否统一口径 |
| P03 | `APL/{tbc,vanilla,mop,titan}/*.lua` 头注释（48 文件命中） | `循环来源: wowsims/… + Hekili-…`、`NGA 标准循环`、`TalentEmuX/Data/bcc.lua 校验`、`5.5.4数据/…`、`社区模板` | **授权归属**：Hekili 为 GPL-3.0、wowsims 为 MIT，出处声明是合规物；建议头注释改中性表述、归属集中到 `THIRD_PARTY_NOTICES.md`，**不做机械删除** |
| P04 | `README.md:108`、`DEVELOPMENT.md:22`、`.github/*:4,7,9,10,11`、`SPEC_OWNERS.md:7,30-63` | `https://github.com/kedongwei9-star/HuaGuDuo…`、`@kedongwei9-star` | 维护者个人账号（自有身份，非外部插件品牌）；换组织账号时需全局替换 |
| P05 | `docs/design/m1-*.md:25,30,35,46-49,100`、`PROCESS.md:25,100` | `HGD_Expansion.lua`、`VFCompat.lua`、`HuaGuDuoIDCheck.lua`、`Shadow.lua` | 已删除模块的历史记录（docs 不进包）；建议加「历史文档」标注而非删改 |
| P06 | `APL/APL_Importer.lua` 42 行含 `VF` | 注释里的「VF 口径 / VF 明文 / VF 兼容码数」 | 改中性文案不影响代码，但会削弱与外部格式的对照依据 |
| P07 | `UI/UI.lua:769-778` | 10 条第三方图标包目录名 | 若产品决定「不做第三方图标兼容」，可整体移除（会掉 HD 图标映射） |
| P08 | `APL/titan/APL_BMHunter.lua:53-88` | `Hubert` 函数的 `999/0` 语义 | 删函数时需把「未知技能=999、就绪=0」的语义并入注释，避免口径失传 |

---

## 6. 批量替换规则（可直接执行，但请按 §7 顺序分 commit）

| 规则 | 命令/正则 | 作用域 | 守卫 |
| --- | --- | --- | --- |
| R1 | **不要**做 `s/LianYunDB/HuaGuDuoDB/g` | 全树 | 会废掉迁移（见 3.1 禁忌）；按 §7 分步 |
| R2 | `s/\bVF_CD_UNAVAILABLE\b/IMP_CD_UNAVAILABLE/g`；`s/\bVF_SPELL_KNOWN_PASS\b/IMP_SPELL_KNOWN_PASS/g` | 仅 `APL/APL_Importer.lua` | 替换后 `grep -c "env.VF_"` 必须仍为 7 |
| R3 | 删除 `getSpellCDHubert`/`getItemCDHubert` 两函数（或改名 Compat） | 仅 `APL/titan/APL_BMHunter.lua` | `grep -c Hubert` → 0（注释另改） |
| R4 | 仅改「值含 `wowsims`/`NGA`/`Hekili`」的 `Name = "…"` 行，保留行尾逗号 | `APL/tbc/*.lua`、`APL/vanilla/*.lua` | 同文件其它 `Name =`（技能名）**不动** |
| R5 | 删除 `SLASH_HUAGUDUO2 = "/ly"` | `UI/UI.lua:4836` | 保留 `SLASH_HUAGUDUO1="/hgd"` 与 `SlashCmdList["HUAGUDUO"]` |
| R6 | 删除 `^shadow` 命令分支 + 帮助行 | `UI/UI.lua:5142-5145,4862` | 删后 `/hgd shadow` 应落到「未知命令」分支，不得报 Lua 错 |
| R7 | `s/、\\/lyid//`、`s/\\/lydiag/\\/hgd diag/` | `Core/Compat.lua:20`、`APL/APL_Loader.lua:660` | 仅注释 |
| R8 | 保持 10 条 `Interface\AddOns\CleanIcons*…` 原样 | `UI/UI.lua:769-778` | 可加 1 行注释「第三方高清图标包目录名，仅探测」 |
| R9 | 文档命令表删 `/ly` | `README.md:41`、`DEVELOPMENT.md:38` | docs 不进包，但仍需与代码一致 |

**改完的安全校验（应全为 0 或仅命中合规文件）**

```bash
# 1) 随包代码里不应再有外部命名（THIRD_PARTY_NOTICES 不在 lua 内）
grep -rnE 'LianYun|Hubert|wowsims|Hekili|NGA|TalentEmuX' --include='*.lua' --include='*.toc' Core APL UI Data
# 2) /ly 已删
grep -rn 'SLASH_HUAGUDUO2' UI/UI.lua
# 3) 导入契约仍在（必须 7 条 env.VF_ + 2 条 WA_）
grep -c 'env\.VF_' APL/APL_Importer.lua
# 4) 语法门禁
find . -name '*.lua' -not -path './Libs/*' -print0 | xargs -0 -n1 luac -p
python3 tools/check_toc.py
```

---

## 7. SavedVariables 迁移方案（`LianYunDB` → `HuaGuDuoDB`）

### 7.1 事实基线（已核实）

- 五 TOC 均声明 `HuaGuDuoDB`；`LianYunDB` **只在兜底 `HuaGuDuo.toc` 与 `HuaGuDuo_Vanilla.toc`** 声明（TBC/MoP/Wrath 从没有过该旧插件，无迁移来源）。
- 迁移逻辑：`UI/UI.lua:5794`（`VARIABLES_LOADED`，且 `_G.HuaGuDuoDB == loadTimeDB` 即「无真实新存档」）→ `5802` `HuaGuDuoDB = deepCopy(LianYunDB)`。**只深拷贝，不回写、不删除**。
- 双存档时（新表已存在）不迁移、不覆盖——这是正确行为，保留。
- 门禁 `tools/check_toc.py:48-53` 强制：「代码仍读某历史 SV → 指定 TOC 必须**独立成行**声明，不得逗号合并」。因此**删 TOC 行与删代码必须同批**。

### 7.2 关键机制（推断，需实机核对一次）

客户端把 SavedVariables 写到 `WTF/Account/<账号>/SavedVariables/<插件目录名>.lua`，变量名由 TOC 声明决定。也就是说：**变量改名（`LianYunDB`→`HuaGuDuoDB`）只有在「插件目录名始终是 `HuaGuDuo`」时才可能被同一存档文件读到**；若当年目录名也变了，老存档在 `LianYun.lua` 里，本插件根本读不到——此时迁移分支对谁都恒假，可安全删除。**该结论未在客户端实测，属本轮未核实项**（见 §10）。

### 7.3 推荐方案：两步走（每步一个可回滚 commit）

| 步 | 动作 | 行为变化 | 回滚 |
| --- | --- | --- | --- |
| **S1（本次改名，5.0.x）** | ① `UI/UI.lua:5794/5802` 把裸全局改显式 `_G.LianYunDB`，并抽 `local LEGACY_SV_NAME = "LianYunDB"`（**字符串必须原样**）；② 迁移成功后写 `HuaGuDuoDB.meta.migratedFrom = "LianYunDB"`；③ TOC 两行与注释降级为「历史遗留变量，勿改名」，去掉「旧插件」叙述；④ `check_toc.py` 注释同步 | **零** | 单 commit `git revert` |
| **S2（下一主版本，6.0）** | 删除 TOC 两行 + 整个迁移块 + `LEGACY_SV` 表 + 文档相关叙述；release notes 明示「不再迁移 5.0 之前的旧存档」 | 老存档不再自动迁移 | 单 commit `git revert`（保留 S1 的 meta 标记以便回溯） |

### 7.4 不推荐的做法

- ❌ 全局替换 `LianYunDB`→`HuaGuDuoDB`（迁移恒假 / 自我深拷贝）。
- ❌ 立即删 TOC 行但保留代码（游戏不回填旧全局 → 迁移静默失效，`check_toc.py` 也会拦）。
- ❌ 把两行合并为 `## SavedVariables: HuaGuDuoDB,LianYunDB`（老客户端逗号解析不一致，基线刻意分行）。
- ❌ 迁移后 `LianYunDB = nil` 再登出（会把玩家旧存档文件内容清空，等于销毁回滚余地）。

### 7.5 三态验收

| 用例 | 前置 | 期望 |
| --- | --- | --- |
| A | 全新账号 | 只生成 `HuaGuDuoDB`；无 `LianYunDB`；`meta.cfgVersion=30` |
| B | 只有 `LianYunDB`（升级用户） | 首次登录深拷贝一次；`meta.migratedFrom` 写入；连续 `/reload` 两次**不重复迁移**、不覆盖玩家改动 |
| C | 两者都有 | **不迁移、不覆盖**；`HuaGuDuoDB` 原样 |

---

## 8. TOC / 元数据改法

### 8.1 改后样板（以 `HuaGuDuo_Wrath.toc` 为例；5 个 TOC 结构一致，仅 flavor 段不同）

```text
## Interface: 38002
## Title: 花咕朵输出助手
## Notes: 全职业全专精技能循环提示助手（巫妖王 / 泰坦 3.80.2）
## Notes-zhCN: 全职业全专精技能循环提示助手（巫妖王 / 泰坦 3.80.2）
## Author: 大咕咕
## Version: 5.0.1
## SavedVariables: HuaGuDuoDB
## IconTexture: Interface\AddOns\HuaGuDuo\Media\HuaGuDuo.tga
## OptionalDeps: LibCustomGlow-1.0
## X-HGD-Flavor: Wrath
## X-HGD-APLPool: titan
## X-HGD-BaseToc: HuaGuDuo.toc
```

### 8.2 改动要点

1. **`## SavedVariables`**：清理后每 TOC **只剩一行 `HuaGuDuoDB`**；过渡期内兜底 + Vanilla 保留 `LianYunDB` 独立一行（不得逗号合并）。
2. **`## Title/Notes/Notes-zhCN/Author`**：保持中文品牌（P01 待拍板是否补拉丁名）；`Author` 用「大咕咕」而非任何外部作者名。
3. **`## IconTexture`**：`Interface\AddOns\HuaGuDuo\Media\HuaGuDuo.tga`（目录名必须与安装目录 `HuaGuDuo` 一致，否则图标丢失）。
4. **`## OptionalDeps`**：只留 `LibCustomGlow-1.0`；**不要**加 `Dependencies`（当前为无）。
5. **`## X-HGD-*`**：自家扩展字段，保留；`X-HGD-APLPool` 名字与 `APL/<池>` 目录一一对应，改名需同步 `APL/APL_Loader.lua` 与 `tools/check_toc.py`。
6. **五 TOC 必须同改**：`check_toc.py` 校验共享段逐行一致（`REQUIRED_KEYS` 已含 `Interface/Title/Notes/Author/Version/SavedVariables/IconTexture/OptionalDeps`）。
7. **版本号**：若本次连带行为变化（删 `/ly`、删 shadow 命令、改 APL 显示名），按语义化版本建议 **5.0.1**（显示/命令层，不影响推荐口径），并与安装包名 `HuaGuDuo-5.0.1.zip`、`docs/release` 说明保持一致。
8. **元数据门禁**：改完依次跑 `python3 tools/check_toc.py` → `luac -p` 全量 → `python3 tools/package.py --verify`。

---

## 9. 改名后的加载 / 存档 / 命令 回归清单

> 环境：四端各一（泰坦 38002 实机、熊猫人 50504、远征 20506、经典 11509；至少泰坦实机 + 其余静态）。遵循「先有验证手段再改」。

### A 加载
1. `luac -p` 全量 **134/134** 通过（Libs 除外）。
2. `python3 tools/check_toc.py` → **35 项校验 / 0 失败**。
3. 每端只加载**一个** TOC（无重复装载、无「插件过期」提示）；兜底 TOC 在未识别版本下仍加载。
4. `X-HGD-APLPool` 生效：每端 `HuaGuDuo.APLs` 只挂本端池（`/hgd test` 抽查职业数：泰坦 30 / 熊猫人 34 / 远征 27 / 经典 20）。
5. 角标可见可交互、Esc 只关面板、`/hgd hudstats` 无错误计数。

### B 存档
6. 三态用例 A/B/C（§7.5）全过；B 用例连跑两次 `/reload` 幂等。
7. `/hgd export` → `/hgd import <串>` 往返后 `cfgVersion` 迁移幂等、界面自定义保留。
8. 账号级 `HuaGuDuoDB.selectedAPL` / `importedAPLs` 切换方案后仍保留。
9. 旧存档清洗后不得出现 `LianYun` 相关键（导出串里 `grep LianYun` = 0）。

### C 命令
10. `/hgd`、`/hgd help` 全子命令可执行且帮助文本无 `shadow` 行（若执行 M16）、无 `/ly`（若执行 M10）。
11. `/ly` 删除后输入应无任何反应（或命中弃用提示），**不得**报 Lua 错。
12. `/hgd apl list|use|delete` 正常；切换提示行（`Core/Executor.lua:3839`）显示新的纯中文 `Name`。
13. `/hgd dispel`、`/hgd hudstats`、`/hgd sound`、`/hgd cast`、`/hgd debugcast`、`/hgd ab`、`/hgd diag` 逐条冒烟。
14. 键位（`keybind`/`keybind2`/`keybindCycle`）与自定义绑定在迁移后仍生效（`PLAYER_LOGIN` 回灌路径）。

### D 界面
15. 面板标题「花咕朵输出助手」、作者行「作者:大咕咕」、免责声明三段文案正常。
16. APL 方案下拉里 builtin 显示「花咕朵内置」，导入方案显示用户自定义名。
17. 装了第三方高清图标包的环境，图标仍映射为高清版；未装的环境不出现空图标（`__HGD_MISSING_PROBE__` 自检仍关闭映射）。
18. 语音朗读（默认关闭）开启后按新 `Name`/技能名播放正常，索引未受影响。

### E 打包 / 合规
19. `python3 tools/package.py --verify dist/HuaGuDuo-5.0.1.zip` 通过（文件数 / 字节 / sha256 三者自洽）。
20. 解开包后检查：

```bash
rm -rf /tmp/pkg && mkdir -p /tmp/pkg && unzip -q dist/HuaGuDuo-5.0.1.zip -d /tmp/pkg
grep -rnE 'LianYun|Hubert|wowsims|Hekili|NGA|TalentEmuX' /tmp/pkg/HuaGuDuo --include='*.lua' --include='*.toc'   # 期望：0 行
grep -rn 'SLASH_HUAGUDUO2' /tmp/pkg/HuaGuDuo/UI/UI.lua                                                          # 期望：0 行
ls /tmp/pkg/HuaGuDuo/LICENSE /tmp/pkg/HuaGuDuo/THIRD_PARTY_NOTICES.md                                            # 期望：都在
```

21. `Libs/LibStub/LibStub.lua`、`Libs/LibCustomGlow-1.0/{lua,LICENSE}` 与基线 **md5 逐字节一致**（未误改库）。
22. 包内无 `docs/ tools/ contracts/ .git/ *.ps1 *.json`；根级 `LICENSE` + `THIRD_PARTY_NOTICES.md` 齐备。

---

## 10. 未核实项与风险

1. **SV 文件与变量名的落盘规则**（§7.2）为机制推断，**未实机验证**；建议在泰坦端用「伪造 `LianYunDB` 存档 → 登录 → 观察是否迁移」实测一次，再执行 S2。
2. **Hekili/wowsims 的衍生范围**只依据 APL 头注释自述与 `THIRD_PARTY_NOTICES` 声明，未做代码级相似度比对；改写出处注释前建议按 GPL-3.0 保留归属（K04）。
3. **纹理位图内容**本轮只核「文件名 + 引用路径」，未做像素级品牌核查（`Media/*.tga`、`docs/assets/*.png` 需人工目视一次）。
4. **40 条 APL `Name` 改动**会改变 `/hgd test` 输出与用户截图辨识，但不进入推荐/施法链路；泰坦/熊猫人端已是目标形态，可作对照基线。
5. 5.0.0 已有**远程分发静默分片**（`envs.sh` 5 片 + 密文）；任何改名后必须**重打包、重分片、重算 sha256**，否则远端与仓库不一致。
6. 工作区仓库 `main` 是 4.9.0 平铺快照（`56086c3`），与 bundle 基线无共同历史；**不要**在它上面做本次改名，避免污染 5.0.0 基线与回滚点。

---

## 11. 交付物

| 文件 | 内容 |
| --- | --- |
| [HGD-rename-map-5.0.0.csv](computer:///workspace/HuaGuDuo-4l2gdxax/HGD-rename-map-5.0.0.csv) | **82 条**可执行映射（必须改 **61** / 必须保留 **13** / 待确认 **8**）：分类、编号、文件、行号、当前值、原因、建议值、风险、动作、批量替换规则；含 M13-01…M14-20 共 40 条 APL 显示名逐行映射 |
| 本报告 | 扫描基线、命名面体检、三类清单要点、批量替换规则、`LianYunDB` 迁移方案、TOC 改法、回归清单、未核实项 |

**未改动任何源码**：工作区分支 `trae/agent-32e439520a372988`（`56086c3`，4.9.0 快照）上仅有本报告与 CSV 两个**新增未跟踪**文件；未提交，等你确认后再决定是否入库与落到 `ff58b02` 基线分支。
