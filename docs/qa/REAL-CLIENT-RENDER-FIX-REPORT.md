# REAL-CLIENT-RENDER-FIX-REPORT（实机两处问题修复 · `fix/real-client-render`）

| 项 | 值 |
| --- | --- |
| 基线 | `main` @ `45dc025`（仓库 `/home/trae/huaguduo-integration/repo`） |
| 分支 | `fix/real-client-render`（**不合并、不推送、不打 tag**） |
| 问题 | ① 设置面板整块纯绿（截图 `image.png`）；② 脱战后 HUD 为空、悬停唤回也是空面板 |
| 结论 | 两处均**已修**，红断言先落、再转绿；门禁总体 **rc=1**，唯一失败项是**基线就存在**的 Vanilla 逐拍 `diff=24`，另有 1 组显式 `N/A-未构建`（事实库缺失），不得表述为"门禁全部通过" |
| 未测 | 无客户端环境，**四端均未实机复验**；需按 §6 上机确认 |

---

## 1. 提交

| 提交 | 内容 |
| --- | --- |
| `UI: fix 设置面板纯色底改 WHITE8X8+顶点色 — 实机整块纯绿` | `UI/Settings6.lua` 29 处、`Core/Vehicle.lua` 1 处；新增门禁 `tools/check_texture_literal.py` + `tools/gates.sh` 第 14 组；契约 §11.9 |
| `HUD: fix S0 保留推荐与常驻项 — 脱战悬停唤回不再是空面板` | `UI/HudManager.lua` 状态表；`UI/UI.lua` 注释口径；`tools/ui_smoke.lua §18` 断言；契约 §13.1/13.2/13.7/13.8 |
| `docs(qa): 实机两处问题修复报告` | 本文件 |

改动面：`UI/Settings6.lua`、`UI/HudManager.lua`、`UI/UI.lua`（仅注释）、`Core/Vehicle.lua`、`tools/gates.sh`、
`tools/ui_smoke.lua`、`contracts/ui_api.md`；新增 `tools/check_texture_literal.py`、本报告。
**未改**：`APL/**`、`Core/Engine.lua`、`Core/Executor.lua`、`Libs/**`、任何推荐/施法链路。

---

## 2. 问题一：设置面板整块纯绿

### 2.1 根因

29 处 `SetTexture(r, g, b, a)`（+ `Core/Vehicle.lua:282` 载具提示底 1 处）把**数字当贴图**传。
旧客户端会画成纯色填充；当前客户端把它当"贴图路径缺失"，回退成纯绿方块 —— 所以面板背景整片变绿，
而文字/开关/滑块（子元素各自有颜色）仍然正常，只看代码不容易发现。截图里左侧导航文字、
右侧开关文字清晰可见、底色纯绿，正是这个回退形态。

### 2.2 修复

- 统一改成 `SetTexture("Interface\\Buttons\\WHITE8X8")` + `SetVertexColor(r, g, b, a)`：
  贴图恒为四端都存在的白块，颜色逐处可变（hover/选中/主题色/透明度全部保留原值）。
- `UI/Settings6.lua` 新增文件级常量 `WHITE`（与 `UI/UI.lua` 既有写法同源），29 处逐条替换；
  hover/选中/主题色回调（`OnEnter/OnLeave/paintNav/applyState`）改为同一张白块 + 不同顶点色。
- `Core/Vehicle.lua` 只有一处，直接写成两行，不另立辅助函数。
- 文件贴图调用（`HuaGuDuo.hdIcon(...)`、图标路径字符串）**一处未动**。

### 2.3 门禁（`tools/check_texture_literal.py`，已接入 `gates.sh` 第 14 组）

- 规则：产品代码（根 `*.lua` + `Core/`、`UI/`、`Data/`、`APL/`）出现 `SetTexture(` 后跟**数字/l 小数/负数**或 `cv(` → 失败；
  先剥注释再扫（注释里的旧写法是说明，不算产品代码）。
- 修复前实跑：**失败 30 处**（29 + Vehicle 1），逐条列出 `文件:行`。
- 修复后实跑：**通过，136 个产品 .lua，0 处**。
- 负向对照 `--negative all`：`legal`（白块+顶点色/文件贴图/注释示例）判定通过，`literal`/`cv`/`float` 三种注入
  全部判定失败 → **4/4 成立**。

---

## 3. 问题二：HUD 脱战为空

### 3.1 根因

P2 的 `HudManager.STATE_DEFAULT["hud.band"]` 在 S0（非战斗）写的是 `false`：脱战后推荐模块被判"不该显示"，
`bandApply` 同拍清空 3 个槽位。面板本身还在（D1 修复过显隐），但常驻项里"施法条只在读条时可见、
职业资源只对有资源的职业可见"，所以用户看到的是"渐隐回来只有一块空背景"。

### 3.2 修复（只改状态表 + 口径，不动推荐链路）

| 模块 | 改前 s0 | 改后 s0 |
| --- | --- | --- |
| `hud.band`（推荐） | `false` | **`true`** |
| `hud.cast`（施法条） | `true` | `true` |
| `hud.resource`（职业资源） | `true` | `true` |
| `hud.target` / `hud.aura` / `hud.aux` / `hud.party` | `false` | `false`（目标依赖仍收起） |
| `hud.temp`（临时提示） | `true` | **`false`** |

- `hudFade` **仍然只负责 alpha**：面板显隐仍归可见性层，S0 不 `Hide` 面板，`bandApply` 的状态抑制只对
  S3（紧急）与暂停态生效。
- `hud.aux`/`hud.party` 维持 S0 隐藏：它们是目标/队伍依赖行（§13.1 原口径），本轮只按任务书改
  `band`/`temp` 两行，未扩大范围。

### 3.3 断言（先红后绿）

红（改状态表之前，四端同一组 6 条）：

```
FAIL 18.1b: S0 仍有推荐(hud.band 在活跃集合; 实际 [hud.cast,hud.temp])
FAIL 18.1d: S0 只隐藏目标依赖/光环/临时提示(...)
FAIL 18.1e: stateOf 报出被状态策略挡掉的模块(...)
FAIL 18.20: S0 连续 3 拍(0.05s 显示循环)后推荐槽位仍有内容(实际 [0.00,0.00,0.00])
FAIL 18.20b: S0 稳态 band 仍活跃且面板可见(...)
FAIL 18.20b2: S0 悬停唤回后推荐可见(alpha=1.0 槽位=[0.00,0.00,0.00])
```

改动后的 §18 口径：

- `18.1b` S0 仍有推荐；`18.1c` 常驻项仍在；`18.1d` 只隐藏 aux/target/party/aura/temp；`18.1e` `stateOf("hud.target")=="S0"`
  且 `stateOf("hud.band")==nil`。
- `18.20` S0 连跑 3 拍 0.05s 显示循环后**槽位仍有内容**；`18.20b` S0 稳态 band 活跃且面板可见；
  **新增 `18.20b2`**：S0 悬停唤回（alpha→1）后推荐本体真的在（实机空面板的直接回归）。
- `18.20c` 不变：S3 仍只有 `hud.temp`、槽位为空（抑制门只留紧急态，负向注入点 ④ 仍可翻红）。

绿：四端 `ui_smoke` 全绿（见 §4）。

---

## 4. 门禁读数（`bash tools/gates.sh /tmp/hgd-gates .`）

| 组 | 结果 |
| --- | --- |
| 0 多 TOC | 通过（149 个运行文件；Vanilla 46 / TBC 53 / Wrath 56 / Mists 60 / 兜底 137） |
| 1 Lua 语法 | `checked=147 errors=0 bom=0` |
| 2 层级纪律 | 违规 0 处；`--core-zero` 通过 |
| 3 兼容冒烟四档 | titan/mop/tbc/vanilla 全部 exit=0 |
| 4 核心层逐拍 | titan diff=0；mop/tbc/vanilla 无报错 |
| 5/6/7 逐专精逐拍 | titan/mop/tbc 全 diff=0；**vanilla `diff=24`（基线既有，见 §5）** |
| 8 静态 API | 结论=N/A-未构建（事实库缺失，不计为通过） |
| 9 表现层冒烟 | titan 966 / mop 966 / tbc 966 / vanilla 967 / titan-Wrath 966，0 失败 |
| 10 打包 | 白名单包 + 复算通过；包内四端语法/纪律/冒烟/逐拍一致 |
| 11 预置存档 | 969/969/969/970/969，0 失败 |
| 12 版本隔离 | A01/A03 四端 + unknown 通过；A02 负向 exit=3 且输出 `N/A-未构建`；无 `FAIL 13.` |
| 13 已下线媒体校验 | 通过 + 负向对照通过 |
| 14 纯色贴图字面量（新增） | 通过（0 处）+ 负向对照 4/4 |

---

## 5. 已知失败项（基线既有，非本轮引入）

Vanilla 逐专精逐拍与 M3 参考 `verification/new-vanilla.txt` 相差 24 行。用基线 `45dc025` 的独立 worktree
复跑同一条命令，`diff` 同样为 24 行 → **参考文件陈旧，与本轮改动无关**（本轮未触 `APL/**`、`Engine`、`Executor`）。
因此 `gates.sh` 总体 `rc=1`，不得写成"四端全绿"。第 8 组以显式 `N/A` 计，也不计为通过。

---

## 6. 上机复验清单（待用户执行）

1. **泰坦（38002，`main` 线）**：打开设置面板（`/hgd`）→ 背景应为深色半透明、不再整块纯绿；
   鼠标划过按钮/导航/分组头，底色应是"变亮"而不是"变绿"。
2. **四端各一次**：切到载具战，确认载具提示条底色是黑色半透明（`Core/Vehicle.lua` 同源修复）。
3. **脱战**：站木桩外，等 HUD 渐隐到不可见 → 鼠标移回信息带 → 应能看到**推荐图标**（不再是空面板）；
   进战确认推荐不抖动、不跳技能。
4. 低血（<35%）进 S3：只剩紧急提示，推荐槽位为空（本轮保留的抑制口径）。

---

## 7. 风险与边界

- 纯色底只换"贴图来源"，颜色数值与原值逐项一致，视觉应等价；唯一差别是 `SetVertexColor` 的 alpha
  与 `SetAlpha` 相乘，本文件内两处互不叠加（无二次 alpha）。
- S0 现在会画推荐：脱战悬停能看到"当前/下一个技能"，属用户要求的形态；若希望脱战完全静默，
  应改回 `db.hideHud`/`hudFade=off` 这类用户可见开关，而不是再次在状态层清空槽位。
- `hud.temp` 在 S0 不显示：脱战不再出现战斗中的紧急提示（任务书口径）。
