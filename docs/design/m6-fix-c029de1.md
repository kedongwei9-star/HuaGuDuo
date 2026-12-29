# M6 修复轮（c029de1 / 51eba78 泰坦实测 5 项 + 别名）

| 项目 | 内容 |
| --- | --- |
| 分支 | `m6/hud-spec`（与一键驱散同一 HEAD 交付） |
| 起因 | 泰坦 38002 实测反馈：角标被 ElvUI 小地图吃掉鼠标、Esc 双弹、朗读 missing 统计恒 0、`圣光之锤` 无音频、空历史槽残留半透明 |
| 影响面 | `UI/UI.lua`（角标层级/默认角落/菜单 Esc/信息带槽 alpha）、`UI/Voice.lua`（播放校验）、`tools/gen_voice.py` + `Data/VoiceIndex.lua` + `Media/Voice`（索引与音频）、`tools/check_voice.py`（门禁）、`tools/ui_smoke.lua`（断言） |
| 默认行为 | 角标默认角落改为左上（仅默认值，不改已有存档的合法角落）；朗读仍默认关闭 |

## 1) 角标被 ElvUI 小地图热区遮挡（A1）

**现象**：`IsMouseOver()` 为真但 `OnEnter`/`OnClick` 不触发；把角标拖到左上角即可交互。

**根因**：角标 frame 用的是 `SetFrameStrata("LOW")`，层级低于小地图（ElvUI 的小地图框体在 `MEDIUM`/`HIGH` 一带）。
鼠标事件按"最上层可交互 frame"派发，因此鼠标落在重叠区时事件被小地图接走，角标只拿到 `IsMouseOver` 的几何判断。

**改法**：

1. 角标 `SetFrameStrata("TOOLTIP")` + `SetFrameLevel(100)`——角标是必须能悬停/点击的交互入口，层级必须高于常规 UI 与小地图；
2. 菜单 `TOOLTIP`/level 120、菜单外点击 catcher `TOOLTIP`/level 110——三者同层，用 frameLevel 维持"菜单 > catcher > 角标"的先后；
3. 默认角落 `hudCorner` 由 `BOTTOMRIGHT` 改为 `TOPLEFT`（`applyDefaults`、`applyBadgeCorner`、`openBadgeMenu` 三处回退口径一致）；
4. 拖动/四角吸附逻辑完全不变（`OnDragStop` 仍按松手位置吸附最近角）。

**存档迁移**：只在"非法/缺失"时回落到 `TOPLEFT`；已有存档里合法的 `TOPRIGHT` **不强制改写**。
因此老用户升级后角标仍在右上，需要的话拖到左上即可（松手后自动记忆）；新装用户默认左上，避开小地图热区。

**真机待验（T-A1）**：ElvUI 最小地图布局下，鼠标移到右上角标热区 → 角标淡入、`OnEnter` 生效、左键弹菜单可点；左上同理。

## 2) Esc 关角标菜单同时弹游戏菜单（A2）

**根因**：原实现是 `EnableKeyboard` + `SetFocus` + `OnKeyDown` 抢键关菜单，同时挂了 `ToggleGameMenu` 后置钩子兜底。
按键被菜单消费后，ESC 绑定仍继续走 `ToggleGameMenu`；此时已经"没有特殊窗口可关"，于是打开游戏菜单 —— 表现为"关一次菜单 + 弹一次游戏菜单"。

**改法（走标准机制）**：

1. 菜单创建时把自己登记进 `UISpecialFrames`（FrameXML 的标准"Esc 可关窗口"数组）；
2. 删掉 `EnableKeyboard`、`OnKeyDown`、`SetFocus` 三道抢键逻辑；
3. 删掉 `ToggleGameMenu` 后置钩子（双弹的根源）；
4. 菜单 `OnHide` 里补收 catcher：标准关窗路径是 `frame:Hide()`，不会走我们自己的 `closeBadgeMenu()`，
   若不补这一步会留下全屏透明 catcher（"点哪都先关一次"）。

**taint 评估**：菜单是普通 `Frame`（无 `SecureActionButtonTemplate`、无受保护属性、无安全模板），
只往普通全局数组 `UISpecialFrames` 插一个字符串名字，不写任何受保护帧、不调用危险 API。

**若 3.3.5 实测仍双弹（降级预案，已记录）**：说明该客户端 `CloseSpecialWindows()` 未覆盖 `UISpecialFrames`。
本包已消除"钩子兜底 + 抢键"这对组合，不会再出现"我们主动多弹一次"；届时最安全的进一步动作是让菜单不参与 Esc
（仅由 catcher 点击/菜单项关闭），避免任何按键层写操作。需真机确认后再定，本包先按标准机制交付。

**真机待验（T-A2）**：开菜单按 Esc → 只关菜单、不弹游戏菜单；连按两次 → 第二次才弹游戏菜单；无"界面行为失效"。

## 3) 信息带空槽残留半透明（A5，51eba78 实测）

**现象**：没有历史时 `hudBand.slots[1]` 的 `id` 为 `nil`，但整槽 alpha 仍是 `0.54`，视觉上是一块半透明残影。

**根因**：`bandApply` 只判 `if e and e.tex`。后继链/占位项可能"有图标路径但没有 id"
（`Executor.getRecommendationChain` 的条目允许 `id` 为空），这类半空槽走进"有内容"分支，
拿到 `bandAlpha(d) = max(0.08, 1-0.46d) = 0.54` 的整槽 alpha，并且 `f._id ~= e.id`（`nil ≠ 上次值`）还会写入贴图。

**改法**：

1. 有内容判定改为 **`e.id and e.id ~= 0 and e.tex`** 三者齐备；
2. 空槽分支除了 `SetAlpha(0)`，再 `f.tex:SetTexture(nil)` + `f.tex:Hide()`，清掉上一拍的贴图残影
   （槽内当前没有文本元素，清理接口保留给将来的文字层）；
3. 有内容槽仍严格按距离公式 `alphaAt(d)` 取整槽 alpha，中心槽恒 1.0；
4. GCD 冷却圈锚点（`cooldown:SetPoint` 绑定中心槽）与中心槽序号 `HUD_MID=2` 均未改动。

**冒烟断言（`tools/ui_smoke.lua` §7.4，新增 6 条）**：

| 断言 | 结果 |
| --- | --- |
| 空槽（只有图标没有 ID）整槽 alpha = 0（不再残留 0.54） | 通过 |
| 空槽贴图已隐藏（清掉上一拍残影） | 通过 |
| 中心槽有内容时整槽 alpha 仍为 1.0（不受空槽修复影响） | 通过 |
| 有内容才按距离公式：两侧槽 alpha = `alphaAt(d)` | 通过 |
| 有内容后贴图重新显示 | 通过 |
| GCD 圈仍在中心槽锚点（中心槽序号不变） | 通过 |

为便于注入"脏数据"复现该缺陷，`UI.hudBand` 增补只读审计字段 `apply = bandApply`（仅冒烟使用，运行期无副作用）。

**真机待验（T-A5）**：无历史（刚登录/刚换目标）时左侧槽完全不可见；推进 1~2 次后历史槽以 0.54 淡出出现。

## 4) Voice.play 缺文件不计 missing（A3）

**根因**：`V.play` 原来只判 `pcall(PlaySoundFile, path)` 是否抛错。3.3.5 的 `PlaySoundFile` 在文件缺失时是
"正常返回 `willPlay=false`"，`pcall` 依然为 `true` → 既不算 missing 也不报错，QA 侧看到 `noindex` 但 `missing` 恒为 0。

**改法（双门校验）**：

1. **索引校验**：名字必须存在于 `HuaGuDuo.VoiceIndex.names`，哈希必须是合法十六进制串；
2. **返回值校验**：`PlaySoundFile` 的 `willPlay` 显式返回 `false` 视为缺文件（Dialog 不成就回落 Master 再试一次）；
3. 两门任一不过：`stats.missing += 1`、记 `lastMissing/lastMissingAt`、返回 `false`，调用方静默（不刷屏、不打断施法）。

**已知限制**：少数客户端 `PlaySoundFile` 不返回 `willPlay`（`nil`），此时只能靠索引校验兜底；
索引与磁盘不一致在该端仍可能漏计，靠构建期门禁 `tools/check_voice.py` 保证一一对应。

**回归断言（`tools/ui_smoke.lua` §7.6，4 条）**：未登记名字、返回 false、返回 true、抛错四条路径的 `missing/played` 全部按新口径计数。

## 5) `圣光之锤` 等技能缺音频 / 索引不完整（A4）

**根因（两条）**：

1. **治疗系 APL 的技能名整体没进索引**：熊猫人/泰坦治疗 APL 的动作行是 `HealerCore` 在运行期按法术 ID 拼出来的
   （`/cast [@unit] .. names[key]`），APL 文件里没有 `/cast` 字面量，原提取器只扫"行内技能 + 宏内 `/cast`"，
   于是 `圣光闪现`/`治疗祷言`/`治疗链`/`清洁术`/`野性成长` 等**全部漏掉**；
2. **`圣光之锤` 在仓库里没有任何字面量**：它只存在于客户端 DBC（泰坦魔改技能），静态扫描永远扫不到。

**改法**：

1. 提取器新增第 3 个输入源：治疗系显示名表 `names = { ... }` / `SName = { ... }`；
2. 新增第 4 个输入源 `tools/voice_extra.txt`：只存在于客户端 DBC 的技能名从这里补（当前：`圣光之锤`）；
   维护规则写在文件头：QA 实测到 noindex 就往里加一行并重跑生成器；
3. 重新生成全部缺失音频（`--resume` 只补缺），并重写 `Data/VoiceIndex.lua` 与 `docs/qa/voice_manifest.txt`。

**数量与体积（回答"473 名是否需要增加"：需要）**：

| 指标 | 修复前 | 修复后 | 变化 |
| --- | --- | --- | --- |
| 索引技能名 | 473 | **539** | +66（治疗显示名表 +65，手工补充 +1） |
| 音频文件数 | 4257 | **4851** | +594（66 × 3 音色 × 3 音量） |
| 音频总量 | 6.41 MB | **7.31 MB** | +0.90 MB（红线 8MB，余量 0.69MB） |

体积仍在红线内，因此**不需要**减音色/降码率/按端分包；剩余余量约 0.69MB（≈56 个技能名）。
下一轮若逼近 8MB，按顺序处理：降到 6kbps → 三档音量合并为运行期增益 → 最后才按端分包。

**构建期门禁**（`tools/check_voice.py`）：每个名字 9 个文件非空；无多余 mp3；用同一套提取器复算"可推荐技能名"
并与索引集合完全一致（缺=noindex，多=可清理）；`files` 声明一致；总量 ≤8MB。

## 6) `/hgd perf` 别名（QA 请求，非强制）

`/hgd perf` 与 `/hgd hudstats` 等价（密度/场景/刷新次数/活跃模块/Frame/布局重算/错误/采样）。

## 7) 风险记录（本轮不改）

**主面板 Esc 与角标菜单 Esc 行为不一致**：角标菜单已走 `UISpecialFrames`（Esc 只关菜单），
而**主面板**（`HuaGuDuoPanel`）没有登记特殊窗口，按 Esc 会弹游戏菜单、面板保持打开。
两者行为不一致，但本轮**不动主面板**——原因是主面板承载可导入/可编辑的设置控件与安全按钮接线，
把它加进 `UISpecialFrames` 会改变"战斗/非战斗下的关窗时机"，属于引入新风险的改动；
且 3.3.5 上 `CloseSpecialWindows` 的实际覆盖范围还需真机确认（见 §2 预案）。

风险等级：低（仅交互不一致，无功能/taint 影响）。
后续处理建议：等 T-A2 真机确认 `UISpecialFrames` 在本客户端确实生效后，再把主面板一并登记，
并补一条"主面板 Esc 只关面板"的冒烟断言；在此之前保持现状并在交接说明中标注。

## 8) 真机测试项（离线无法覆盖）

| 编号 | 场景 | 期望 |
| --- | --- | --- |
| T-A1 | ElvUI 小地图 + 右上角标 | 悬停淡入、OnEnter/OnClick 生效、菜单可点 |
| T-A2 | 开菜单按 Esc | 只关菜单、不弹游戏菜单、无"界面行为失效" |
| T-A3 | 朗读开/关 | 关闭零播放；开启推荐变化读一次，不打断施法 |
| T-A4 | 泰坦端触发 `圣光之锤` 推荐 | 能听到语音；`/hgd hudstats` 正常 |
| T-A5 | 无历史时左侧槽 | 完全不可见（alpha 0），不残留半透明 |
| T-A6 | 老存档（TOPRIGHT）升级 | 角标不被强改，可拖到左上并记忆 |
| T-A7 | 拖动角标吸附四角 | 吸附正确、箭头朝向仍指屏幕内侧 |

## 9) 变更文件

| 文件 | 变更 |
| --- | --- |
| `UI/UI.lua` | 角标/菜单/catcher 层级 → `TOOLTIP`；默认 `hudCorner=TOPLEFT`；Esc 改 `UISpecialFrames` 并删抢键与 `ToggleGameMenu` 钩子；`OnHide` 收 catcher；`bandApply` 空槽判定与清理；`UI.hudBand.apply` 审计字段；`/hgd perf` 别名 |
| `UI/Voice.lua` | `V.play` 双门校验（索引 + `willPlay` 返回值），缺文件计 `missing` 并静默 |
| `tools/gen_voice.py` | 新增 `names/SName` 显示名表提取、`tools/voice_extra.txt` 补充名单 |
| `tools/voice_extra.txt` | 新增（客户端专有技能名补充，当前 `圣光之锤`） |
| `Data/VoiceIndex.lua` | 由生成器重写：473 → 539 名 |
| `Media/Voice/**` | 新增 594 个 mp3（总计 4851 个 / 7.31MB） |
| `docs/qa/voice_manifest.txt` | 由生成器重写（文件数/体积/参数） |
| `tools/check_voice.py` | 新增"可推荐技能名 ↔ 索引"完整性对拍、空文件检测、`files` 声明一致性 |
| `tools/ui_smoke.lua` | 新增角标层级/菜单 Esc/存档迁移断言、4 条朗读缺文件统计断言、6 条空槽 alpha 断言、`perf` 子命令 |
