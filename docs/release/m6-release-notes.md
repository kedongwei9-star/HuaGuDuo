# HuaGuDuo 5.0.0 发布说明（单包多端 · 最终版）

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
| 音频 | 4851 个 mp3（3 音色 × 3 音量 × 539 个技能名），7.31 MB |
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
- **技能朗读**：3 音色 × 3 音量，推荐变化才读、≥0.5s 节流，缺音频静默跳过并计数。
- **命令**：`/hgd`（主界面）、`/hgd diag`、`/hgd dispel`、`/hgd cast`、`/hgd hudstats`（别名 `/hgd perf`）。

## 3. 已知限制（发布前明确）

| 项 | 说明 |
| --- | --- |
| 经典旧世无治疗循环数据 | 该端一键驱散不激活（数据边界，非缺陷） |
| 无施放前视线/距离 API | 超距/卡视野只能在施放时由宏条件过滤，表现为"按了没反应" |
| Esc 关菜单 | 已用 `UISpecialFrames`；个别客户端 FrameXML 差异仍可能同时弹出游戏菜单 |
| 语音音色 | 离线合成（espeak-ng），机械感明显；音频余量 0.69 MB（红线 8 MB） |
| 施法条"看不见填充" | 多为 `hudFade` 非战斗渐隐所致（整条 HUD 淡至 0）；`/hgd cast` 可复核，或关「非战斗渐隐」观察 |

## 4. 本版变更（相对上一轮包）

- 集成 `audit/apl-bugs`（26 个提交）到主线：`tools/` 完整化、`Core/Executor.lua` 去 BOM（`bom=0`）、
  `tools/__pycache__` 清理并纳入 `.gitignore`。
- readiness 整改：发行包白名单新增根级合规物 `LICENSE`、`THIRD_PARTY_NOTICES.md`
  （此前只留在仓库与发布页，登记为 M5-R4 遗留项）。
- 发布文档：兼容矩阵补 M6 集成读数、回滚文档补 M6 之后的回滚点、新增本说明。

## 5. 升级与回滚

- 升级：直接覆盖安装目录即可；旧存档（含经典旧世 `LianYunDB`）自动迁移，`showName/showBorder/alpha/hud/skin` 等废弃键幂等清理。
- 回滚：使用 `rollback/HuaGuDuo-4.9.0-rollback.zip`（143 文件，sha256 `93bf2f49…30aee26`），
  或只关功能（`hudFade=false` / `dispelEnabled=false` / 删除四个 flavor TOC 只留兜底）。详见 `m5-rollback-drill.md` §5。
