# HuaGuDuo 5.0.0 发布说明（单包多端 · 最终版）

> [2026-12-31 音频播报下线] 本文件已删去音频播报相关的三条条目（包体音频行、播报能力、
> 声线已知限制）。主包不再分发音频：当前候选包 **150 文件 / 1.04 MB**（原 5005 文件 / 8.76 MB），
> 见 §7。历史数字保留在 §1/§6 以免篡改发布记录。

> 一份安装包，四个客户端。解压后把唯一顶层目录 `HuaGuDuo/` 放进
> `World of Warcraft/_classic_era_/Interface/AddOns/`（或 `_anniversary_` / `_classic_titan_` / `_classic_`），
> 重载界面（`/reload`），用 `/hgd` 打开主界面。
>
> 只提示、不代打：所有技能施放都由玩家按键触发，插件只给"下一个该按什么"。

## 1. 本次交付内容

| 项 | 值 |
| --- | --- |
| 版本 | `5.0.0`（TOC `## Version` 与包名一致，五个 TOC 全同版本） |
| 安装包 | `HuaGuDuo-5.0.0.zip`，**5005 文件** |
| 组成 | 5 个 TOC + `Core/ APL/ UI/ Data/ Media/ Libs/` + 根级合规物 `LICENSE`、`THIRD_PARTY_NOTICES.md` |
| 不含 | `docs/` `tools/` `contracts/` `.git/` `*.ps1` `*.json`（构建与文档不进发行包） |
| 校验 | 包内自带 `HuaGuDuo-5.0.0-SHA256SUMS.txt`（5005 行）、`MD5SUMS`、`MANIFEST`；解压后在 `HuaGuDuo/` 内 `sha256sum -c` 即可复算 |

## 2. 主要能力

- **四端适配**：`HuaGuDuo_Vanilla(11509)` / `_TBC(20506)` / `_Wrath(38002)` / `_Mists(50504)` + 兜底 `HuaGuDuo.toc`；
  每端只加载本端 APL 池，兜底 TOC 为四端全量（识别失败时功能不丢，只多一点体积）。
- **技能循环提示**：111 专精 / 1998 拍离线回归与 4.9.0 逐拍一致（diff=0）。
- **HUD 极简**：3 槽横向信息带（左=刚释放、中=当前、右=下一个）+ `hudSideScale`、`hudDensity`/`hudAutoAdapt`、
  `hudFade` 非战斗渐隐、`hideHud` 只隐显示不影响推荐、空槽不残留、角标五项菜单（默认左上、悬停显形、战斗中不响应鼠标）。
- **治疗一键驱散**（`dispelEnabled`，**默认关闭**）：仅治疗专精；四端法术矩阵；坦克 > 治疗 > 其他；
  GUID 去重、施放后 1.5s 不重复；经受信任按钮片段施放，不碰受保护帧。关闭时零行为变化。
- **命令**：`/hgd`（主界面）、`/hgd diag`、`/hgd dispel`、`/hgd cast`、`/hgd hudstats`（别名 `/hgd perf`）。

## 3. 已知限制（发布前明确）

| 项 | 说明 |
| --- | --- |
| 经典旧世无治疗循环数据 | 该端一键驱散不激活（数据边界，非缺陷） |
| 无施放前视线/距离 API | 超距/卡视野只能在施放时由宏条件过滤，表现为"按了没反应" |
| Esc 关菜单 | 已用 `UISpecialFrames`；个别客户端 FrameXML 差异仍可能同时弹出游戏菜单 |
| 施法条"看不见填充" | 多为 `hudFade` 非战斗渐隐所致（整条 HUD 淡至 0）；`/hgd cast` 可复核，或关「非战斗渐隐」观察 |

## 4. 本版变更（相对上一轮包）

- 集成 `audit/apl-bugs`（26 个提交）到主线：`tools/` 完整化、`Core/Executor.lua` 去 BOM（`bom=0`）、
  `tools/__pycache__` 清理并纳入 `.gitignore`。
- readiness 整改：发行包白名单新增根级合规物 `LICENSE`、`THIRD_PARTY_NOTICES.md`
  （此前只留在仓库与发布页，登记为 M5-R4 遗留项）。
- 发布文档：兼容矩阵补 M6 集成读数、回滚文档补 M6 之后的回滚点、新增本说明。

## 5. 升级与回滚

- 升级：直接覆盖安装目录即可；旧存档（含经典旧世 `LianYunDB`）自动迁移，`showName/showBorder/alpha/hud/skin` 等废弃键幂等清理。
- **升级到含数据审计修复的版本时（泰坦神圣牧师必读）**：单位宏行 ID 的分配顺序由"哈希序"改为固定顺序，
  按行 ID 保存的治疗单位宏开关**不会丢，但含义可能变** —— 升级后请进 `/hgd` → 技能开关页复核该专精的行开关。
  旧顺序本身每次登录都在变（两进程仅 13% 一致），**无法自动迁移**；完整说明见
  `docs/qa/apl-data-audit-5.0.0.md` §3。
- 回滚：使用 `rollback/HuaGuDuo-4.9.0-rollback.zip`（143 文件，sha256 `93bf2f49…30aee26`），
  或只关功能（`hudFade=false` / `dispelEnabled=false` / 删除四个 flavor TOC 只留兜底）。详见 `m5-rollback-drill.md` §5。

## 6. 候选包（`integration/5.0.0-fixes`，**未发布**）

> 本节记录的是**候选包**，不是已发布版本；正式包仍是 §1 的 `HuaGuDuo-5.0.0.zip`（5005 文件，未被替换）。

| 项 | 值 |
| --- | --- |
| 来源 | `integration/5.0.0-fixes` = `ff58b02` + 数据审计修复（A1–A9）+ HUD P0 五项 |
| R1 冻结文件 | 4 个已批准（A3/A7/A6），记录见 `docs/design/rfc-r1-frozen-apl-2026-12-30.md`；**批准 ≠ 已发布** |
| 存档语义变化 | 仅 A8（神牧单位宏行 ID），迁移说明见 `docs/qa/apl-data-audit-5.0.0.md` §3 |
| 候选包 | `HuaGuDuo-5.0.0.zip`：**5004 文件** / 原始 11 614 593 字节 / zip **8 724 140** 字节 / sha256 `2ecba45132db9b70d918f039ab8fcb234cb51161216ad09df4be6bf7e77044f5` |
| 校验 | `python3 tools/package.py --verify` 通过（结构、逐文件哈希） |
| 门禁 | 12 组 rc=1，唯一失败项为 A3 意图内 11 拍（`MAGE:FROST 07..17`）；其余全组通过 |
| 未做 | 四端真机冒烟；Node 静态 API = **N/A-未构建**（事实库 `api_facts.json` 是构建产物、不入库；缺库时脚本以退出码 3 显式报 N/A，不打印"通过"） |
| 未发布声明 | 未合并 `main`、未打 tag、未推远端、未替换正式包、未对外发布 |

> Node 静态 API 的 N/A 口径：`tools/api_static_check.js` 缺事实库时输出 `N/A-未构建` 并 `exit 3`；
> `tools/gates.sh` 第 8 组把 3 记为「显式 N/A」（不计通过/失败，`SUMMARY.txt` 单独计数）。
> 需要真实结论时先建库：`node tools/build_api_factbase.js --client-dir "<WoW 安装目录>\_classic_titan_"`，
> 再跑 `node tools/api_static_check.js`（或 `--facts <path>`）。**不伪造事实库、不入库空 JSON。**


## 7. 本轮候选包（`refactor/remove-voice`，**未发布**）

| 项 | 值 |
| --- | --- |
| 基线 | `fix/version-isolation`（`dc6c070`）新建分支 `refactor/remove-voice`；未合并 main、未推送 |
| 变更 | 整体删除音频播报：音频目录（约 4851 个文件）、索引表、播放器模块、播报键/命令/面板页（六页→五页） |
| 候选包 | `HuaGuDuo-5.0.0-candidate.zip`：**150 文件** / 原始 3 980 656 字节 / zip **1 085 293** 字节 / sha256 `477f8d2219c14e3860bd7aabb3dc022fadd7747cf52d9c9289c84563bf99caff` |
| 体积对照 | zip 8.76 MB → **1.04 MB**（−88%）；包内音频文件与播报模块均为 0 |
| 校验 | `python3 tools/package.py --verify` 通过；`tools/check_audio_removed.py` 正向 + 5 条负向对照全过 |