# M6 修复轮（c029de1 泰坦实测 4 项 + 别名）

| 项目 | 内容 |
| --- | --- |
| 分支 | `m6/hud-spec`（与一键驱散同一 HEAD 交付） |
| 起因 | 泰坦 38002 实测反馈：角标被 ElvUI 小地图吃掉鼠标、Esc 双弹、朗读 missing 统计恒 0、`圣光之锤` 无音频 |
| 影响面 | `UI/UI.lua`（角标层级/默认角落/菜单 Esc）、`UI/Voice.lua`（播放校验）、`tools/gen_voice.py` + `Data/VoiceIndex.lua` + `Media/Voice`（索引与音频）、`tools/check_voice.py`（门禁）、`tools/ui_smoke.lua`（断言） |
| 默认行为 | 角标默认角落改为左上（仅默认值，不改已有存档的合法角落）；朗读仍默认关闭 |

## 1) 角标被 ElvUI 小地图热区遮挡（A1）

**现象**：`IsMouseOver()` 为真但 `OnEnter`/`OnClick` 不触发；把角标拖到左上角即可交互。

**根因**：角标 frame 用的是 `SetFrameStrata("LOW")`，层级低于小地图（ElvUI 的小地图框体在 `MEDIUM`/`HIGH` 一带）。
鼠标事件按"最上层可交互 frame"派发，因此鼠标落在重叠区时事件被小地图接走，角标只拿到 `IsMouseOver` 的几何判断。

**改法**：

1. 角标 `SetFrameStrata("TOOLTIP")` + `SetFrameLevel(100)`——角标是必须能悬停/点击的交互入口，层级必须高于常规 UI 与小地图；
2. 菜单 `TOOLTIP`/level 120、菜单外点击 catcher `TOOLTIP`/level 110——三者同层，用 frameLevel 维持"菜单 > catcher > 角标"的先后；
3. 默认角落 `hudCorner` 由 `BOTTOMRIGHT` 改为 `TOPLEFT`（`applyDefaults`、`applyBadgeCorner`、`openBadgeMenu` 三处回退口径一致）；
4. 拖动/四角吸附逻辑完全不变（`OnDragStart`/`OnDragStop` + `snapBadgeCorner` 仍按松手位置吸附最近角）。

**存档迁移**：只在"非法/缺失"时回落到 `TOPLEFT`；已有存档里合法的 `TOPRIGHT` **不强制改写**（用户自己摆过位置就尊重）。
因此老用户升级后角标仍在右上，需要的话拖到左上即可（松手后自动记忆）；新装用户默认左上，避开小地图热区。

**真机待验（T-A1）**：ElvUI 最小地图布局下，鼠标移到右上角标热区 → 角标淡入、`OnEnter` 生效、左键弹菜单可点；移到左上角同样可交互。

## 2) Esc 关菜单同时弹游戏菜单（A2）

**根因**：原实现是 `EnableKeyboard` + `SetFocus` + `OnKeyDown` 抢键关菜单，同时挂了 `ToggleGameMenu` 后置钩子兜底。
按键被菜单消费后，ESC 绑定仍继续走 `ToggleGameMenu`；此时已经"没有特殊窗口可关"，于是打开游戏菜单 —— 表现为"关一次菜单 + 弹一次游戏菜单"。

**改法（走标准机制）**：

1. 菜单创建时把自己登记进 `UISpecialFrames`（FrameXML 的标准"Esc 可关窗口"数组）；
2. 删掉 `EnableKeyboard`、`OnKeyDown`、`SetFocus` 三道抢键逻辑；
3. 删掉 `ToggleGameMenu` 后置钩子（双弹的根源）；
4. 菜单 `OnHide` 里补收 catcher：标准关窗路径是 `frame:Hide()`，不会走我们自己的 `closeBadgeMenu()`，
   若不补这一步会留下全屏透明 catcher（"点哪都先关一次"）。

**ESC 链路**：Esc → `ToggleGameMenu` → 先执行 `CloseSpecialWindows()`（遍历 `UISpecialFrames` 关掉可见窗口并返回 1）→ 返回非空就不再打开游戏菜单。菜单被关掉且游戏菜单不弹。

**taint 评估**：菜单是普通 `Frame`（无 `SecureActionButtonTemplate`、无受保护属性、无安全模板），
只往普通全局数组 `UISpecialFrames` 插一个字符串名字，不写任何受保护帧、不调用危险 API，不进入受保护执行路径。
此前"不写 `UISpecialFrames`"的顾虑来自受保护的 APL 导入弹窗（`aplDlg`），那个弹窗仍然保持原来的键盘处理方式，未被本改动触碰。

**若 3.3.5 实测仍双弹（降级预案，已记录）**：说明该客户端 `CloseSpecialWindows()` 未覆盖 `UISpecialFrames`。
本包已消除"钩子兜底 + 抢键"这对组合，不会再出现"我们主动多弹一次"；届时最安全的进一步动作是把
菜单的关闭改成"仅由 catcher 点击/菜单项关闭"，不参与 Esc（即 Esc 只弹游戏菜单，菜单留在原地由用户点掉），
避免任何按键层写操作。这属于需要真机确认后再定的取舍，本包先按标准机制交付。

**真机待验（T-A2）**：开菜单按 Esc → 只关菜单、不弹游戏菜单；连按两次 Esc → 第二次才弹游戏菜单；
不出现"界面行为失效"黄字。

## 3) Voice.play 缺文件不计 missing（A3）

**根因**：`V.play` 原来只判 `pcall(PlaySoundFile, path)` 是否抛错。3.3.5 的 `PlaySoundFile` 在文件缺失时是
"正常返回 `willPlay=false`"，`pcall` 依然为 `true` → 既不算 missing 也不报错，QA 侧看到 `noindex` 但 `missing` 恒为 0。

**改法（双门校验）**：

1. **索引校验**：名字必须存在于 `HuaGuDuo.VoiceIndex.names`，哈希必须是合法十六进制串；
2. **返回值校验**：`PlaySoundFile` 的 `willPlay` 显式返回 `false` 视为缺文件（Dialog 不成就回落 Master 再试一次）；
3. 两门任一不过：`stats.missing += 1`、记 `lastMissing/lastMissingAt`、返回 `false`，调用方静默（不刷屏、不打断施法）。

**已知限制（如实记录）**：少数客户端 `PlaySoundFile` 不返回 `willPlay`（返回 nil），此时只能靠索引校验兜底；
索引与磁盘不一致（有索引无文件）在该端仍可能漏计，需靠构建期门禁 `tools/check_voice.py` 保证一一对应。

**回归断言**（`tools/ui_smoke.lua` §7.6）：

| 断言 | 结果 |
| --- | --- |
| 未登记名字 → `missing+1`、返回 false | 通过 |
| 已登记名字 + `PlaySoundFile` 返回 false → `missing+1`、不抛错 | 通过 |
| `PlaySoundFile` 返回 true → `played+1`、`missing` 不变 | 通过 |
| `PlaySoundFile` 抛错 → 静默计入 `missing`，不向上抛 | 通过 |

## 4) `圣光之锤` 等技能缺音频 / 索引不完整（A4）

**根因（两条）**：

1. **治疗系 APL 的技能名整体没进索引**：熊猫人/泰坦治疗 APL 的动作行是 `HealerCore` 在运行期按法术 ID 拼出来的
   （`/cast [@unit] .. names[key]`），APL 文件里没有 `/cast` 字面量，原提取器只扫"行内技能 + 宏内 `/cast`"，
   于是 `圣光闪现`/`治疗祷言`/`治疗链`/`清洁术`/`野性成长` 等**全部漏掉**；
2. **`圣光之锤` 在仓库里没有任何字面量**：它只存在于客户端 DBC（泰坦魔改技能），静态扫描永远扫不到。

**改法**：

1. 提取器（`tools/gen_voice.py`）新增第 3 个输入源：治疗系显示名表 `names = { ... }` / `SName = { ... }`
   （只取表内的字符串值，去等级后缀、去条件括号，术语过滤与原有口径一致）；
2. 新增第 4 个输入源 `tools/voice_extra.txt`：**只存在于客户端 DBC 的技能名**从这里补（当前内容：`圣光之锤`）。
   维护规则写在文件头：QA 实测到 noindex 就往里加一行，重跑 `gen_voice.py`；
3. 重新生成全部缺失音频（`--resume` 只补缺，不动已在包里的文件），并重写 `Data/VoiceIndex.lua`。

**数量与体积（回答"473 名是否需要增加"：需要）**：

| 指标 | 修复前 | 修复后 | 变化 |
| --- | --- | --- | --- |
| 索引技能名 | 473 | **539** | +66（治疗显示名表 +65，手工补充 +1） |
| 音频文件数 | 4257 | **4851** | +594（66 × 3 音色 × 3 音量） |
| 音频总量 | 6.41 MB | **7.31 MB** | +0.90 MB（红线 8MB，余量 0.69MB） |
| 单文件 | ≈1.5KB | 同左 | mp3 / 16kHz 单声道 / 8kbps，去首尾静音 |

体积仍在红线内，因此**不需要**减音色/降码率/按端分包；剩余余量约 0.69MB（约 510 个文件 ≈ 56 个技能名），
下一轮若继续增加技能名逼近 8MB，按以下顺序处理：先降到 6kbps → 再把三档音量合并为运行期增益（需先确认客户端能力）→ 最后才按端分包。

**构建期门禁**（`tools/check_voice.py`，退出码 0/1）：

1. 索引里每个名字 × 3 音色 × 3 音量都必须存在且**非空**（缺一个即失败）；
2. 磁盘上不允许出现索引之外的 mp3（改名残留检测）；
3. 用**与生成器同一套提取器**复算"可推荐技能名"，要求与索引集合完全一致（缺 = noindex，多 = 可清理）；
4. 索引声明的 `files` 必须等于实际 mp3 数；
5. 音频总量 ≤ 8MB。

## 5) `/hgd perf` 别名（QA 请求，非强制）

`/hgd hudstats` 与 `/hgd perf` 等价（同一份只读读数：密度/场景/刷新次数/活跃模块/Frame/布局重算/错误/采样），
帮助与自检列表都收录了 `perf`。

## 6) 真机测试项（离线无法覆盖）

| 编号 | 场景 | 期望 |
| --- | --- | --- |
| T-A1 | ElvUI 小地图在右上角，鼠标移到角标热区 | 角标淡入、悬停提示出现、左键弹出菜单且菜单项可点 |
| T-A2 | 开菜单按 Esc | 只关菜单，不弹游戏菜单；无"界面行为失效" |
| T-A3 | 关朗读后 / 开朗读 | 关闭时零播放；开启时推荐变化读一次，不打断施法 |
| T-A4 | 泰坦端触发 `圣光之锤` 推荐 | 能听到"圣光之锤"语音；`/hgd hudstats` 无误 |
| T-A5 | 老存档（`hudCorner=TOPRIGHT`）升级 | 角标仍在右上（不强改），可拖到左上并记忆 |
| T-A6 | 拖动角标吸附四角 | 吸附正确、箭头朝向仍指屏幕内侧 |

## 7) 变更文件

| 文件 | 变更 |
| --- | --- |
| `UI/UI.lua` | 角标/菜单/catcher 层级 → `TOOLTIP`；默认 `hudCorner=TOPLEFT`；Esc 改 `UISpecialFrames` 并删抢键与 `ToggleGameMenu` 钩子；`OnHide` 收 catcher；`/hgd perf` 别名 |
| `UI/Voice.lua` | `V.play` 双门校验（索引 + `willPlay` 返回值），缺文件计 `missing` 并静默 |
| `tools/gen_voice.py` | 新增 `names/SName` 显示名表提取、`tools/voice_extra.txt` 补充名单 |
| `tools/voice_extra.txt` | 新增（客户端专有技能名补充，当前 `圣光之锤`） |
| `Data/VoiceIndex.lua` | 由生成器重写：473 → 539 名 |
| `Media/Voice/**` | 新增 594 个 mp3（总计 4851 个 / 7.31MB） |
| `docs/qa/voice_manifest.txt` | 由生成器重写（文件数/体积/参数） |
| `tools/check_voice.py` | 新增"可推荐技能名 ↔ 索引"完整性对拍、空文件检测、`files` 声明一致性 |
| `tools/ui_smoke.lua` | 新增 6 条角标层级/菜单 Esc/存档迁移断言、4 条朗读缺文件统计断言、`perf` 子命令 |

## 8) 5ff3e3a 复验（施法条填充 / 伪 action 图标 / 性能基线）

### 8.1 施法条填充"未见填充"——结论：填充逻辑无缺陷，是整条 HUD 的非战斗渐隐口径

**离线复现**（`tools/ui_smoke.lua`，用 `Compat.CastInfo` 打桩 + 直接驱动 `UI.updateResBars()`，不依赖 OnUpdate 计时）：

| 场景 | 期望 | 实际（门禁每档都跑） |
| --- | --- | --- |
| 开始施法（愈合，进度 50%） | 填充可见且 >0，宽度 = 轨道宽 × 进度 | 通过 |
| 施法结束（CastInfo 空） | 填充隐藏且宽度归零 | 通过 |
| 再次开始施法 | 填充恢复 | 通过 |
| 施法中被打断（CastInfo 空） | 填充清零隐藏 | 通过 |
| `hideHud=true` | 调度层关闭施法条模块（`castOn=false`），隐藏态不绘制 | 通过 |

**"看不到"的真实原因**：非战斗且鼠标不在 HUD 上时，`hudFade`（默认开启）把**整条**信息带（含施法条）alpha 平滑降到 0，
填充其实一直在画。同一次冒烟里的三条口径证据：

1. 非战斗 + 未悬停 → 整条 `alpha=0`，但填充有效宽 > 0（肉眼不可见，`/hgd cast` 会打印 `>> 整条 HUD 当前 alpha=0`）；
2. 鼠标悬停 HUD 热区 → `alpha=1`，填充 > 0，可见；
3. 战斗中（`InCombatLockdown()`）→ `alpha=1`，填充 > 0，可见。

因此**不改渐隐行为**（该渐隐是 2026-12-29 用户点名的需求：非战斗不占视觉），只做两件事把口径钉死：

- `updateResBars` 的两条隐藏分支（调度关闭 / 读条结束 / 中断）在 `Hide()` 之外把填充**宽度清零**，
  避免"隐藏了但 `GetWidth()` 还是上一拍的值"造成误判；
- 新增 `/hgd cast` 只读诊断：面板显隐 + alpha、`castOn`、`enabled/showIcon/hideHud/hudFade/密度`、
  `CastInfo`/`ChannelInfo` 四元组、轨道/填充有效宽/文本——真机一条命令即可区分"逻辑没画"和"整条不可见"。

**QA 应显示场景（任一条满足即可见填充）**：

1. **战斗中**（木桩/副本读条任意技能）——施法条在底部横条上按进度填充，中央显示剩余秒数；
2. 非战斗时**把鼠标停在信息带上**（HUD 热区，含 3 个槽位与上下功能带）——整条淡入到 alpha=1；
3. 设置页关闭「非战斗渐隐」（`hudFade=false`）→ 常显；
4. 同时满足 `enabled=true`、`showIcon=true`、`hideHud=false`（`/hgd cast` 会逐项打印）。

**观察提示**：填充以轨道**中心**为锚点左右对称生长（不是从左边缘拉起），读条刚开始的几帧只是一条居中的短亮条；
自疗读条若发生在非战斗且鼠标不在 HUD 上，按设计整条渐隐，此时请先用 `/hgd cast` 看 `alpha` 再判定。

**不复现路径（设计行为，不是缺陷）**：非战斗 + 鼠标不在 HUD 上 + `hudFade` 开 → 整条 alpha=0；
`hideHud=true` 或 `enabled=false` / `showIcon=false` → 整条 HUD 隐藏（`/hgd cast` 显示 `施法条开关=关`）。

### 8.2 推荐条目 `8080002/8280000` 显示资源图标——结论：真实映射缺陷，已修

**根因**：治疗 APL 的「单位宏」行用合成动作 ID（`initializedId + 序号`，均 ≥ 8000000，见 `APL/titan/APL_RestoDruid.lua`
的 `addUnitMacro`）。`UI.updateDisplay` 原先把任何非负 ID 都送进 `Engine.resolveID` → `Compat.SpellName/SpellTexture`：
`resolveID` 对 ≥8000000 原样返回，名字能解析出真实技能（如「生命绽放」），但 `SpellTexture(伪ID)` 在本端返回占位/资源图标——
于是出现"名字对、图标错"。这类行的图标权威来源是 `ActionList` 行[4]（生成期 `GetSpellTexture(spellId)` 的结果），
也就是 `Executor.lastIcon`，与负 ID 宏行完全同口径。

**改法**：`UI.lua` 图标分支改为 `elseif not isNeg and spellID < 8000000 then`——只对真实技能 ID 做名字/贴图桥，
合成 ID 直接落到 `Executor.lastIcon`；真实技能 ID 的解析路径与优先级完全不变。

**断言**（`tools/ui_smoke.lua`）：① 伪 ID（8080002）图标 = APL 行图标（`Spell_Nature_Regrowth`），即使
`Compat.SpellTexture(8080002)` 返回占位图也不采用；② 真实 ID（133）仍按 `SpellTexture` 解析（未被改坏）。

### 8.3 `/hgd perf` 基线

斜杠冒烟列表已含 `perf` 与新增的 `cast`，本轮门禁在 5 档 TOC（兜底 + Wrath/Mists/TBC/Vanilla）与包内复跑里各执行一次，
`/hgd perf`（= `hudstats`）读数均为 0 错误（例：`刷新=8 应用=2 跳过=0 布局=5 采样=2 临时提示=0 错误=0`）。

### 8.4 本轮变更文件

| 文件 | 变更 |
| --- | --- |
| `UI/UI.lua` | 施法条隐藏分支清零填充宽度；导出 `UI.updateResBars`/`UI.hudCast`；新增 `/hgd cast` 诊断；合成 ID（≥8000000）图标改取 `Executor.lastIcon` |
| `tools/ui_smoke.lua` | 新增 13 条断言（施法填充 8 + 渐隐口径证据 3 + 伪 action 图标 2），并把 `cast` 纳入斜杠冒烟列表 |

### 8.5 真机待验（离线无法覆盖）

| 编号 | 场景 | 期望 |
| --- | --- | --- |
| T-B1 | 战斗中读条（愈合/寒冰箭等） | 底部横条按进度填充、剩余秒数递减、结束即消失 |
| T-B2 | 非战斗自疗读条（鼠标不在 HUD 上） | 整条渐隐（设计行为）；`/hgd cast` 打印 `alpha=0` 与 `>> 整条 HUD 当前 alpha=0` |
| T-B3 | 非战斗把鼠标移到 HUD 上再读条 | 整条淡入，填充可见 |
| T-B4 | 治疗专精（恢复德）推荐到合成行（生命绽放等） | 图标为技能图标，不再是资源/问号图标 |

## 9. M6 实机复验清单：香草连击点 7 项（`audit/apl-bugs` 合入后）

香草猫德 + 三系盗贼的连击点读取已由 `UnitPower(unit, 4)`（经典端恒 0）改为 `GetComboPoints`
（新旧签名各试一次，`pcall` 兜底，最后退回 `UnitPower`）。离线只能证明"调用不抛错、桩内取点正确"，
**真机取点与"满星打终结技"的决策必须实机复验**。判据来源：`AUDIT_REPORT.md` §8.5 / §9.6。

| # | 端 / 专精 | 复验动作 | 通过判据 |
| --- | --- | --- | --- |
| 1 | vanilla 猫德 | 木桩连打 2 分钟，观察攒星→终结 | 5 星时推荐割裂 / 凶猛撕咬；**不出现**"满星仍推撕碎" |
| 2 | vanilla 战斗贼 | 同上 | 切割断档前推荐切割；5 星推荐刺骨 |
| 3 | vanilla 敏锐贼 | 同上 | 5 星推荐刺骨 / 割裂；不重复刷切割 |
| 4 | vanilla 毁伤贼 | 同上 | 5 星推荐毒伤 / 割裂 |
| 5 | vanilla 猫德 / 盗贼 | 多目标切换（tab） | 切目标后连击点立即归零重算，不沿用旧点数 |
| 6 | vanilla 猫德 | `/hgd` 诊断 | 不再报 `Engine.getEnergy` 相关错误 |
| 7 | 四端回归 | 副本 BOSS 战 1 次 | 推荐不抖动、不断档，与木桩表现一致 |

配套记录项（**不为凑数改行为**）：

1. **治疗 APL 超契约 64 行**：16 个文件（最大 `APL/tbc/APL_HolyPriest.lua` 523 行），拆表即改语义，
   本轮保持例外，待契约按角色分类裁决（`AUDIT_REPORT.md` §9.2）。
2. **vanilla 近战射程门未覆盖**：`APL/vanilla/` 20 个 APL 均未加 `U.rangeGuard`，审计 `MELEE` 表未登记 vanilla，
   `@RANGE` 在香草档不生效；"四端 @RANGE 0"只代表 mop/tbc。补不补需先定香草推荐口径并避开 R1 冻结项
   （`AUDIT_REPORT.md` §9.14 ④）。
3. **R1 冻结单点偏离**：仅 `APL/vanilla/APL_RetPaladin.lua` 解冻（31801 → 行内命令圣印行归一），
   其余 15 个 R1 文件未动，需评审单独确认（`AUDIT_REPORT.md` §9.13）。

## 10. 施法条只读调试入口（QA 四轮无法制造真实读条后的补充）

背景：QA 在真机上按键绑定、鼠标点动作条、剪贴板 `/cast` 都拿不到真实读条（`/hgd cast` 的
`读条=nil`），施法条始终没有现场证据。为此在 **`UI` 调试路径** 增加只读预览，不改正常链路：

| 入口 | 行为 |
| --- | --- |
| `UI.hudCast:preview(name, dur)` | 用与真实读条**同一套** `castTrack/castFill/castText`，按 `GetTime()` 从 0→`dur` 驱动填充（0%→100%），到时自动归零并隐藏；`preview(nil)` 或 `preview(name, 0)` 立即清零（中途调用即模拟中断）；返回 `true/false` |
| `UI.hudCast.previewInfo()` | 只读返回 `name, dur, remain`；未在预览时返回 `nil` |
| `/hgd debugcast <技能名> <秒>` | 聊天输入启动预览（例：`/hgd debugcast 愈合 2.5`），并提示看不到时的排查命令 |
| `/hgd debugcast stop` | 立即清零并隐藏（等价 `preview(nil)`） |
| `/hgd cast` | 预览进行中额外打印 `调试预览: <名字> 剩余=x/y s`，不影响原有面板/开关/元组/填充读数 |

约束（已按此实现，勿扩展）：

- **不伪造 `UNIT_SPELLCAST_*` 事件**，不写 `CastInfo/ChannelInfo`，预览仅在 `updateResBars` 内覆盖显示；
  预览结束后下一拍自动回到真实读条路径（真实读条期间预览只覆盖画面，不改变任何施法状态）。
- **不碰安全按钮 / Executor / APL**：无 `SecureActionButtonTemplate` 调用、无推荐求值改动。
- 显示条件与真实施法条完全一致：面板已显示、`castOn=true`（`/hgd cast` 的“施法条开关=开”）、
  整条 HUD 的 `alpha>0`（非战斗渐隐时仍需鼠标悬停或战斗中，或关闭 `hudFade`）。

QA 取现场证据的建议步骤：

1. 战斗中（木桩）或先把鼠标停到 HUD 上（或设置页关闭「非战斗渐隐」）；
2. 聊天输入 `/hgd debugcast 愈合 2.5` → 底部横条应从中心向两侧长到满格，中央倒计时 2.5→0.0，结束自动消失；
3. 再输入 `/hgd debugcast 愈合 5`，中途 `/hgd debugcast stop` → 填充立即归零并隐藏（模拟中断）；
4. 任何时候输入 `/hgd cast`：`调试预览: … 剩余=…` 出现即说明预览态生效；`alpha=0.00` 时按提示悬停/战斗再看。

`tools/ui_smoke.lua` 新增 21 条断言：预览启动返回 true、0.5s/2s = 轨道宽×25%、1.5s/2s 增长到 75%、
倒计时文本可见、到时归零隐藏并清空状态、`preview(nil)` 立即清零、重启恢复、**预览清理后正常读条仍按
`CastInfo` 填充 50%**、`/hgd cast` 可执行且含“施法条/填充”、`/hgd debugcast` 输出“调试预览”并产生填充、
预览中 `/hgd cast` 打印“调试预览”、`debugcast stop` 输出“已停止”且清零。
四端 UI 冒烟读数：383 / 383 / 383 / 384（兜底 + Wrath/Mists/TBC/Vanilla 为 383/383/383/384/383）。

## 11. 历史槽残留（QA 71b7d67：`BAND hist=1 1:-:0.54`）

**定位结论**：`bandApply` 的“有内容”判定（`e.id and e.id ~= 0 and e.tex`）本身没有失效，
空槽分支也确实会 `SetAlpha(0)` + 清贴图；残留出在**清历史的三条路径只清数据、不重绘**：

| 路径 | 原实现 | 后果 |
| --- | --- | --- |
| 脱战/换目标（`HudManager.onScene`） | `hist={}; chain={}; lastDisp.id=-1` | `band` 与槽 frame 保持上一拍，`bandApply` 要等下一拍 `updateDisplay` |
| 切换专精 | 同上 | 同上 |
| 面板隐藏（`hideHud`/关技能带/关总开关） | 只 `panel:Hide()`，`resTicker` 停转 | 隐藏期间不会再重绘，槽 frame 的 `alpha=0.54` 与贴图原样留在内存/重显首帧 |

因此出现“历史已清（`hist=1→0`、`band[1]=nil`）但左槽 frame 仍是 `0.54`”的读数；
QA 的 `1:-:0.54` 正是“槽 1、无可显示内容、整槽 alpha 0.54”。

**修复**（`UI/UI.lua`，只动表现层清理，不改推荐/执行器）：

- 新增 `bandClearSlot(f)`：`_id/_target/_alpha` 置空、`SetAlpha(0)`、贴图 `SetAlpha(0)+SetTexture(nil)+Hide()`，
  任何 `id=nil/0` 或 `tex=nil` 的槽（含 `hist=1`）都走这里。
- 新增 `bandResetHistory()`：清 `hist/chain/chainAt/band` 与 `lastDisp.id/tex` 后**同拍** `bandApply()`；
  `HudManager.onScene`（脱战/换目标）与切专精统一改走它。
- `bandApply()` 增加隐藏态守卫：面板不可见时一律清空所有槽，不再保留 alpha/贴图。
- 面板 `OnHide` 立即清槽，`OnShow` 按 `band` 数据整体重绘（不会出现“重显后空一拍”）。
- 只读导出 `UI.hudBand.resetHistory()` 供冒烟复现“清历史”路径。

**冒烟新增 9 条断言**（`tools/ui_smoke.lua`）：`hist=1 id=nil` → alpha=0 且贴图清空隐藏；`hist=0` → alpha=0 无贴图；
有内容 → 按距离公式 0.54 且贴图可见；`resetHistory()` 后历史/后继链为 0 且所有槽 alpha=0、贴图清空（同一拍，不等下一帧）；
面板隐藏时 `band.apply()` 不保留任何槽 alpha。四端读数：**392 / 392 / 392 / 393**（原 383/384）。
