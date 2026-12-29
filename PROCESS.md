# HuaGuDuo 开发与版本管理流程

花咕朵输出助手。本文件是**可执行规矩**，不是说明性文档：任何一次改动都按此流程走。

## 0. 先看这条：四个客户端的 HuaGuDuo 不是同一份代码

建库时的实测结论（2026-12-21）：

> [2026-12-29 M5] **本节是历史记录**：单包多端已落地（一套源码 + 5 个 TOC + 一个安装包，
> `client/*` 转只读归档，只在 `main` 主线维护）。现行发布口径见 README「支持哪些客户端」与
> [docs/design/m5-multitoc-packaging.md](docs/design/m5-multitoc-packaging.md)。

| 客户端 | 安装目录 | TOC 接口 / 版本 | 文件数 | 本仓库中的位置 |
| --- | --- | --- | --- | --- |
| 泰坦（Titan） | `_classic_titan_\Interface\AddOns\HuaGuDuo` | 38002 / 4.9.0 | 92 | `main` 分支（**源码真身，就在这个目录里改**） |
| 熊猫人之谜 5.5.4 | `_classic_\Interface\AddOns\HuaGuDuo` | 50504 / 4.6.1-mop | 66 | `client/mop` 分支快照 |
| 燃烧的远征 2.5.6 | `_anniversary_\Interface\AddOns\HuaGuDuo` | 20506 | 57 | `client/tbc` 分支快照 |
| 经典旧世 1.15.9 | `_classic_era_\Interface\AddOns\HuaGuDuo` | 11509 / 2.0 | 30 | `client/vanilla` 分支快照 |

四份代码**互不相同**（TOC、核心文件、APL 集合都有差异），因此不能当作“同一份代码的拷贝”互相覆盖：

- `main`（Titan）多出 `Libs\`、`tools\`、`contracts\`、`HGD_Glow.lua`、`HGD_HudModules.lua`、`APL_ImportDecode.lua`，缺 `HGD_APLEditor.lua` / `HGD_HealerCore.lua` / `HGD_Profiles.lua` / `Shadow.lua` 与三系武僧 APL。
- MoP 分支多出 `HGD_APLEditor.lua`、`HGD_APLUtil.lua`、`HGD_BehindFinder.lua`、`HGD_CDTimeline.lua`、`HGD_Expansion.lua`、`HGD_HealerCore.lua`、`HGD_Profiles.lua`、`HGD_StringDecode.lua`、`Shadow.lua` 及武僧 APL。
- TBC 分支多出 `WA_Decode.lua`。
- Vanilla 分支是另一条精简线（带 `VFCompat.lua`、`HuaGuDuoIDCheck.lua`、`README.md`），核心文件仍是 2026-10 的旧版本。

**结论：客户端分支之间不做无脑覆盖。** 要么在 `main` 上开发完再按客户端适配后合入对应分支，要么只在单个客户端分支上热修。跨客户端“同步”必须先人工比对，不允许用同步脚本硬覆盖。

## 1. 仓库与副本

- 唯一仓库：本仓库根目录。若本仓库就检出在泰坦客户端的 `Interface\AddOns\HuaGuDuo`，`main` 工作区即客户端实际加载的目录，改完即可进游戏验证。
- 其他客户端目录：内容已作为 `client/*` 分支快照入库，日常**不在那些目录里改代码**。
- 需要在别处查看/比对某个客户端分支时，用独立工作区，不要切换本目录的 HEAD（否则会把泰坦目录改成别的客户端内容）：

```powershell
git worktree add $env:TEMP\hgd-mop client/mop    # 只读查看 MoP 分支
git worktree remove $env:TEMP\hgd-mop --force    # 看完删掉
```

- 分支职责：`main` = Titan 主线（唯一合并目标）；`client/mop`、`client/tbc`、`client/vanilla` = 各客户端现状快照 + 该客户端专属热修。

## 2. 部署同步

`sync.ps1` 把某个分支的内容导出到对应客户端目录，默认**只预览**。客户端目录不写在脚本里：先把 `sync.config.example.ps1` 复制成 `sync.config.ps1`（该文件已被 `.gitignore` 忽略）并填写本机客户端根目录。

```powershell
.\sync.ps1 -Target mop              # 预览：main 会覆盖到 _classic_，但硬覆盖前请先看第 0 节警告
.\sync.ps1 -Target mop -Apply       # 真正写入
.\sync.ps1 -Target tbc -Ref client/tbc -Apply   # 按指定分支导出
```

- `-Target` 取值：`titan` / `mop` / `tbc` / `vanilla`。
- 覆盖前脚本会用 `git archive` 从分支导出，目标目录里不在版本库内的文件会被清掉；**不确定就先不加 `-Apply` 看清单**。
- 分支间内容差异很大时，正确做法是改代码并提交到对应分支，而不是拿 `main` 去覆盖。

## 3. 一次改动 = 一个提交

1. 改之前先 `git status`，工作区必须干净；有未预期的脏改动先停手确认。
2. 只做一件事：一个 bug、一个功能、一处数据修正。多件事拆多个提交。
3. 代码、APL 数据、素材（`*.tga`）不混在同一个提交里，素材单独提交并注明“素材：”。
4. 提交前 `git diff` 自查：没有临时打印、没有注释掉的死代码、没有本机绝对路径。
5. 提交后再做客户端验证（见第 6 节），验证通过才认为这次改动完成。

## 4. 提交信息格式

```
<模块>: <改动摘要> — <原因/影响>
```

- **模块**必须取自第 5 节表格中的模块名。
- 摘要一行说清“做了什么”，不超过 40 字，句尾不加句号。
- `—` 之后写“为什么改、影响哪些客户端”。
- 可选类型前缀：`feat` / `fix` / `refactor` / `perf` / `docs` / `chore`。示例：

```
Executor: fix 目标切换瞬间丢失连击点 — MoP 与 Titan 均复现，影响 5 个专精
APL_RetPaladin: feat 补充圣能溢出保护 — 仅 Titan（38002）生效
Engine: refactor 拆分光环快照缓存 — 无行为变化，覆盖率靠 tools/api_static_check 验证
Textures: 新增 HGD_Glow 发光切图 — 无逻辑变更
```

- 禁止：`update`、`fix`、`优化`、`同步一下`。说不清改了什么就不要提交。
- 多行正文：第一行保持上面的格式，空一行再写动机 / 测试方式 / 已知风险。

## 5. 模块分工

改动落在哪个模块，提交信息就写哪个模块名。

| 模块 | 文件 | 职责 | 约束 |
| --- | --- | --- | --- |
| `Engine` | `Engine.lua` | 状态机、事件驱动、主循环调度 | 只做调度与状态，不写具体职业逻辑 |
| `Query` | `AuraQuery.lua` | 光环 / 单位快照查询与缓存 | 所有查询走这里，禁止在业务文件里直接调 `UnitAura` 等 |
| `Boss` | `HGD_BossLibrary.lua` | 首领战时间轴与阶段数据 | 纯数据表，不含逻辑 |
| `Policy` | `HGD_BurstPolicy.lua`、`HGD_CDTimeline.lua` | 爆发判定、冷却时间线 | 阈值可配置，不硬编码专精判断 |
| `Executor` | `Executor.lua` | 动作执行、序列推进 | 只消费 Engine/Query 的结果，不回写 APL 数据 |
| `APL` | `APL_*.lua` | 各专精循环数据（一个专精一个文件） | 每个文件只改本专精；法术 ID 必须核对客户端实际 ID |
| `APL.Load` | `APL/APL_Loader.lua`、`APL/APL_Importer.lua`、`APL/APL_ImportDecode.lua`、`HGD_StringDecode.lua` | 循环数据装载、导入导出、字符串编解码 | 导入格式变更必须同步 `contracts/apl_schema.md` |
| `HUD` | `HGD_HudModules.lua`、`HGD_Glow.lua`、`Shadow.lua` | HUD 模块与高亮表现 | 只做表现，不算循环 |
| `UI` | `UI.lua`、`HGD_APLEditor.lua`、`HGD_APLUtil.lua` | 主界面、APL 编辑器 | 业务判断不得写进 UI |
| `Compat` | `HGD_Expansion.lua`、`VFCompat.lua`、`HuaGuDuoIDCheck.lua` | 客户端版本识别与 API 差异适配 | **版本分支只允许写在这里**，禁止散落到业务文件 |
| `Healer` | `HGD_HealerCore.lua` | 治疗核心判定 | 仅治疗专精相关改动进这里 |
| `Targeting` | `HGD_BehindFinder.lua` | 背身 / 朝向判定 | 只读世界状态，不改循环 |
| `Profiles` | `HGD_Profiles.lua` | 配置档案与 SavedVariables 结构 | 改结构必须带迁移，老配置只补不改 |
| `TOC` | `HuaGuDuo.toc` | 接口号、版本号、加载顺序 | 新增文件必须同时改 toc；加载顺序不许随意调整 |
| `Libs` | `Libs\**` | 第三方库（LibStub / LibCustomGlow） | **只读，禁止手改**，升级需整份替换并记录版本 |
| `Tools` | `tools\*.js`、`tools\*.lua` | API 校验、事实库构建 | 改动需能复现工具自身输出（产物本地生成，不入库） |
| `Contracts` | `contracts\*.md` | 引擎/UI/APL/遥测接口契约 | 契约先行，代码后行；改接口先改契约 |
| `Textures` | `*.tga` | 素材 | 只增不改名，改图另起新名字 |

## 6. 测试与审核优先于开发

顺序固定：**先定验收标准 → 再写代码 → 再测 → 再评审 → 最后才合并主干**。

- 动手前先写清“怎么算改好了”：哪个客户端、哪个专精、什么操作、看到什么现象。
- 必须实测、不允许“看代码觉得没问题”的范围：
  - `Engine` / `Executor` / `Query` 改动 —— 至少进游戏打一轮木桩，确认不卡动作、不刷错误；
  - `APL_*` 改动 —— 该专精实机跑一轮，确认技能顺序与法术 ID 正确；
  - `TOC` 改动 —— 每个声明过的接口号都要试加载；
  - `Profiles` 结构改动 —— 用旧存档升级一次，确认配置不丢；
  - `Compat` 改动 —— 受影响的每个客户端分支都要加载一次。
- 静态校验优先用现有工具，跑不过不提交：

```powershell
node tools/api_static_check.js      # API 用法静态检查
node tools/build_api_factbase.js --client-dir <客户端根目录>   # 重建 API 事实库（产物本地生成，不入库）
```

- 人工审核只看三件事：改动是否只落在声明模块、是否符合模块约束、旧配置/旧接口是否兼容。
- 审核不通过就重做，不在原提交上叠“修补式提交”糊过去；需要小修用 `git commit --amend`，需要返工就新开干净提交。

## 7. 完成后集中评审：可用性 + 是否合并主干

一批改动做完后集中过一次评审，两个结论都要明确写出来：

1. **是否可用**：按第 6 节验收标准逐条对照，结论只能是“可用 / 不可用 / 仅在 X 客户端可用”，并列出测过的客户端与场景。
2. **是否合并主干**：默认**不合并**。同时满足以下条件才允许合入 `main`：
   - 目标客户端加载正常，实机验证通过；
   - 旧存档升级无丢失；
   - `tools/api_static_check.js` 通过；
   - 已知问题已在提交正文列明且被接受。
3. 评审结论写进提交正文或评审记录，不停留在聊天里。
4. 评审不通过的改动留在本地分支，不合并、不同步客户端目录。

## 8. 底线

- 不提交密钥、账号、个人路径、日志原文。
- 不 `git push --force`、不 `git reset --hard` 覆盖他人改动，不改写已评审的历史。
- 不在 `main` 上直接做未验证的试验；试验先开分支。
- 任何客户端目录被同步覆盖前，先确认该目录没有未入库的改动（`git status` + 与分支快照比对）。
