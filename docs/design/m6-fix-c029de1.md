# M6 修复轮（c029de1 泰坦实测 + 别名）

> [2026-12-31 音频播报下线] 本文件记录当轮事实；其中音频播报相关的 2 项修复（原 §3/§4）
> 随该功能整体下线而失效，已撤下；其余角标/菜单/性能/循环条目仍然有效。

| 项目 | 内容 |
| --- | --- |
| 分支 | `m6/hud-spec`（与一键驱散同一 HEAD 交付） |
| 起因 | 泰坦 38002 实测反馈：角标被 ElvUI 小地图吃掉鼠标、Esc 双弹 |
| 影响面 | `UI/UI.lua`（角标层级/默认角落/菜单 Esc）、`tools/ui_smoke.lua`（断言） |
| 默认行为 | 角标默认角落改为左上（仅默认值，不改已有存档的合法角落） |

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

## 3)–4) 音频播报相关修复（已随功能下线撤下）

原 §3「播放器缺文件不计统计」与 §4「部分技能名缺音频/索引不完整」两项修复针对音频播报子系统；
该子系统已于 2026-12-31 整体删除，故本节内容撤下（历史可回溯 `dc6c070` 的本文件）。

## 5) `/hgd perf` 别名（QA 请求，非强制）

`/hgd hudstats` 与 `/hgd perf` 等价（同一份只读读数：密度/场景/刷新次数/活跃模块/Frame/布局重算/错误/采样），
帮助与自检列表都收录了 `perf`。

## 6) 真机测试项（离线无法覆盖）

| 编号 | 场景 | 期望 |
| --- | --- | --- |
| T-A1 | ElvUI 小地图在右上角，鼠标移到角标热区 | 角标淡入、悬停提示出现、左键弹出菜单且菜单项可点 |
| T-A2 | 开菜单按 Esc | 只关菜单，不弹游戏菜单；无"界面行为失效" |
| T-A4 | 泰坦端触发 `圣光之锤` 推荐 | 能听到"圣光之锤"语音；`/hgd hudstats` 无误 |
| T-A5 | 老存档（`hudCorner=TOPRIGHT`）升级 | 角标仍在右上（不强改），可拖到左上并记忆 |
| T-A6 | 拖动角标吸附四角 | 吸附正确、箭头朝向仍指屏幕内侧 |

## 7) 变更文件

| 文件 | 变更 |
| --- | --- |
| `UI/UI.lua` | 角标/菜单/catcher 层级 → `TOOLTIP`；默认 `hudCorner=TOPLEFT`；Esc 改 `UISpecialFrames` 并删抢键与 `ToggleGameMenu` 钩子；`OnHide` 收 catcher；`/hgd perf` 别名 |
| `tools/ui_smoke.lua` | 新增 6 条角标层级/菜单 Esc/存档迁移断言、`perf` 子命令 |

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
