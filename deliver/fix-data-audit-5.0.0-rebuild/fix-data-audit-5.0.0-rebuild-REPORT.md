# HuaGuDuo 5.0.0 · 数据审计修复分支重建报告

> 分支：`fix/data-audit-5.0.0-rebuild`　基线：`main` = `ff58b02`（91 提交）
> 状态：**不合并 main、不发布、不改 HUD/UI/Libs/TOC**；A3/A7 动了 R1 冻结冰法，**需 RFC 双签**。
> 本报告所有读数均为离线实测；真机（四端）未跑，按缺口记录，不写"通过"。

---

## 1. 基线与身份

| 项 | 值 |
| --- | --- |
| bundle 来源 | `/home/trae/huaguduo-m5-handoff/huaguduo-m5.bundle`（13 549 905 字节） |
| 校验方式 | 先在 `/tmp/m5-verify/repo` 做**独立克隆**：`HEAD=main=ff58b0211c3aabd2fcdc9646c80738221ff08d12`、`rev-list --count main = 91`、8 个 tag 齐备（含 `v5.0.0`） |
| 工作仓库 | `/workspace/HuaGuDuo-yab21a67`（原为 shallow，已从完整克隆 `--unshallow`，现 91 提交完整历史） |
| 本地 `main` | `ff58b02`（91 提交，与 handoff 一致；`origin/main` 仍停在旧的 `56086c3`，未推送） |
| 修复分支 | `fix/data-audit-5.0.0-rebuild` = `200ecb270b85ae05e043e011efe288ecd29a26f2`，**96 提交**（ff58b02 + 5） |
| 分支提交 | `24a3ce9` A1/A2/A4/A5 → `69fdc64` A3 → `88cb264` A6/A7 → `46b99ae` A8 → `200ecb2` 回归用例与测试旋钮 |
| 交付 bundle | `fix-data-audit-5.0.0-rebuild.bundle`（13 577 157 字节）：`HEAD = fix/data-audit-5.0.0-rebuild = 200ecb2`、`refs/heads/main = ff58b02`、**8 个 tag 齐备**（含 annotated `v5.0.0 → ff58b02`）。克隆默认落在修复分支；要 main 执行 `git checkout main`（`ff58b02` / 91 提交） |

> 上一次任务"bundle 没复制出来"的教训：本轮 bundle 直接写进本目录，不经二次复制。

---

## 2. 九项修复（逐条：改了什么 / 为什么 / 证据）

| # | 端 | 修复 | 提交 |
| --- | --- | --- | --- |
| A1 | 熊猫人 | 邪焰 `77779 → 77799`（Affliction / Destro） | `24a3ce9` |
| A2 | 熊猫人 | 骷髅旗 `114203 → 114206`（Arms / Fury） | `24a3ce9` |
| A3 | 经典旧世 | 冰法语义重写：`12472=急速冷却`、`11958=寒冰屏障`、无冰冷血脉 | `69fdc64` |
| A4 | 熊猫人 | 武器战 `85730` 加 `known + resolveID` 双门（**行不删**） | `24a3ce9` |
| A5 | 熊猫人 | 痛苦术补 `113860` ActionList 行，保证 Callback 返回可映射 | `24a3ce9` |
| A6 | 泰坦 | `CombatLogGetCurrentEventInfo` 18 处 / 15 文件改走 `Compat.CombatLog()` | `88cb264` |
| A7 | 泰坦 | `GetTalentInfo` 4 处（含 2 处加载期）加守卫，冰法不再加载失败 | `88cb264` |
| A8 | 泰坦 | 神圣牧师行 ID 固定顺序 + 去上一拍缓存 | `46b99ae` |
| A9 | 全 | 每项回归用例 + 负向对照（`tools/apl_data_audit_test.lua`，32 条） | `200ecb2` |

### A1 邪焰 77799（P0）

- 改：`APL/mop/APL_AfflictionWarlock.lua:44`、`APL/mop/APL_DestroWarlock.lua:48` 的 `FelFlame 77779 → 77799`。
- 为什么：77779 不是邪焰。改后**全包已无 77779**（`grep -rn 77779 APL Core Data UI` 只命中两处修复说明注释）。
- 证据：回归用例「A1 正向×2 + 负向对照×1」；mop 逐拍 diff=0（固定拍序列不触发移动分支，属预期）。

### A2 骷髅旗 114206（P0）

- 改：`APL/mop/APL_ArmsWarrior.lua:46`、`APL/mop/APL_FuryWarrior.lua:44` 的 `SkullBanner 114203 → 114206`；全包 `114203` 归零。
- 证据：回归用例「A2 正向×2 + 负向×1」；mop 逐拍 diff=0（`U.known` 门在离线桩下恒真但 CD 不满足，不进入该分支）。

### A3 经典旧世冰法语义重写（P1，**冻结文件**）

- 事实：Era 1.15.9 中 `12472` = **急速冷却**（Cold Snap）、`11958` = **寒冰屏障**（Ice Block），**没有冰冷血脉**。
- 改：
  - `SpellId.ColdSnap = 12472`；删除 `IcyVeins`、`AuraId.IcyVeins` 与 `11958` 行；
  - 循环本体 = 寒冰箭；急速冷却只重置冰系 CD、不产生伤害，**保留 Utility 行与爆发宏但不再每拍推荐**；
  - 寒冰屏障是防御技，且随包语音索引没有它的朗读音频，**列为 ActionList 行会触发 check_voice 的 noindex**，因此不入行、不进循环（文件头写明原因）；
  - `config` 去掉 `useColdSnap`（与 `autoBurst` 对同一技能重复），保留 `autoBurst` 作爆发宏开关。
- 证据：可加载、18 拍全部落在 ActionList（10181/6603）内、无 `@ERR`；门禁 §12 音频 0 失败（名字集合未增未减）。
- 意图内变化：**11 拍**（`MAGE:FROST 07–17`，`12472 → 10181`）。

### A4 85730 known+resolveID 双门（**行保留**）

- 改：`APL/mop/APL_ArmsWarrior.lua` 新增 `talentCastable(id)`（`U.known` + `Engine.resolveID` 双门），致命平静分支改走它；
  `{ SpellId.DeadlyCalm, … }` 行**原样保留**，语音索引与音频不会出现孤立项（门禁 §12 通过）。
- 证据（正/负向）：`HGD_CD_ALL=1 HGD_CD_READY=85730,6603` → 首拍 85730；
  再加 `HGD_UNRESOLVED_IDS=85730` → 首拍 6603；再加 `HGD_UNKNOWN_IDS=85730` → 首拍 6603。
- **如实说明**：当前 `Engine.isKnownSpell(id)` 的实现就是 `Engine.resolveID(id) ~= nil`，所以两道门**今天等价**，
  A4 的离线行为与修复前一致（mop diff=0），价值在于把第二道门显式化——将来 `isKnownSpell` 改用别的判据、
  或出现"已学但客户端解析不到"的 ID 时，不会再把按不出来的技能挂到 HUD 上。

### A5 113860 补 ActionList 行

- 现象：`autoBurst` 关闭时 Callback 返回真实技能 `113860`，原 ActionList 只有 `9000001` 宏行 →
  `Executor.mapSpellToIndex` 落空 → 推荐被清空（HUD 熄灭）。
- 改：在 `Affliction` ActionList 的 6603 前补 `{ SpellId.DarkSoulMisery, "spell", "黑暗灵魂：苦难" }`。
- 证据：`HGD_BURST_OFF=1 HGD_CD_ALL=1 HGD_CD_READY=113860,6603` → 首拍 `113860`（基线同条件也返回 113860，
  但基线没有对应行）；名字「黑暗灵魂：苦难」原本就在 VoiceIndex 内，音频未变。

### A6 CLEU 走 Compat.CombatLog()（18 处 / 15 文件）

- 改：15 个泰坦 APL 统一加 `local Compat = HuaGuDuo.Compat` + `CLEU()`（内部 `Compat.CombatLog()`，缺失返回 nil），
  18 个直调点全部改为 `CLEU()`；狂怒战同一事件原来连调 4 次，改为一次取 payload 表后按下标读。
- 为什么：该端没有这个全局（或战斗日志 CVar 关闭）时直调抛 `attempt to call a nil value`，整个 CLEU 回调
  （挥砍计时/触发统计）失效，且同帧其它事件分支一起停。**CVar 关闭/API 缺失时现在只走空返回，不报错。**
- 证据（真派发）：`HGD_NO_CLEU=1 HGD_FIRE_CLEU=1` → 16 个注册了 CLEU 的帧全部不抛错（`@CLEUFAIL=0`）；
  **基线同条件 14 个帧抛错**：`attempt to call a nil value (global 'CombatLogGetCurrentEventInfo')`。

### A7 GetTalentInfo 守卫（4 处，含 2 处加载期）

- 现象：泰坦客户端可能没有 `GetTalentInfo`；加载期两处直调 → `APL_FrostMage` 整个文件中断 → **冰法不注册（30 缺 1）**。
- 改：新增 `talentPoints(tab,index,default)`：缺 API / 抛错 / 返回值非数字 → 默认值（0 / 3，与原 nil 分支同口径）；
  加载期 2 处与 `PLAYER_REGEN_DISABLED` 内 2 处全部改走守卫。
- 证据：`HGD_NO_TALENT_API=1` → 泰坦注册 **30/30**（含 `MAGE:FROST`）、`@LOADFAIL=0`；
  **基线同条件：`@LOADFAIL APL/titan/APL_FrostMage.lua:312 attempt to call a nil value (global 'GetTalentInfo')`、`specs=29`**。

### A8 神圣牧师：行 ID 固定顺序 + 去上一拍缓存

- 改 1：单位宏行 ID（`8580000 + 序号`）原来用 `pairs(S)` 分配 → 改为显式 `SOrder` 顺序表（与 `S` 声明顺序一致）。
- 改 2：删掉 `lastActionID` 上一拍缓存（GCD 未进窗口时返回上一拍结果），回调改为每拍按当前状态重算。
- 为什么：Lua 哈希序随进程变化 → 同一专精每次加载"哪个技能×哪个单位"拿到不同行 ID（重放 110/111 不稳定），
  按行 ID 保存的开关也会漂移到别的行；上一拍缓存让同一拍结果依赖历史。
- 证据：`HGD_DUMP_IDS=1` 两独立进程 `@IDS PRIEST:HOLY` 逐字节一致；
  **基线同条件两次：`8580002` 分别是 `48089` / `48063`（顺序不稳定）**；3000 拍两进程输出 diff=0。

---

## 3. 回归读数（全部离线实测）

| 项 | 读数 | 结论 |
| --- | --- | --- |
| `gates.sh`（12 组） | **rc=1** | 唯一失败项是第 5/6 组 vanilla 逐拍 `diff行=24`（= **11 拍**意图内变化），其余全组通过 |
| 多 TOC 校验 | 运行文件 4998，无缺失/多余/重复 | 通过 |
| Lua 语法 | `checked=143 errors=0 bom=0` | 通过 |
| flavor 层级纪律 | 直调 API 违规 0 处；`--core-zero` 通过 | 通过 |
| 兼容冒烟四档 | 72 / 74 / 68 / 55 通过，0 失败 | 通过 |
| 核心层逐拍 | titan diff=0；mop/tbc/vanilla 无报错 | 通过 |
| **1998 拍**（兜底 TOC） | titan 540 / mop 612 / tbc 486 / vanilla 360 = **1998**，errors=0 | titan/mop/tbc diff=0，vanilla 24 行（意图内） |
| 逐 flavor TOC 逐拍 | 四端「对兜底 TOC diff=0」；对 M3 基线仅 vanilla 24 行 | 通过（除意图内） |
| **四端装载闭包**（`APL_ALL=1` 四套同端） | 30 / 34 / 27 / 20 专精，与单套 `diff行=0`，errors=0 | 通过 |
| Node 静态 API | `事实库缺失 → 跳过`（§6.2，不伪造） | **跳过**（不是通过） |
| 表现层冒烟 | 392 / 392 / 392 / 393 / 392 通过 | 通过 |
| 白名单打包 | 5005 文件，结构/哈希复算一致，包内语法 134/134 | 通过 |
| 开关零复位回归 | 395 / 395 / 395 / 395 / 396 通过 | 通过 |
| 随包音频 | 索引↔文件一一对应、9 MB 红线内 | 通过 |
| **四端审计**（27 场景网格） | titan 810 / mop 918 / tbc 729 / vanilla 540 = **2997 场景**，`errors=0 unmapped=0 globalmiss=0` | 通过 |
| **导入链路** | **26** 条用例，0 失败 | 通过 |
| **装载器 Nodes** | **8** 条用例，0 失败 | 通过 |
| **数据审计回归用例** | **32** 条断言（含 13 条负向对照），0 失败 | 通过 |
| **3000 拍稳定性** | 泰坦 30 专精 × 100 拍 = **3000 拍**，`@ERR=0 @LOADFAIL=0`；两进程输出 diff=0 | 通过 |
| 其余三端同口径长跑 | mop 3400 / tbc 2700 / vanilla 2000 拍，`@ERR=0`（四端合计 11100 拍） | 通过 |
| 包哈希（若从本分支重打包） | 5005 文件 / **8 723 129** 字节 / sha256 `2b3709dac4ba61d9a8a1005f467dc944037874483269ba7e426194ab51639d52` | 与 5.0.0 正式包 `e417c5de…` **不同**（APL 内容已变，属预期） |

### 3.1 gates rc=1 的意图内 diff（不重建基线）

```
@TICK MAGE:FROST 07..17   基线 12472 → 现在 10181   （11 拍）
```

原因即 A3：Era 冰法没有冰冷血脉，`12472` 是急速冷却且不再每拍推荐。**基线未重建**，门禁仍对 M3 基线比对，
所以 `gates.sh` 如实返回 rc=1。

---

## 4. 冻结文件（A3 / A7）——**需 RFC 双签**

`contracts` §9 R1 冻结 `MAGE:FROST`（ActionList/Callback 冻结）。本轮两项动到该文件：

| 项 | 文件 | 改动性质 |
| --- | --- | --- |
| A3 | `APL/vanilla/APL_FrostMage.lua` | 语义重写（ID 语义、ActionList 去 11958 行、去冰冷血脉） |
| A7 | `APL/titan/APL_FrostMage.lua` | 仅在 4 处取值加守卫（推荐逻辑一字未改） |

处理：单独成提交（`69fdc64`、`88cb264`），提交信息带 ⚠ 标注；本分支**不合并 main**，等 RFC 双签后再决定合入方式。
四端审计对 `MAGE:FROST` 仍按 `@FROZEN` 单列（不因冻结而放过真实缺陷）。

---

## 5. 风险与已知影响（如实登记）

| 项 | 说明 |
| --- | --- |
| **A8 行 ID 顺序变化** | 行 ID 分配顺序由"哈希序"改为固定顺序，**含义变了**：老存档里按行 ID 保存的治疗单位宏开关，可能落到另一行。未开关过的用户无影响；已细调过治疗单位宏的泰坦神牧用户建议重进面板核对一次（无法自动迁移：旧顺序本身不确定） |
| **A3 删行/删开关** | 去掉了 `11958` 行与 `useColdSnap` 开关（与 `autoBurst` 对同一技能重复）；旧存档里的 `useColdSnap` 键成为孤儿，无副作用 |
| **A4 双门等价** | 见 §2 A4：当前实现下两门等价，属防御性改动，离线无拍变化 |
| 战斗日志 CVar | 只保证"关闭/缺失不报错、不伪造数据"；关闭时挥砍计时与触发统计**本就拿不到数据**，功能降级不变 |
| 未实测 | 四端真机（含泰坦）本轮均未进游戏；门禁 #8 Node 静态 API 为**跳过**；3000 拍为离线桩 |
| 包哈希变化 | 从本分支重打包得 `2b3709da…`；正式发布包仍是 `e417c5de…`（本次不发布、不替换） |

---

## 6. 复现命令

```bash
# 1) 取分支（bundle 自包含：HEAD=修复分支、main、8 个 tag）
git clone /home/trae/huaguduo-fix-data-audit-rebuild/fix-data-audit-5.0.0-rebuild.bundle repo
cd repo && git log --oneline -6      # 落在 fix/data-audit-5.0.0-rebuild：ff58b02 + 5 个提交（96 提交）
git checkout main && git rev-list --count main   # 91，且 HEAD=ff58b02

# 2) 12 组门禁（会有 11 拍意图内 diff → rc=1）
bash /home/trae/huaguduo-m5-handoff/runner/gates.sh /tmp/hgd-post .

# 3) 1998 拍 / 四端装载闭包 / 3000 拍
for p in titan mop tbc vanilla; do COMPAT_PROFILE=$p APL_DIR=APL/$p /home/trae/m5-tools/lua tools/apl_ticks.lua; done
COMPAT_PROFILE=titan APL_ALL=1 /home/trae/m5-tools/lua tools/apl_ticks.lua
COMPAT_PROFILE=titan APL_DIR=APL/titan HGD_TICKS=100 /home/trae/m5-tools/lua tools/apl_ticks.lua

# 4) 四端审计 / 导入 / 装载器 / 本轮回归用例
for p in titan mop tbc vanilla; do COMPAT_PROFILE=$p /home/trae/m5-tools/lua tools/apl_audit.lua; done
/home/trae/m5-tools/lua tools/apl_import_test.lua
/home/trae/m5-tools/lua tools/apl_loader_nodes_test.lua
HGD_LUA=/home/trae/m5-tools/lua /home/trae/m5-tools/lua tools/apl_data_audit_test.lua

# 5) 负向对照（基线 ff58b02 上应复现旧缺陷）
git worktree add --detach /tmp/hgd-base ff58b02 && cp tools/apl_ticks.lua /tmp/hgd-base/tools/
cd /tmp/hgd-base
HGD_NO_CLEU=1 HGD_FIRE_CLEU=1 COMPAT_PROFILE=titan APL_DIR=APL/titan /home/trae/m5-tools/lua tools/apl_ticks.lua  # 14×@CLEUFAIL
HGD_NO_TALENT_API=1 COMPAT_PROFILE=titan APL_DIR=APL/titan /home/trae/m5-tools/lua tools/apl_ticks.lua          # @LOADFAIL + specs=29
```

---

## 7. 边界声明

- **未改** `UI/`、`HUD` 相关、`Libs/`、任何 `*.toc`（门禁 §0/§2/§9/§11 可复核）。
- **未合并 main**、未打 tag、未推送、未发布；`origin/main` 位置未动。
- 未删 ActionList 行（A4 保留 85730 行；A3 的 11958 是"防御技 + 无声索引"，删除理由写在文件头）。
- 未重建逐拍基线；gates rc=1 如实报告。
- 真机结论一律留白，只登记"未实测"。

---

## 8. 交付物

| 文件 | 说明 |
| --- | --- |
| `fix-data-audit-5.0.0-rebuild.bundle` | 13 577 157 字节；`HEAD = fix/data-audit-5.0.0-rebuild = 200ecb2`、`refs/heads/main = ff58b02`、8 个 tag（`v5.0.0` annotated） |
| `fix-data-audit-5.0.0-rebuild-REPORT.md` | 本报告 |
| `SHA256SUMS.txt` | 上述文件校验 |
