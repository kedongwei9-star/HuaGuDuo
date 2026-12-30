# HuaGuDuo 5.0.0 · HUD 评审 P0 修复报告（fix/hud-p0-5.0.0）

| 项目 | 内容 |
| --- | --- |
| 基线 | `ff58b0211c3aabd2fcdc9646c80738221ff08d12`（`main` = `refactor/unified` = `v5.0.0`，已从 `huaguduo-m5.bundle` 克隆核对） |
| 分支 | **`fix/hud-p0-5.0.0`**（未合并 main、未发布、未推送） |
| 提交 | `3353ff6` 测试（红） → `b83fb00` P0-01 → `4a65b9c` P0-02/04/05 → `b7bf6e4` P0-03 |
| 改动面 | 14 文件 / +454 −327；`UI/HudModules.lua` 删除（211 行） |
| 验证 | 12 组门禁全绿（`总体 rc=0`）；四端 TOC 装载 + UI 冒烟 434/435 通过；3000 拍稳定性 0 报错 |
| 交付 | `huaguduo-hud-p0-5.0.0.bundle` / 本报告 / `SHA256SUMS.txt`（+ `verification/` 门禁读数） |

---

## 0. 范围与红线

- 只修评审已确认的 P0/P1 五项；**未改 APL 数据、`Libs/`、发布包**，未重打包、未合并 `main`、未发布。
- **R4 红线未动**：没有新增任何模拟点击 / 自动施法 / 自动选目标；测试桩只驱动 HUD 表现层与只读快照。
- **一键驱散行为本身未改**（`Core/Dispel.lua`、`Core/Executor.lua`、`Core/Compat.lua` 零改动），只把
  `dispelEnabled` 从「导入串白名单」里摘掉，默认仍为 `false`，设置页开关照旧可用。
- 沙箱内无 `lua` 二进制，沿用交接包 `runner/lua`（ctypes + liblua5.4）跑全部离线门禁。

---

## 1. P0-01 低血量闪烁（alpha 1.000→0.667→1.000 每约 1.2s）

**根因**（`UI/HudManager.lua`，旧代码）

- `updateP0` 在 `sc.combat and sc.danger` 时每拍 `addTemp("danger", …, P0, 1.2)`；
  `addTemp` 对已存在的 key 无条件 `expireAt = now + 1.2`。
- `tickTemps` 在 `expireAt` 前 0.3s 按 `left/0.3` 线性淡出（`TEMP_FADE=0.3`）。
- 「顺延」与「淡出」互相追赶：稳定危险时每约 1.2s 走一遍 `1.000 → 0.667 → 1.000`，
  并在到期瞬间重排临时层（`changed → refresh(true)`）。

**修法**

- `addTemp(key, text, priority, duration, sticky)`：新增 **sticky（条件维持型）**，不设 `expireAt`、
  不参与按时间到期与淡出，只在条件消失时由 `removeTemp` 撤下（[HudManager.lua L254](file:///workspace/HuaGuDuo-ixmu4plg/huaguduo-p0/UI/HudManager.lua#L254)）。
- `updateP0` 危险改用 sticky（[L435](file:///workspace/HuaGuDuo-ixmu4plg/huaguduo-p0/UI/HudManager.lua#L435)）；危险持续期间 `alpha` 恒 1。
- `tickTemps`：sticky 跳过到期/淡出；非 sticky 在稳定窗口内也显式 `SetAlpha(1)`，
  避免新提示继承上一拍的淡出残值。
- 临时层溢出淘汰改为「sticky 不淘汰 + 优先级最低者先淘汰（同级最旧）」，
  防止一条 P3 诊断把 P0 危险提示顶掉。
- 新增只读审计口 `HudManager.tempAlpha()`（[L201](file:///workspace/HuaGuDuo-ixmu4plg/huaguduo-p0/UI/HudManager.lua#L201)），不参与业务。

**回归**（`tools/ui_smoke.lua` §10.1）

- 断言危险条目 `sticky == true`；连续 **3000 拍**（0.05s/拍 + 每 10 拍采样 + 每 20 拍 refresh）
  实测 `tempAlpha` 最小/最大都落在 1.000（断言 `min ≥ 0.999`、`max ≤ 1.001`）；
  临时队列峰值恒 1 条；`HudManager.stats.errors` 不增长；危险解除当拍撤下、无残留。
- **负向对照**：把 `UI/HudManager.lua` 回退到 `ff58b02` 再跑同一断言 →
  `FAIL P0-01: 3000 拍危险期间 alpha 稳定 1.000(实测 0.667~1.000, 无淡出/跳亮)`，与评审读数一致。

---

## 2. P0-02 导入串数值校验 / 导出补字段

**根因**（`UI/UI.lua`，旧代码）

- `/hgd import` 只做 key 白名单，值 `tonumber` 后原样落库：`scale=50` → `hudPanelSize(50)` =
  **5700×2500 px**；`x/y` 无边界（可把信息带丢出屏幕）；`showCD=maybe` 之类字符串也会写进存档。
- 导出串缺 `hudCorner` / `x` / `y` / 版本，换角色后贴角与位置还原不了，也无法识别「未来版本」的串。

**修法**

- 新增单一配置表 `SETTINGS`（[UI.lua L102](file:///workspace/HuaGuDuo-ixmu4plg/huaguduo-p0/UI/UI.lua#L102)）：
  版本 `1`；`scale` 0.5~3.0（与设置页滑杆同区间）；`hudSideScale` 0.5~1.0；
  位置 `±4096`；面板像素 `420×220`；字段类型表（bool/num/enum/corner/str）与枚举合法值。
  导出与导入共用一张表，避免两边漂移。
- 导入重写为「先解析 → 逐字段校验 → 一次性落库」：
  - 版本高于本插件 → **整串拒绝**并提示；
  - 数值越界 / 非数字 / 非布尔 / 非法枚举 / 非法角名 / 白名单外字段 → 逐条拒绝，
    汇总一行 `已拒绝 N 项: scale=50(超出 0.50~3.00); …`；
  - 尺寸门：用「候选 scale × hudSideScale」折算像素，超 `420×220` 连 scale 一起拒；
  - 全部被拒时明确提示「设置未改动」，不做半套生效。
- 导出串首位加 `ver=1`，并补 `hudCorner` / `x` / `y`（[L5322](file:///workspace/HuaGuDuo-ixmu4plg/huaguduo-p0/UI/UI.lua#L5322)）；
  导入成功后按 `x/y` 重锚、按 `hudCorner` 重贴角。
- `applyDefaults` 用同一套边界兜住旧存档脏值（升级即修）：`scale≤3.0`、位置 `±4096`，
  缺省仍是 `scale=1.0 / x=-200 / y=100`（[L149](file:///workspace/HuaGuDuo-ixmu4plg/huaguduo-p0/UI/UI.lua#L149)、[L198](file:///workspace/HuaGuDuo-ixmu4plg/huaguduo-p0/UI/UI.lua#L198)）。

**回归**（§10.2）：`scale=50` 被拒且存档不变、面板仍 ≤420×220；`scale=1.5/3.0` 生效且尺寸不超界；
非数字/非布尔/非法枚举各自给提示；位置越界被拒；非法角名被拒、合法角名生效；
`ver=99` 整串拒绝；白名单外字段被拒；导出串含 `ver/hudCorner/x/y` 且能原样导回；
`applyDefaults{scale=50,x=99999,y=-99999}` → `3.0 / 4096 / -4096`。
负向对照（旧 `UI.lua` + 新断言）在 P0-02 段共 18 条失败，含
`面板尺寸仍在边界内(5700×2500 ≤ 420×220)`。

---

## 3. P0-03 HudModules 死宿主

**根因**：`UI/HudModules.lua` 被 5 个 TOC 加载，但全仓 `HudModules.Register` 调用点为 0；
加载期 `CreateFrame` + `driver:Show()`，并空跑 0.08s `UpdateAll()`。真正的宿主是 `UI/HudManager.lua`
（场景驱动 + 模块注册 + P0–P3 排序 + 密度 + 临时提示）。

**方案取舍**：选风险最低的「停用并从 TOC/契约移除」，不选「接回 HudManager」
（后者要重写模块接口、把 5 个表现模块迁到新签名，回归面大且收益为零）。
历史实现可从 `ff58b02:UI/HudModules.lua` 取回。

**改动**

- 5 个 TOC（兜底 + `_Wrath` / `_Mists` / `_TBC` / `_Vanilla`）删除 `UI\HudModules.lua` 装载行；
  文件删除（0 引用；`UI.lua` 仅一句注释提到它）。
- `contracts/ui_api.md`：§0 实现映射改为 `HudManager`；§1 由 HudModules 注册接口改为
  `HudManager.register` 摘要并记录停用原因；§2/§3/§5/§6/§7 的 0.08s 节拍与状态位改为
  HudManager 口径；变更记录加 `c1.1`。
- `README.md` / `DEVELOPMENT.md` / `docs/design/m5-multitoc-packaging.md` / `docs/design/m6-dispel.md`
  同步为事实（不再宣称 HudModules 是宿主 / 不再宣称导入串接受 `dispelEnabled`）。

**回归**：`HuaGuDuo.HudModules == nil`；扫 5 个 TOC 断言 0 处 `HudModules`；
`HudManager.register` 可用且已注册模块；`check_toc.py` 通过（运行目 4997 文件、无未登记/无多余）。

---

## 4. P0-04 一键驱散移出通用导入白名单（安全隔离）

**根因**：`dispelEnabled` 在 `/hgd import` 的标量白名单里，任意粘贴的串都能把一键驱散打开
（安全敏感功能不应由外部串控制）。

**修法**：`dispelEnabled` 从导入白名单移除，导入时明确提示
`dispelEnabled=true(安全隔离, 请在设置页手动开启)`；**功能本身保留**：
`Core/Dispel.lua` 零改动、设置页开关照旧、`Dispel.Sync()` 导入后仍会按「用户手动值 + 专精」落状态，
默认仍 `false`。导出串仍保留该键（只读展示，便于核对）。

**回归**（§9 + §10）：导入 `dispelEnabled=true` 后 `HuaGuDuoDB.dispelEnabled == false` 且有设置页提示；
`HuaGuDuo.Dispel.Sync` 仍存在；§9 原有驱散用例（默认关闭零变化、仅治疗插入、优先级、去重、回收）全绿。

---

## 5. P0-05 alpha 0 时仍吃鼠标（隐形挡点击）

**根因**（`UI/UI.lua`）：渐隐只 `SetAlpha`，`panel:EnableMouse(true)` 全程保持 ——
alpha 0 时屏幕中央仍有一块看不见的底板吞点击（点选目标 / 转视角都会先被它拦下）。

**修法**（[UI.lua L1105](file:///workspace/HuaGuDuo-ixmu4plg/huaguduo-p0/UI/UI.lua#L1105)）
- `alpha ≤ 0.001 → EnableMouse(false)`（完全点击穿透）；`alpha > 0`（有可见度 / 战斗中 / 常显）
  恢复 `EnableMouse(true)`，悬停与拖动照旧；仍只改鼠标不改显隐，与「绝不 Hide」口径一致。
- 透明期 `OnEnter` 不会再触发，因此每帧用**光标屏幕坐标 vs 面板矩形**做几何判定
  （`pointerOverHud`，[L1113](file:///workspace/HuaGuDuo-ixmu4plg/huaguduo-p0/UI/UI.lua#L1113)）把 hover 找回来；
  不新增热区帧，且仅在透明静止态才做这个判定（每帧一次 `GetCursorPosition` + 矩形比较）。
- `UI.hudFade.state()` 增加只读 `mouse` 字段供离线断言。
- 角标（`badge`）的「alpha 0 但可悬停」是既有交互设计（角标靠悬停出现），本次**未动**。

**回归**：淡出到 0 后 `IsMouseEnabled()==false`、`state().mouse==false`；淡入后恢复 `true`；
透明期把光标移入矩形（`GetCursorPosition` 桩）→ 下一拍 `hover=true` → 淡入并恢复鼠标；
移出再淡出后重新让出点击；脱战渐隐 300 拍 0 报错。

---

## 6. 验证门（可复跑）

命令：`bash /home/trae/huaguduo-m5-handoff/runner/gates.sh <OUT> <repo>`（12 组，含预置存档轮）

| 组 | 内容 | 读数 |
| --- | --- | --- |
| 0 | 多 TOC 校验 | 通过；运行文件 4997；5 TOC 均 `5.0.0`；兜底 133 条；无缺失/多余/重复、共享段一致 |
| 1 | Lua 语法 | `checked=141 errors=0 bom=0` |
| 2 | flavor 层级纪律 | 违规 **0**；`--core-zero` 通过 |
| 3 | 兼容冒烟四档 | titan 72 / mop 74 / tbc 68 / vanilla 55，全 0 失败 |
| 4 | 核心层逐拍 | titan 对基线 diff=0；mop/tbc/vanilla 全部节拍无报错 |
| 5 | 逐专精逐拍（兜底 TOC） | 四端 exit=0、与 M3 基线 diff=0（30/34/27/20 专精 × 18 拍） |
| 6 | 逐 flavor TOC 逐专精逐拍 | 四端 diff=0（对基线、对兜底 TOC 均 0） |
| 7 | 四套数据同端同时加载 | 四端与单套 diff=0 |
| 8 | Node 静态 API 检查 | 按 DEVELOPMENT.md §6.2 跳过（缺 `api_facts.json`，不伪造事实库） |
| 9 | 表现层加载冒烟（兜底 + 4 flavor TOC） | **434 / 434 / 434 / 435 / 434 通过，0 失败** |
| 10 | 白名单打包 + 包内复跑 | 通过；5004 文件 / zip 8,718,123 字节；包内语法/冒烟/逐拍/UI 冒烟全绿（**临时验证产物，未进交接目录、未替换 5.0.0 发布包**） |
| 11 | 开关零复位/信息带/角标/装饰清理（`HGD_SEED_SV=1` = 一次真实 `/reload`） | 437 / 437 / 437 / 437 / 438 通过 |
| 12 | 随包音频 | 4851 mp3 / 7.31 MB（红线 8MB），索引↔文件一一对应 |
| — | 3000 拍稳定性 | 含在 §10.1（危险）/§10.4（渐隐 300 拍）：0 Lua 报错、0 模块错误、alpha 恒 1.000 |

**负向对照**（证明断言不是空转）：`UI/UI.lua`、`UI/HudManager.lua`、`UI/HudModules.lua`、5 个 TOC
全部回退到 `ff58b02`，用同一份新冒烟跑 → **400 通过 / 33 失败**，失败点精确落在
P0-01（sticky + alpha 0.667~1.000）、P0-02（5700×2500、版本、提示）、P0-03（宿主/TOC）、
P0-04（导入可开驱散）、P0-05（alpha 0 仍 `EnableMouse(true)`）。

---

## 7. 行为变化与风险

| 项 | 说明 |
| --- | --- |
| 危险提示不再自动消退 | 由「1.2s 到期」改为「条件维持」：`sc.combat and sc.danger` 解除（脱战/血量 ≥45% 滞回）当拍撤下。不会常驻。 |
| 导入串更严格 | 越界/类型不符/高版本串会被拒（旧串无 `ver` 按 1 处理，合法旧串照常导入）；被拒项会打印一行提示。 |
| 导出串变长 | 多 `ver/hudCorner/x/y`；旧版本客户端读新串只会忽略未知 key，不会报错。 |
| 驱散导入隔离 | 导入不再能打开一键驱散，需设置页手动开启（功能与注入链路未变）。 |
| 透明不挡点击 | 信息带 alpha 0 时的点击会穿透到下面（这是修复目标）；靠光标几何在移回时重新淡入，首次「移入」最多晚 1 拍（≤0.05s）淡入。 |
| 未做实机 | 本轮全部为离线门禁（titan/mop/tbc/vanilla 桩）。真机仍需看：血量危险持续时视觉是否稳定、透明区点击是否真的穿透（含 ElvUI 等 UI 替换）、导入串提示文案观感。 |
| 文档 | `contracts/ui_api.md` 升 `c1.1`（HudModules 停用）；历史文档 `docs/design/m4-presentation-trim.md` 保留原样（属当时决策记录）。 |

---

## 8. 回滚

| 目标 | 做法 |
| --- | --- |
| 回到 5.0.0 | `git checkout main`（`ff58b02`）；或删分支 `git branch -D fix/hud-p0-5.0.0` |
| 只回滚某一项 | `git revert b7bf6e4`（P0-03）/ `4a65b9c`（P0-02/04/05）/ `b83fb00`（P0-01） |
| 取回 HudModules 历史实现 | `git show ff58b02:UI/HudModules.lua > UI/HudModules.lua`（并同步 5 个 TOC 与契约） |
| 恢复旧导入行为 | revert `4a65b9c` 后需同步回退 §10.2 断言，否则门禁会红（这是预期） |

---

## 9. 交付物

```
/home/trae/huaguduo-hud-p0/
├── HUD-P0-REPORT.md                      本报告
├── huaguduo-hud-p0-5.0.0.bundle          4 提交 + main(ff58b02) + v5.0.0 tag
├── SHA256SUMS.txt                        逐文件 SHA256
└── verification/                         12 组门禁原始读数（toc/syntax/discipline/uispec/package/toggle/audio）
```

bundle 内 refs：`refs/heads/fix/hud-p0-5.0.0` → `b7bf6e4`、`refs/heads/main` → `ff58b02`、
`refs/tags/v5.0.0` → `c857f2b`。bundle 未记录远端 HEAD，克隆后请显式检出：

```bash
git clone huaguduo-hud-p0-5.0.0.bundle HuaGuDuo-p0
cd HuaGuDuo-p0
git checkout -b fix/hud-p0-5.0.0 origin/fix/hud-p0-5.0.0
git log --oneline -5     # 应为 b7bf6e4 / 4a65b9c / b83fb00 / 3353ff6 / ff58b02
```

工作副本（供预览/对照）：`/workspace/HuaGuDuo-ixmu4plg/huaguduo-p0`（分支同名，工作区干净）。
