# M5 多 TOC 与白名单打包（单包多端落地）

> 里程碑：M5（方案 §6 多 TOC、§9 白名单打包、§11 回滚点）。范围只含**分发层**（TOC / 打包 / 版本 / 回滚），
> **不动业务代码**：Core/ APL/ UI/ Data/ 的 Lua 一行未改，推荐逻辑与视觉零变化。
> 版本依据、白名单、lint 收口、回滚演练与验证数据都在本文。

---

## 1. 范围与结果一览

| 项 | 结果 |
| --- | --- |
| 多 TOC | `HuaGuDuo.toc`（兜底）+ `_Vanilla(11509)` / `_TBC(20506)` / `_Wrath(38002)` / `_Mists(50504)`，共 5 个 |
| 版本 | **5.0.0**（5 个 TOC 的 `## Version` 与包名 `HuaGuDuo-5.0.0.zip` 一致） |
| 白名单打包 | `tools/package.py`：147 文件 / 3.75 MB 原始 / 970 KB zip，确定性可复算（连打两次 sha256 相同） |
| 清单与哈希 | `-SHA256SUMS.txt`、`-MD5SUMS.txt`、`-MANIFEST.txt`、`<zip>.sha256`，解压后可直接 `sha256sum -c` |
| 发布 tag | `pre-m5`（= M4 交接 HEAD `fe67e78`）、`v5.0.0`（M5 发布提交） |
| 回滚 | 回滚包 `HuaGuDuo-4.9.0-rollback.zip`（由 tag `pre-m5` 用**同一套**白名单脚本产出）+ 演练记录见 [m5-rollback-drill.md](../release/m5-rollback-drill.md) |
| 兼容矩阵 | [compatibility-matrix.md](../release/compatibility-matrix.md) |
| 业务代码 | **0 改动**（`git diff --stat fe67e78..HEAD -- '*.lua'` 只含 `tools/` 下的门禁脚本） |

---

## 2. 版本号依据（方案原文未规定 → 取 5.0.0）

方案原文只在 §6.2 要求"所有 TOC 的 `## Version` 写同一个纯点分数字"，**没有指定具体版本号**。定 5.0.0 的依据：

1. **分发层发生了不兼容变更**：4.9.0 及以前一个安装包只对应一个客户端；5.0.0 起一个包内含 5 个 TOC、
   按端裁剪 APL 池。用户侧的"下载哪个包/装到哪个目录"这件事变了，属语义化版本的主版本变更。
2. **配置结构零变化**：`HuaGuDuoDB` 未动、`schemaVersion` 未动、老存档只补不改（M4 结论沿用），
   所以不是"配置不兼容"，不能用 major 表达的东西由文档说明；主版本只为分发口径服务。
3. **与备份区分**：4.9.0 的旧包/旧 tag 全部保留（`pre-m5`、`pre-m4`、`m0-baseline-*`），
   版本号一变即可用"包名 + TOC Version"双向确认装的是哪一套，回滚时不会认错。
4. **一处写、五处同源**：版本只在 5 个 TOC 的 `## Version` 里出现一次/文件；`tools/package.py`
   从 TOC 读版本，包名由它派生，因此"TOC 版本 ≠ 包名"在打包前就会被挡下。

> 没有升到 6.0.0：没有任何接口契约（`contracts/`）或存档结构变化，5.0.0 已足够表达"分发层重大变更"。

---

## 3. 多 TOC 设计

### 3.1 映射（方案 §6.1，与 `Core/Compat.lua` 的 flavor 常量一一对应）

| flavor | TOC | Interface | `WOW_PROJECT_ID` | APL 池 | 专精数 | TOC 内 .lua 数 |
| --- | --- | --- | --- | --- | --- | --- |
| 经典旧世 Vanilla | `HuaGuDuo_Vanilla.toc` | 11509 | 2 | `APL/vanilla/` | 20 | 38 |
| 燃烧远征 TBC | `HuaGuDuo_TBC.toc` | 20506 | 5 | `APL/tbc/` | 27 | 45 |
| 巫妖王/泰坦 Wrath | `HuaGuDuo_Wrath.toc` | 38002 | 11 | `APL/titan/` | 30 | 48 |
| 熊猫人 Mists | `HuaGuDuo_Mists.toc` | 50504 | 19 | `APL/mop/` | 34 | 52 |
| 兜底（未识别） | `HuaGuDuo.toc` | `11509,20506,38002,50504` | 任意 | 四端全量 | 111 | 129 |

### 3.2 装载清单结构（5 个 TOC 同构）

```
共享段（11 个，五个 TOC 逐行同序）
  Core\Compat.lua            ← 必须第一项（纪律工具逐 TOC 校验）
  Core\APLEnv.lua
  Libs\LibStub\LibStub.lua
  Libs\LibCustomGlow-1.0\LibCustomGlow-1.0.lua
  Core\Engine.lua
  Core\AuraQuery.lua
  Data\BossLibrary.lua / Data\Mechanism.lua / Data\BurstPolicy.lua
  APL\HGD_APLUtil.lua / APL\HGD_HealerCore.lua
APL 池段（按端裁剪，20/27/30/34）
  APL\<pool>\APL_*.lua
共享段（7 个，五个 TOC 逐行同序）
  APL\APL_Loader.lua / APL\APL_ImportDecode.lua / APL\APL_Importer.lua
  Core\Executor.lua
  UI\HudModules.lua / UI\Glow.lua / UI\UI.lua
```

### 3.3 两个关键取舍

1. **兜底 TOC 保留四端 APL 全量（129 个 .lua），不退化成"只装共享段"**。
   依据：M3 已实证"四套数据同端同时加载 0 报错，且与只加载本端那一套逐字节一致"，
   而 `APL\APL_Loader.lua` 在装载末尾只挂本端那一池。保留全量让**最坏情况等于 M4 的行为**（零回归），
   也让 `tools/apl_ticks.lua`、`tools/ui_smoke.lua` 仍能用兜底 TOC 覆盖全部 111 专精。
2. **不删任何 APL 文件、不按端切文件名**。方案 §6.2(2) 明确"不存在的职业不删文件，由 Loader 运行时跳过"，
   M3 的目录分池已经做到；M5 只改"哪些池被哪个 TOC 装载"。

### 3.4 校验（`tools/check_toc.py`，新增门禁）

- 编码：UTF-8 无 BOM、LF（CRLF 会让最后一行带 `\r` 被客户端当成路径的一部分）；
- `## Interface`：四个 flavor TOC 单值、兜底逗号四值；
- `## Version`：五个完全一致且纯点分数字；
- 头字段齐全（Title/Notes/Author/Version/SavedVariables/IconTexture/OptionalDeps）；
- 每条路径用反斜杠、文件必须存在、同一 TOC 不重复登记；
- **历史 SavedVariables**：代码还在读的旧全局（`LianYunDB`）必须在指定 TOC 里独立声明（见 §3.5）；
- **一一对应**：142 个运行文件里 141 个 `.lua` 必须被兜底 TOC 登记，且被**恰好一个** flavor TOC 登记；
- **共享段一致**：四个 flavor TOC 去掉池段后逐行等于兜底 TOC 的共享段；
- 顺序不变量：Compat 第一、APLEnv 紧随、Loader/Importer 在所有 APL 之后、Executor 先于 UI。

`Media/*.tga` 与 `Libs/LibCustomGlow-1.0/LICENSE` 属素材（靠路径引用，不进 TOC），
校验器把它们与"可加载文件"分开统计，避免把贴图误判成"漏登记"。

### 3.5 历史 SavedVariables 声明（M6 预检修复，2026-12-29）

**缺陷事实**：M0 基线 Vanilla TOC 是两行 `## SavedVariables: HuaGuDuoDB` + `## SavedVariables: LianYunDB`，
5.0.0 首版五个 TOC 都只写了 `HuaGuDuoDB`；而 `UI/UI.lua:5229` 仍读全局 `LianYunDB` 做旧存档迁移
（`type(LianYunDB)=="table" and next(LianYunDB)~=nil` → `HuaGuDuoDB = deepCopy(LianYunDB)`）。
TOC 未声明该全局，游戏就不会回填它，迁移分支**恒不触发** → 经典旧世老用户升级后配置丢失。

**修复**（只改 TOC 与校验器，不碰业务逻辑）：

| 文件 | 改动 |
| --- | --- |
| `HuaGuDuo_Vanilla.toc` | 增加独立一行 `## SavedVariables: LianYunDB`（与 M0 基线一字不差） |
| `HuaGuDuo.toc`（兜底） | 同上（兜底要覆盖"未识别 flavor"的环境） |
| `_TBC/_Wrath/_Mists.toc` | **不加**：这三端从来没有过该旧插件，不存在迁移来源；多声明只会凭空造一张空表 |
| `tools/check_toc.py` | 新增规则：代码仍引用某历史 SV（`LEGACY_SV` 表，当前只有 `LianYunDB`）时，指定的 TOC 必须声明它，且必须**独立成行**、不得逗号合并、不得重复声明；代码已无引用时打印"可从 LEGACY_SV 移除"提示 |

- 不用逗号合并（`HuaGuDuoDB,LianYunDB`）的原因：老客户端对 `## SavedVariables` 逗号列表的解析不一致，
  基线写法是两行，保持原样风险最低；校验器对合并写法直接判失败。
- 负向验证：删掉 Vanilla 那一行 → 报 `代码仍在读全局 LianYunDB（UI/UI.lua:5229）… 未声明`；
  改成 `HuaGuDuoDB,LianYunDB` → 报 `必须独立成一行…不得逗号合并`。两条都能被门禁挡住。
- 该规则在 `tools/package.py` 打包前自动执行（`check_toc.check()`），所以"打过包的"必然已过此检查。

---

## 4. 白名单打包（`tools/package.py`）

### 4.1 白名单（包内只允许这些）

| 类别 | 内容 |
| --- | --- |
| TOC | `HuaGuDuo.toc`、`HuaGuDuo_Vanilla.toc`、`HuaGuDuo_TBC.toc`、`HuaGuDuo_Wrath.toc`、`HuaGuDuo_Mists.toc` |
| 目录（递归） | `Core/`、`APL/`、`UI/`、`Data/`、`Media/`、`Libs/` |
| 合计 | **147 文件 = 142 运行文件 + 5 TOC**（其中 129 个 `.lua` + 12 个 `.tga` + 1 个 Libs LICENSE） |

### 4.2 黑名单（出现即判失败，双保险）

`docs/`、`tools/`、`contracts/`、`.git/`、`.github/`、`dist/`、`verification/`，
以及任何 `*.md` / `*.ps1` / `*.json` / `*.txt` / `*.zip` / `*.yml`。

### 4.3 产物与可复算性

```
dist/
├── HuaGuDuo-5.0.0.zip                     顶层目录 HuaGuDuo/，固定时间戳 1980-01-01，条目按字典序
├── HuaGuDuo-5.0.0-SHA256SUMS.txt          解压后 `sha256sum -c` 直接可用
├── HuaGuDuo-5.0.0-MD5SUMS.txt
├── HuaGuDuo-5.0.0-MANIFEST.txt            size / md5 / sha256 / path + 文件数与 zip 摘要
└── HuaGuDuo-5.0.0.zip.sha256
```

- 连打两次（`--out /tmp/det1`、`--out /tmp/det2`）得到**相同 zip sha256**：`5d670ee4…8117f4`，
  清单文件逐字节相同 → 任何人都能复算自己的包与我这份是否一致。
- 构建完自动解压复算一遍（结构断言 + 逐文件哈希对拍 + 黑名单扫描），`--verify <zip>` 可单独复跑。

### 4.4 一个保守取舍：LICENSE 不进运行包

白名单按用户给定的"Core/APL/UI/Data/Media/Libs + 各 TOC"严格执行，**没有**把 `LICENSE`（35 KB，GPL 全文）
塞进 zip——它不是运行必需，塞进去会被"无非运行文件"这条门禁拦下。合规处置：`LICENSE` 留在仓库与发布页，
安装包只承担"运行文件"职责。若后续需要"包内自带许可证"，改白名单一行即可（需同步改门禁），
属发布策略变更，不在本阶段擅自决定。风险登记见 §7 M5-R4。

---

## 5. 按 m2-api-convergence.md §5/§6 推进：RFC 冻结与 lint 升 error

### 5.1 lint 升 error（Step 6，本阶段落地）

`tools/check_flavor_discipline.js` 的"直调原生 API"由 **warning 升 error**：

| 判定 | M4 之前 | M5 之后 |
| --- | --- | --- |
| 核心层（Engine/AuraQuery/Executor） | `--core-zero` 时判失败 | 不变（当前 0 处） |
| APL 数据池 `APL/<flavor>/APL_*.lua` | 只打印计数 | **白名单**（走 `Core/APLEnv` 环境注入，m2 方案 C 既定） |
| 其余文件 | 只打印计数 | **error**：只允许 `API_RESIDUAL_ALLOWLIST` 里的精确处数 |

白名单当前只有两项，且写死了期望处数（多一处即失败）：

| 文件 | 允许 | 原因 |
| --- | --- | --- |
| `APL/APL_Importer.lua` | 1 | 导入沙箱的解码边界（与 `FRAMEWORK_EXCEPTIONS` 同源例外） |
| `APL/HGD_APLUtil.lua` | 5 | 熊猫人治疗公共层，按 m3 设计文档 §9 R4「单专精单次改造 + 四端逐拍」推进 |

- 处数下降时工具会打印"可收紧"提示，防止白名单变成永久豁免；
- `--api-warn` 只是诊断开关（临时退回旧口径），门禁脚本不用它；
- 另把"加载顺序检查"从只看兜底 TOC 扩到**全部 5 个 TOC**，并要求每个 TOC 的第一项都是 `Core\Compat.lua`。

### 5.2 RFC 冻结（Step 5）：冻结的是"口径"，不是"新改动"

m2 §5 的 6 项拍板（方案 C、允许 APL 文件头 1 行、冻结项 RFC 窗口、`Compat.SpellInRange` 纳入 Step 1、
lint 升 error 时点、节奏）在 M2–M4 已按"方案 C + 分步 + 每步可回滚"执行完毕，M5 把结论**冻结**为现行口径：

1. APL 数据只允许"环境注入"式改动，核心层只允许"逐点改走 `Compat`"；
2. 四个冻结专精 `APL_FrostMage / APL_BalanceDruid / APL_RetPaladin / APL_BMHunter`（各端池内同名文件）
   的任何改动仍需：单独 RFC + 双签 + 独立提交 + 四端逐拍 diff=0；
3. `_G` 注入禁令、`--@compat-allow` 诊断块例外、`APL/APL_Importer.lua` 沙箱例外，均保持不变。

**本阶段对上述文件 0 改动**（`git diff fe67e78..HEAD -- 'APL/**'` 为空），所以没有"待批 RFC"；
冻结登记的是"以后要动必须走什么流程"。这与"不改业务代码"的 M5 边界一致。

> 与打包的冲突面：无。lint 升 error 只改 `tools/`，白名单只决定"哪些文件进包"，
> APL 文件边界与文件名都没动（m2 §4 风险 6 的缓解措施仍然成立）。

---

## 6. 发布与回滚

| 项 | 值 |
| --- | --- |
| 回滚点 tag | `pre-m5` → `fe67e78cfab464e001d93918cfbb279748e16bbf`（M4 交接 HEAD） |
| 发布 tag | `v5.0.0`（annotated，指向 M5 最终提交） |
| 安装包 | `HuaGuDuo-5.0.0.zip`，sha256 `5d670ee4…8117f4` |
| 回滚包 | `HuaGuDuo-4.9.0-rollback.zip`（tag `pre-m5` 工作树 + 同一套白名单脚本） |
| 回滚演练 | 见 [m5-rollback-drill.md](../release/m5-rollback-drill.md)（结构、语法、纪律、冒烟、逐拍逐项复跑） |

---

## 7. 保守取舍与风险

### 7.1 本阶段"故意没做"的事

| 项 | 为什么不做 |
| --- | --- |
| 不改任何业务 Lua（Core/APL/UI/Data） | M5 边界；且 M4 刚过完 1998 条逐拍，改一行都要重跑全部对拍 |
| 不删 `UI/Glow.lua`、`Libs/` | 用户边界明确保留（M4 §7.1）；方案 §9.1 的删除项与用户边界冲突，以用户为准。`UI/HudModules.lua` 后由 5.0.1 P0-03 停用删除（0 Register 的死宿主，见 `contracts/ui_api.md` §1）；`UI/Glow.lua` 与 `Libs/LibCustomGlow-1.0` 于 2026-12-30 总览修复轮删除（零调用确证） |
| 不改 `contracts/` | 契约归架构师；`## 适用版本 4.9.0+` 的表述对 5.0.0 仍成立（"4.9.0 及以后"） |
| 不删 `client/*` 分支（含远端） | 只读归档即可；删分支不可回滚，且远端无凭据 |
| 不合并远端 `ea7c7ce` | 该提交只含方案附件、与本地已分叉；按纪律记录不合并、不强推 |
| 不引入 `AllowLoadGameType` 单 TOC 方案 | 方案 §6.2(5) 标注"待四端实测支持后再评估"，属 M6 之后 |
| 不伪造 `api_facts.json` | `DEVELOPMENT.md` §6.2：事实库不入库，缺则跳过并标注 |

### 7.2 风险登记

| ID | 风险 | 影响 | 应对 |
| --- | --- | --- | --- |
| M5-R1 | 老客户端对 `_Wrath` 后缀的识别（Titan 3.80.2）未经实机 | 客户端若只认 `-Wrath` 或直接回落到兜底 TOC | 兜底 TOC 保留四端全量 → 最坏情况等于 M4 行为（功能不丢，只是多加载 81 个 APL 文件）；M6 需在四端确认实际加载的 TOC |
| M5-R2 | TOC 选中的 flavor 与 `WOW_PROJECT_ID` 识别不一致 | flavor TOC 的池对不上 → "APL 未挂载" | 离线已按配对档位验证（`COMPAT_PROFILE` × `HGD_TOC`）；M6 `/hgd diag` 需逐端确认 flavor 名与 TOC 的 `X-HGD-Flavor` 一致；紧急回退=删掉四个 flavor TOC（只剩兜底，等价 M4） |
| M5-R3 | 包内 129 个 `.lua` 的语法用真 Lua 5.1 编译（`Core/Executor.lua` 带 BOM，客户端会跳过） | 若客户端真跳过该文件，Executor 不加载 | 与 M4 同一事实，非本阶段引入；M6 实机确认 Executor 生效（否则 `/hgd` 命令会缺失） |
| M5-R4 | `LICENSE` 不在 zip 内 | GPL 分发合规 | LICENSE 留在仓库/发布页；如需随包分发，改白名单一行 + 同步门禁，需发布策略确认 |
| M5-R5 | zip 复算依赖 `zlib` 版本 | 不同机器压缩字节可能略有差异 | 清单给出的是**解压后逐文件哈希**（跨机器稳定）；zip 自身 sha256 只作"同一构建环境可复现"的凭证 |
| M5-R6 | 打包脚本依赖 `python3` | 纯 Windows 机器需装 Python | 与 `tools/*.js` 需 Node 同级别依赖；DEVELOPMENT §6.6 已写明 |

---

## 8. 验证数据（`M5` 门禁，全部通过）

| 门禁 | 结果 |
| --- | --- |
| 多 TOC 校验 | 通过：5 TOC / 142 运行文件 / 无缺失无多余无重复 / 共享段逐行一致 / 版本全 5.0.0 |
| Lua 语法（真 Lua 5.1 编译，剥 BOM） | 仓库 134 文件 **0 失败**；包内 129 文件 **0 失败** |
| flavor 层级纪律（直调 API 已升 error） | 违规 **0**；`--core-zero` 通过；直调仅白名单 2 文件（1 + 5 处） |
| 兼容冒烟四档 | 泰坦 72 / 熊猫人 74 / 远征 68 / 经典旧世 55，全 0 失败 |
| 核心层逐拍（对 M0 基线） | 泰坦 diff **0**；另三档全部节拍无报错 |
| 逐专精逐拍（兜底 TOC） | 30+34+27+20 = **111 专精 / 1998 条 diff=0** |
| 逐专精逐拍（**四个 flavor TOC**） | 四档对 M3 基线 diff=0，且**对兜底 TOC 输出 diff=0** |
| 四套数据同端同时加载 | 四端 0 报错，与"只加载本端"逐字节一致 |
| 表现层加载冒烟 | 兜底 + 四个 flavor TOC 各 15 通过 / 0 失败（按配对档位） |
| 安装包结构 | 顶层 `HuaGuDuo/`、5 TOC、147 文件、无 docs/tools/contracts/.git、哈希逐条复算一致 |
| 包内门禁（解压后复跑） | 语法 129/0；TOC 通过；纪律 0；冒烟 72/74/68/55；逐拍 111 专精 diff=0；UI 冒烟 15/0 ×4 |
| 打包确定性 | 连打两次 zip sha256 相同、清单逐字节相同 |
| Node 静态 API 检查 | **跳过**：缺 `docs/qa/api_factbase/api_facts.json`（DEVELOPMENT §6.2，事实库不入库、不伪造） |
| 实机 | 未做（留 M6） |

复跑：`bash runner/gates.sh <输出目录> <仓库根>`（八门 + 多 TOC + 打包 + 包内复跑）。

---

## 9. 给 M6 的实机清单

1. 四端分别确认**实际加载的 TOC**（`/hgd diag` 的 flavor 行 + 文件是否按池裁剪）——重点 M5-R1/R2；
2. 每端 `/reload` 后 `/hgd` 面板、`/hgd test` 的 APL 状态、`/hgd diag` 的专精识别；
3. 老存档（4.9.0）升级：键位、开关、APL 选择不丢；
4. 贴图与浮雕/HUD（`Media/` 路径 + M4 的视觉保留项）；
5. 木桩 60 秒推荐序列，与 M4 的结果肉眼一致（离线 1998 条已 diff=0）。
