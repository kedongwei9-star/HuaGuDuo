# SETTINGS-6PAGE REPORT（HuaGuDuo 5.0.0 · feat/settings-6page）

| 项 | 值 |
| --- | --- |
| 基线 | `fix-overview-5.0.0.bundle`，HEAD `c04a3f1`（已含 78 键注册表 / `UI.ctl` / showPage 4 帧修复 / `/hgd voice` / 音色元数据单一来源） |
| 分支 | `feat/settings-6page`（不合并 main、不推送、不发布、不打 tag） |
| 提交 | `57335ff` 音色元数据与未安装显式禁用；`ff4f05b` 六页设置面板；`cd74dd9` 冒烟/契约/音色包文档；`74defeb` 重建页面时收起语音下拉；`7791765` 质检 F1–F7 修复；`c11b8d6` 深度质检 P3-01~04 收口；`163adfe`/`3e2bda9` 复验收口 12.14/12.15b（本报告与契约同步更新） |
| 结论 | 六页面板与语音下拉/试听已落地，离线冒烟四端全绿；**门禁总体 rc=1**，原因与基线完全一致（vanilla 逐拍 diff=24），不得表述为"门禁通过" |

---

## 1. 交付范围（已实现 / 未实现 / 未实测）

### 1.1 页面与导航

| 需求 | 状态 | 位置 / 证据 |
| --- | --- | --- |
| 左侧 6 页：常用、循环与推荐、HUD 显示、语音播报、治疗与驱散、高级与诊断 | 已实现 | `UI/Settings6.lua` `PAGES`；左导航按钮宽 120px（容器 132px 含内边距，落在 120–140 区间） |
| 右侧内容可滚动、顶部搜索框、每页分区卡片、最多两级、不嵌套页签 | 已实现 | `ScrollFrame` + 滑条 + 滚轮；`beginCard/endCard` 分区；无嵌套页签 |
| 常用：默认置顶 10 个高频项 | 已实现 | `DEFAULT_PINS` 与任务清单逐项一致（启用/APL/HUD 显隐/语音开关/试听/导入/导出/驱散/分区重置/重载） |
| 置顶可增删改，存 `db.ui.pinned` | 已实现 | `S6.addPin/removePin/movePin/renamePin`；管理态「改/↑/↓/✕」 |
| 空状态有引导 | 已实现 | 清空置顶后卡片显示引导文案 + 「恢复默认置顶」 |
| 搜索中文/英文/拼音首字母，跳转并高亮 | 已实现 | `S6.search/jump`；行文案带拼音首字母关键词；命中行高亮纹理 |
| 循环与推荐：APL 池/专精、导入/导出、自定义技能、爆发三开关、AOE、推荐模式 | 已实现 | APL 选择/导入/自定义技能复用经典面板弹窗（同一份数据与校验）；设置串导入/导出为新面板弹窗；`targetMode/autoRacial/autoTrinket/autoPotion/disableAOE` |
| HUD 显示：启用、槽位、缩放、位置/角标、渐隐、战斗中隐藏、透明度、锁定、GCD 圈、低血提示 | 已实现（槽位/低血为只读说明） | `showIcon/scale/hudSideScale/hudCorner/hudFade/hideInCombat/hudAlpha/lockPos/showCD`；「槽位=3 槽固定」「低血提示=常开」为信息行（无对应可配键，不伪造开关） |
| 语音播报：启用、分组音色下拉、试听、试听全部、停止、音量三档、示例文本、安装状态 | 已实现 | `buildVoicePage`；下拉按 `voiceGroups` 分组，每项显示 `[阵营·风格] 已安装/未安装` |
| 语音：缺失或未安装显式提示并禁用试听，绝不静默回落 | 已实现 | `S6.set("ttsVoice")` 拒绝未安装；`Voice.preview/play` 显式失败 + `stats.badPreset/uninstalled` |
| 治疗与驱散：非治疗专精显示说明/置灰 | 已实现 | `Dispel.IsHealerAPL` 判定；非治疗显示黄色说明并只读展示固定策略 |
| 驱散开关、目标模式、优先级、战斗中行为 | 部分实现（只读） | 开关可配；**目标模式/优先级是 `Dispel.Candidates` 的固定策略**，本轮只做只读展示，改成可配等于改驱散逻辑，未做 |
| 高级与诊断：性能档、调试日志、诊断页、迁移状态、版本/关于、恢复默认（分区+全量二次确认）、经典入口 | 已实现 | `perfTier`→既有 `throttleInterval`；`debugPower/debugMT`；`/hgd diag`、`/hgd hudstats`；`UI.CONFIG_VERSION` 只读对比；分区/全量重置；经典入口 |
| 治疗阈值滑块 | 已实现（仅治疗专精显示） | 写入后调 `APL.applyThresholds`，即时回灌；非治疗不渲染滑块 |

### 1.2 交互与兼容

| 需求 | 状态 | 说明 |
| --- | --- | --- |
| 旧 db 键保留、不升 `CONFIG_VERSION` | 已实现 | 旧键一字未删；`CONFIG_VERSION` 仍为 30；新增键仅 `ui/hudAlpha/hideInCombat/perfTier` |
| 沿用 `UI.SETTINGS.keys` / `UI.ctl`，新增键只加不改 | 已实现 | 注册表新增 `spage`；新键无 `ctl`（经典面板无控件，`missingCtl=0`） |
| `showPage(1..4)` 映射新页、不错位 | 已实现 | `{1→常用, 2→HUD, 3→循环, 4→治疗}`；`showPageClassic` 保留经典页签 |
| 即时生效 | 已实现 | 每个键有 `EFFECT` 出口（缩放/显隐/透明度/角标/键位/驱散/阈值/性能档） |
| 分区重置按注册表逐键清单、不误伤其它页 | 已实现 | `resetPage` 只处理 `spage==n and reset~=false`；冒烟含反向断言 |
| 全量重置二次确认 | 已实现 | `showDialog` 二次确认后 `resetAll` |
| 状态徽标三态 | 已实现 | 开（绿）/关（灰）/不可用（橙，含"已改·默认"文案） |
| 悬浮说明 | 已实现 | 行级 tooltip；固定宽高，不依赖 `GetStringHeight` |
| 键盘导航 | 已实现（面板级） | ↑↓ 翻页/移动搜索结果、Home/End 跳页、Esc 关闭/收起下拉；搜索框内 Enter 跳转 |
| 72%/4K 不溢出 | 已实现（离线口径） | 打开时按 `UIParent` 尺寸自适应缩放（下限 0.6），内容滚动；**视觉未实测** |
| 语音试听 ≤2.5s、面板关闭即停、战斗中不弹 UI、无 taint | 已实现（taint 未实测） | 只 `PlaySoundFile`；`stopPreviewAll` 清"试听全部"排期；全程 pcall |
| `/hgd voice` `/hgd tts` 保留 | 已实现 | 命令表未改；新增 `/hgd classic` |
| 旧面板入口可用、默认新面板、只保留一版 | 已实现 | `/hgd`、角标菜单"设置"默认新面板；`/hgd classic` 或高级页入口打开旧面板；复杂子编辑器（APL 弹窗/爆发策略/治疗逐技能/键位捕捉）仍只在旧面板，未复制逻辑 |
| 不改 APL 推荐逻辑、皮肤、四端实机差异 | 已实现（未改） | `APL/`、`Core/`、`Libs/` 零改动；`git diff --stat` 无相关文件 |

### 1.3 语音音色范围

| 音色 | 分组 | 状态 | 音频 |
| --- | --- | --- | --- |
| `female_calm` 女声沉稳 | 基础·女声 | 完整可用 | 随包（3 音量） |
| `female_bright` 女声明亮 | 基础·女声 | 完整可用 | 随包（3 音量） |
| `male_calm` 男声沉稳 | 基础·男声 | 完整可用 | 随包（3 音量） |
| `alliance_king` 联盟·王者 | 联盟 | 仅元数据 | 不生成、不伪造；试听禁用 |
| `horde_war_song` 部落·战歌 | 部落 | 仅元数据 | 同上 |
| `neutral_time` 中立·时光 | 中立 | 仅元数据 | 同上 |

- 未生成"试点音色"：主包音频已 7.31MB / 红线 8MB，单个音色 ×3 音量约 7.3MB，再加会直接破线；`docs/qa/voice-packs.md` 已写明可选包清单（9 个）与体积/授权边界。
- 授权边界：全部为构建期 espeak-ng→ffmpeg 合成，不使用/克隆暴雪 NPC 或演员声音；命名是风格原型。

### 1.4 质检 F1–F8 修复状态（本轮）

| 编号 | 结论 | 修复内容 / 证据 |
| --- | --- | --- |
| F1 | 已修 | 搜索索引改为加载期一次性建立（6 页名 + 注册表全键 + 全部操作项），行构建只按同 id 更新文案。离线断言：首开（未访问 2–6 页）`searchTotal ≥ 60`、每页 ≥3、`searchDup=0`；修前首开为 5 |
| F2 | 已修 | 页名与同义词覆盖 `语音/yuyin/voice`、`键位/jianwei/keybind`、`治疗/zhiliao/heal`、`驱散/qusan/dispel`、`高级/gaoji/advanced`；逐条断言能命中并跳到对应页 |
| F3 | 已修 | `pageBars` 六页全部登记同一根滑条；切页/重建后重算 `scroll child` 与 `min/max` 范围。断言把视口压到 100 后逐页核对 `range == 内容高 - 视口高`（6/6 页可滚动且一致） |
| F4 | 已修 | 全量重置逐键口径改为“有 `spage` 且未显式 `reset=false`”，补齐 `targetMode`、5 个 `healThreshold`、`debugPower`、`debugMT`、`useDirectDispatch`；断言重置后逐键回默认（debug 键默认缺省=关） |
| F5 | 已修 | 性能档映射收敛到 `UI.perfTierMs` + `UI.normalizePerf`；经典重置后同步 `throttleInterval`；旧档 `0.1/0.05` 归一 `full/0`，`0.06` 识别 `economy`。断言语义见 §12.11 |
| F6 | 已修 | `destroyPage`：解锚 + `Hide` + `SetParent(nil)` 断链，并摘除该页行/信息/置顶/动态搜索项；切页与重建都走它，静态搜索项立即重挂。断言重建后旧页帧 `GetParent()==nil`、`destroyed+1` |
| F7 | 已修 | 切页与 `S6.close` 都显式 `closeVoiceMenu()`，不再依赖 `OnHide` 钩子时机；断言切页/关闭后 `voiceMenuOpen()==false` |
| F8/F10 | 已修 | 报告与交付说明按实际改写：`package.py` 的逐文件清单写在 **zip 同目录**，zip 内**不含**清单；同名 `-SHA256SUMS.txt` 是该清单副本，`.zip.sha256` 才是包体哈希。未再使用“包内清单”表述 |

- F1–F7 均为离线冒烟可复现的代码修复；真机观感/taint/听感仍属 §3.2 未实测。
- F2 只加关键词，不改搜索匹配算法（子串匹配，中文/英文/拼音首字母一视同仁）。

### 1.5 深度质检 P3 收口（本轮）

| 编号 | 结论 | 修复内容 / 证据 |
| --- | --- | --- |
| P3-01 | 已修 | 文档统一为索引实际名称「女声明亮」，旧错误文案已从 `voice-packs.md`/本报告/README/THIRD_PARTY 全部清除（历史说明保留为“旧文案已清除”，不再写回旧名）；冒烟 12.14 同时断言运行期 `voiceLabel.female_bright` 与文档文案一致 |
| P3-02 | 已修 | `UI/UI.lua` 恢复仓库基准 CRLF（`.gitattributes: * -text` 不做转换）。相对基线 `c04a3f1` 的 numstat 从 6370/6281 行压回 **158 增/65 删** 的真实语义改动；新增 `Settings6.lua` 沿用仓库多数派的 LF；冒烟 12.16 断言 CRLF 行数 >6000 且无裸 LF |
| P3-03 | 已修（文档化，不改经典行为） | 新面板「恢复全部默认」= **全部可见设置 39 键 + 置顶**；经典「恢复默认设置」= **30 个用户设置键**（行为一字未改）。新增 `S6.resetScope()` 动态计数；高级页新增「恢复范围」信息行、按钮 tooltip、二次确认框、经典按钮 tooltip 均写明差异；差异恰为 9 键：`targetMode`、5 个 `healThreshold_*`、`debugPower/debugMT`、`useDirectDispatch`。冒烟 12.15 断言 39/30 与差异键集 |
| P3-04 | 已修 | 门禁桩补 `UnitIsDeadOrGhost`（委托 `_G.UnitIsDead`，兼容既有“目标死亡”用例）与 `UnitIsConnected`；`/hgd data` 加入斜杠矩阵，并捕获输出断言“无报错 + 有诊断正文（≥20 字节）”。修前该命令靠缺桩静默失败 |

- P3-03 属于“能安全统一则统一、不能则文档化”的后者：经典面板重置范围由 `e.reset` 标记驱动，
  若扩到 39 键会改变经典行为并影响老用户预期，本轮按任务要求**只文档化**。
- P3-02 只恢复换行符，未改任何语义行；`git diff c04a3f1 -- UI/UI.lua` 现为 158/65。
- 复验补充：12.14 采用“文档不得出现旧字面量”的简单规则，报告只保留“旧文案已清除”的历史说明，
  不再写回旧名；候选包白名单不含 `docs/`，包内按 `docs/qa` 是否存在**显式跳过**文档扫描，
  源码树仍要求 4/4 可读（`3e2bda9`）。
- 12.15b 新增源码级四处口径说明断言：高级页信息行 / 按钮 tooltip / 二次确认框 / 经典 tooltip，
  缺任意一处即失败并列出缺失位置，避免“删掉说明不被抓”。

---

## 2. 测试与门禁（真实 rc，不写成通过）

命令：`bash /home/trae/huaguduo-m6fix-handoff/runner/gates.sh <out> <repo>`，完整日志随交付：`gates-settings6-final.log`；构建产物目录 `/home/trae/hgd-settings6/gates7/`（不随包）。

| 组 | 结果 | rc |
| --- | --- | --- |
| 0 多 TOC 校验 | 5 个 TOC 无缺失/多余/重复，共享段逐行一致 | 0 |
| 1 Lua 语法 | 141 文件，0 error，0 BOM | 0 |
| 2 flavor 层级纪律 | 与基线同口径（直调 617 处，核心层 0） | 0 |
| 3 兼容冒烟四端 | titan 72 / mop 74 / tbc 68 / vanilla 55，全 0 失败 | 0 |
| 4 核心层逐拍 | titan diff=0；mop/tbc/vanilla 无报错 | 0 |
| 5 逐专精逐拍 | titan/mop/tbc diff=0；**vanilla diff=24（与基线相同）** | **1** |
| 6 逐 flavor TOC 逐拍 | 四端对兜底 TOC diff=0；vanilla 对 M3 基线 diff=24 | **1** |
| 7 四套数据同端加载 | 四端与单套 diff=0 | 0 |
| 8 Node 静态 API | 跳过（事实库不入库，按 DEVELOPMENT §6.2） | 未执行 |
| 9 表现层冒烟 | 573/573/573/574/573，全 0 失败（含 F1–F7、P3 与 12.14/12.15b 用例） | 0 |
| 10 白名单打包 + 包内复跑 | 5002 文件 / zip 8752650 字节 / 原始 11699970 字节；包内 UI 冒烟 573/573/573/574（docs 不在包内，12.14 显式跳过），其余全部 0 失败 | 0（vanilla 逐拍 diff=24） |
| 11 预置存档回归 | 576/576/576/577/576，全 0 失败 | 0 |
| **总体** | **rc=1** | **原因：vanilla 逐拍与 M3 基线 diff=24，基线 `gates-final.log` 同样为 24 且总体 rc=1；本轮未改任何 APL/核心文件** |

### 2.1 新增冒烟（`tools/ui_smoke.lua` §12）

- 6 页切换与构建、每页可搜索项 ≥3、可搜索总数 ≥40。
- F1/F2：**首开**（未访问其它页）即 `searchTotal ≥ 60`、每页 ≥3、无重复；中文/英文/拼音同义词逐条命中并跳页。
- F3：视口压到 100 后六页滚动范围逐页等于“内容高 − 视口高”。
- F4：全量重置覆盖 `targetMode`/5 个阈值/`debugPower`/`debugMT`/`useDirectDispatch`。
- F5：经典重置后 `perfTier=full` 且 `throttleInterval=0`；旧档 0.1→full/0、0.06→economy。
- F6/F7：重建销毁旧页帧并计数；切页/关闭面板都收起语音下拉。
- P3：`/hgd data` 无报错且有诊断正文；文档/运行期「女声明亮」一致；新面板 39 键+置顶 vs 经典 30 键
  的范围计数与差异键集；`UI/UI.lua` 维持 CRLF。
- 中文 `启用`、英文 `hud`、拼音 `qiyong` 命中；跳转后 `state.page/highlight` 正确。
- 置顶：默认 10、添加/去重/上移/移除/清空（空状态）/重置恢复 10。
- 分区重置：返回键集 == 注册表 `spage=3` 且 `reset~=false` 的键集；重置 HUD 页后语音/治疗/循环页值保持不变。
- 全量重置：设置键覆盖 >20 项、即时生效、置顶恢复默认、性能档与节流同步回 `full/0`。
- 语音：6 音色位（3 已安装/3 未安装）、6 分组、未安装不可选、未安装试听零播放、存档含未安装音色时 `play` 显式失败、试听全部只排 3 个、停止/面板关闭即停。
- 战斗中隐藏：开启后 `hudShown=false`，脱战恢复。
- `/hgd` 默认新面板、`/hgd classic` 打开旧面板。

### 2.2 负向对照（任务书要求三项）

| 负向 | 断言 |
| --- | --- |
| 旧 `showPage` 错位 | `showPage(2)` 后当前页必须 ≠2（应落在 HUD 页 3）；`showPageClassic(2)` 仍必须显示经典页 2 |
| 重置误伤 | 重置 HUD 页后 `ttsEnabled/ttsVoice/healThreshold_flash/autoRacial` 必须保持原值 |
| 缺失音色静默回落 | 未安装音色 `preview` 必须 false 且零 `PlaySoundFile`；存档写入未安装音色时 `play` 必须 false 且 `badPreset+1` |

---

## 3. 未实现 / 未实测 / 风险

### 3.1 未实现（有意识取舍）

1. **新面板内联键位捕捉**：键位捕捉仍在经典面板（同一份 `db.keybind`/Executor 逻辑），新面板只展示入口，避免复制两套键盘捕获。
2. **爆发策略/治疗逐技能开关/APL 选择与导入**：仍在经典面板弹窗；新面板提供入口。理由：这些是复杂子编辑器，复制会违反"不并行维护两套逻辑"。
3. **驱散目标模式/优先级可配置**：当前只读展示固定策略（坦克 > 治疗/自己 > 目标 > 焦点 > 队员），改配置需改 `Core/Dispel.lua` 语义，超出"只做设置面板"边界。
4. **HUD 槽位数可配**：仍固定 3 槽（信息带设计约束）。
5. **语音"示例文本"可编辑**：客户端不能运行期合成任意文本，示例只展示试听用的代表技能名；不做假的可编辑文本。
6. **3 个新音色位音频**：只有元数据；9 个可选包不在本包，未生成音频（体积红线 + 不伪造素材）。

### 3.2 未实测（离线无法覆盖）

- 四端客户端实机（无客户端环境）：布局手感、字体、4K/72% 实际观感、滚动/拖拽体验。
- 真实音频播放与音量听感；离线桩只验证路径/调用与禁用逻辑。
- 战斗中打开面板/键盘捕获的 taint 与保护帧行为（代码只用普通 Frame/Button 与 pcall，但未实机验证）。
- 木桩/副本 BOSS 战一致性、高频按键不断档：本轮未改推荐/施法链路，仍需实机回归。
- 旧存档升级（真实 WTF）迁移路径：离线预置存档冒烟通过，未做四端真实存档升级。

### 3.3 风险

- 新面板使用 `EnableKeyboard` 做键盘导航；若首开发生在战斗中，`EnableKeyboard` 被 pcall 跳过，本次会话的 ↑↓/Esc 面板级导航不可用（搜索框内仍可用），不产生 taint。
- 新面板与经典面板同时改同一键：以最后一次写入为准，另一面板在下次 OnShow 回填；未做跨面板实时联动。
- 打包体积：新增面板代码约 80KB，未触及 12MB 整包红线。
- F6 切页销毁策略：切页只保留目标页控件，来回切页会重建目标页（设置面板场景开销可接受），
  换来的是不叠层/不积累内存；实机需确认连续快速切页无明显卡顿。

---

## 4. 交付物

| 文件 | 说明 |
| --- | --- |
| `HuaGuDuo-5.0.0-settings6-candidate.zip` | 白名单候选包（含 5 个 TOC、5002 文件、随包音频 7.31MB） |
| `HuaGuDuo-5.0.0-settings6-candidate-SHA256SUMS.txt` | **与 zip 并排**写出的逐文件 sha256 清单（`package.py` 产物，供 `--verify` 对拍）；**zip 内不含任何清单文件** |
| `HuaGuDuo-5.0.0-settings6-candidate.zip.sha256` | 候选包**包体** sha256：`d88f75e486c0709e9134f6c5325faa73df37b036d78ae7934c6b0e9ca844566b` |
| `fix-settings-6page.bundle` | `feat/settings-6page` 分支 git bundle（HEAD 含本报告提交） |
| `SETTINGS-6PAGE-REPORT.md` | 本报告 |

复算：`python3 tools/package.py --verify <zip>`（rc=0，结构/哈希逐条一致）。清单文件
`HuaGuDuo-5.0.0-{SHA256SUMS,MD5SUMS,MANIFEST}.txt` 只写在打包输出目录、与 zip 并排，不随包进入游戏目录。
