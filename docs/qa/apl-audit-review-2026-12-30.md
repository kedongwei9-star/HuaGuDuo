# HuaGuDuo APL 修复分支独立复验报告

- 复验对象：`audit/apl-bugs` @ `320174c2f4e0945af15502dbaf4f737f34994ab2`（18 提交）
- 复验角色：质检（独立复验，**未改动任何产品代码**；只在 `/tmp` 里克隆、跑门禁与探针）
- 复验日期：2026-12-30
- 结论：**不通过（1 个 P0 阻断项）**；门禁与五项修复中 4 项通过、1 项部分通过（射程门有未声明缺口）、香草连击点代码层通过但 7 项实机判据 **未实测**；香草惩戒骑 31801 按通知记为 **待复验**。

---

## 0. 判定总表

| # | 复验项 | 判定 | 一句话依据 |
| --- | --- | --- | --- |
| A1 | bundle 完整性 / 身份（18 提交、尖端 `320174c`） | **通过** | SHA256 `7e162c…6259` 与 `SHA256SUMS.txt` 一致；`git bundle verify` 通过；clone 后尖端/提交数/改动量/工作区全部对得上 |
| A2 | 提交清单与 `MERGE_NOTES` §3 一致 | **通过** | `git log --reverse 51eba78..HEAD` 18 条，顺序与主题逐条一致 |
| A3 | 交付文档自洽（提交数、快照版本、统计口径） | **不通过** | `MERGE_NOTES` 仍写「12 个提交」「快照与 `4e5b710` 一致」；报告写 `unmapped 0`，工具实际 `unmapped=4`（见 QA-03） |
| B1 | `gates.sh` 全量门禁 | **通过** | 全新 clone 直接跑 **总体 rc=0**（多 TOC / 语法 142 / 纪律含 core-zero / 冒烟 72·74·68·55 / 核心逐拍 diff=0 / 逐拍 diff=0 / UI / 打包 / 音频） |
| B2 | 111 专精 1998 拍 | **通过** | `30+34+27+20 = 111` 专精 × 18 拍 = 1998；四端 `diff行=0`，对 M3 基线、对兜底 TOC、四套同载均 diff=0 |
| B3 | 四端审计（27 场景） | **通过（附口径修正）** | 810/918/729/540 = 2997 场景，errors 0、globalmiss 0、结构 0、`@RANGE` 0、`@WARN` 0；vanilla `unmapped=4` 全为 `@FROZEN`（31801） |
| B4 | 导入用例 26 条 + 装载器用例 8 条 | **通过** | `26 条, 失败 0 条` / `8 条, 失败 0 条` |
| C1 | 泰坦猫德 `SetCVar` 红线删除 | **不通过（红线达成，但引入 P0）** | `SetCVar` 写入已清零，但删掉的 `intoCatForm/leaveCatForm` **仍有 3 处调用**；猫形态 `/reload` 时加载报错、该专精不再注册（QA-01） |
| C2 | 24 个近战 APL 射程门 | **通过（mop/tbc）／未实测（vanilla 缺口）** | mop 15 + tbc 9 全部包装并可复现断言；基线 24 条 `@RANGE` → 尖端 0；但 vanilla 近战 0 处射程判定，交付说明未声明 |
| C3 | 契约 `Nodes` / §6 导入（含装载器侧） | **通过（附 4 条轻微偏差）** | 导入侧 §1/§2.2/§3/§6 齐备且兼容读取；装载器侧 `normalizeDeclarative` 可激活 Nodes-only；26+8 用例；白名单 13 个查询与契约一致 |
| C4 | 治疗 APL 行数例外 | **通过（清单准确，契约仍待裁决）** | 16 个文件行数独立复算逐项吻合（最大 tbc 神圣牧 523），非治疗最大 37 行 |
| C5 | 香草连击点 7 项实机清单 | **代码层通过／7 项全部未实测** | 取值层离线可证（新旧签名均取到 CP=5、`/hgd` 诊断不再报错）；7 条判据均为实机行为，离线不可替代（QA-06） |
| C6 | 香草惩戒骑 31801（R1 冻结） | **待复验** | 尖端仍 `@FROZEN @UNMAPPED PALADIN:RETRIBUTION` × 4 场景；按通知"修复仍在提交中"，本版不作为结论 |

---

## 1. 复验环境与可复现命令

```bash
# 0) 校验交付物
sha256sum /home/trae/huaguduo-apl-audit/audit-apl-bugs.bundle
#   7e162c5d8672d8ba685038e2c480d35077fd81330fb6b4ebd9f12793495d6259  （与 SHA256SUMS.txt 一致）
#   AUDIT_REPORT.md c35568f5…742fc6 / MERGE_NOTES.md 30dd498a…d1be  亦与 SHA256SUMS.txt 一致

# 1) 克隆（bundle 现已含全部 tag，gates.sh 可直接跑）
mkdir -p /tmp/hgd-qa && cd /tmp/hgd-qa
git bundle verify /home/trae/huaguduo-apl-audit/audit-apl-bugs.bundle
git clone -b audit/apl-bugs /home/trae/huaguduo-apl-audit/audit-apl-bugs.bundle repo2
cd repo2
git log -1 --format='%H %s'                # 320174c…
git symbolic-ref --short HEAD              # audit/apl-bugs
git rev-list --count 51eba78..HEAD         # 18
git diff --stat 51eba78..HEAD | tail -1    # 50 files changed, 2413 insertions(+), 50 deletions(-)
git status --porcelain | wc -l             # 0（工作区干净，无 detached HEAD）

# 2) 全量门禁（基线 tag 已在 bundle 内）
bash /home/trae/huaguduo-m5-handoff/runner/gates.sh /tmp/hgd-qa/gates3 /tmp/hgd-qa/repo2

# 3) 四端审计 + 用例
for p in titan mop tbc vanilla; do COMPAT_PROFILE=$p /home/trae/m5-tools/lua tools/apl_audit.lua; done
/home/trae/m5-tools/lua tools/apl_import_test.lua
/home/trae/m5-tools/lua tools/apl_loader_nodes_test.lua
```

工具链：无 `lua/luac` 二进制，沿用 M3 口径 `/home/trae/m5-tools/lua`（liblua5.4 ctypes 垫片）+ Node 18 + python3。基线逐拍数据取自 `/home/trae/huaguduo-m3-handoff/verification`（`gates.sh` 内置）。

---

## 2. 门禁复跑（B1–B4）

| 门 | 实测读数 | 判定 |
| --- | --- | --- |
| 多 TOC 校验 | 5 个 TOC（`HuaGuDuo` + 4 flavor），运行文件 4998，无缺失/多余/重复，共享段逐行一致 | 通过 |
| Lua 语法 | `checked=142 errors=0 bom=1`（BOM 为既有 `Core/Executor.lua`，与基线一致） | 通过 |
| flavor 层级纪律 | 直调 API 除白名单 2 文件外 0 处、违规 0 处；`--core-zero` 通过 | 通过 |
| 兼容冒烟四档 | 72 / 74 / 68 / 55，全 0 失败 | 通过 |
| 核心层逐拍 | `titan 核心层 diff=0`；其余三端"全部节拍无报错" | 通过 |
| 逐专精逐拍（主门） | 30/34/27/20 专精 × 18 拍，**111 专精 1998 拍，四端 diff=0** | 通过 |
| 逐 flavor TOC 逐拍 | 四端"对 M3 基线 diff=0、对兜底 TOC diff=0" | 通过 |
| 四套数据同端同载 | 四端"与单套 diff=0" | 通过 |
| UI 冒烟 | 343 / 343 / 343 / 344（+ Wrath 343） | 通过 |
| 打包 / 结构 / 哈希 / 包内复跑 | 5003 文件、5 TOC、逐条哈希复算一致；包内语法 134/0、包内冒烟与逐拍复跑一致 | 通过 |
| 随包音频 | 4851 个 mp3、7.31 MB（红线 8 MB） | 通过 |
| **总体** | **rc=0** | 通过 |

四端审计（27 场景）：

```text
titan    # scenarios=810 errors=0 unmapped=0 globalmiss=0
mop      # scenarios=918 errors=0 unmapped=0 globalmiss=0
tbc      # scenarios=729 errors=0 unmapped=0 globalmiss=0
vanilla  # scenarios=540 errors=0 unmapped=4 globalmiss=0   ← 4 条均为 @FROZEN 31801
```

`@INFO` 共 48 条：`末行非 6603` 38 条、`全部场景只返回 1 种结果` 10 条（**全部为治疗专精**，与报告口径一致；基线同为 38 + 10，本分支未新增）。

**我没有把"跑绿"当作"修对了"**，另做两组对照：

1. **基线-尖端同工具对照**（用尖端的新审计工具跑 `51eba78` 原树）：

   | 端 | 基线（51eba78） | 尖端（320174c） |
   | --- | --- | --- |
   | titan | exit=1，`@ERR` 1（毁伤贼 `C_NamePlate`）、`@STRUCT` 1（猫德重复 50334） | exit=0，0 违规 |
   | mop | exit=1，`@RANGE` 15、`@WARN` 3 | exit=0，0 违规 |
   | tbc | exit=1，`@STRUCT` 1（元素萨空宏行）、`@RANGE` 9 | exit=0，0 违规 |
   | vanilla | exit=0，`@WARN` 7（+ `@FROZEN` 31801 × 4） | exit=0，`@WARN` 0（31801 仍 4） |

   → 24 条射程门、known 门、结构缺陷、`C_NamePlate` 修复**确实生效**，不是偶然通过。

2. **负向对照**（在 `/tmp` 副本里去掉一处修复，确认断言会红）：
   - 去掉 `APL/mop/APL_BloodDK.lua` 的 `rangeGuard` → `@RANGE DEATHKNIGHT:BLOOD 超距仍推荐 id=49222`，**exit=1**；
   - 去掉香草暗牧 `Engine.isSpellKnown(PowerInfusion)` → `@WARN PRIEST:SHADOW …`，**exit=0**（`@WARN` 不阻断，见 QA-07）。

---

## 3. 逐项复核

### 3.1 【不通过】泰坦猫德 `SetCVar` 红线删除 —— QA-01（P0）

**红线目标本身达成**：

- `grep -rn "SetCVar" --include=*.lua .`（排除 `tools/`）只剩 2 处**注释**（`APL/titan/APL_FeralDruid.lua:481`、`APL/APL_Importer.lua:176`），无任何写入调用；
- `CastWindow` 仍从 `GetCVar("SpellQueueWindow")` 只读（第 33、117 行），符合"只推荐、不改用户设置"。

**但删除方式引入回归**：`intoCatForm` / `leaveCatForm` 在**同一文件里仍有 3 处调用**，与报告"无调用点（死代码）"的事实陈述相反：

```lua
513 local Manager = CreateFrame("Frame","HuaGuDuo_Cat_Manager", UIParent)
514 Manager:SetScript("OnShow", intoCatForm)     -- nil
515 Manager:SetScript("OnHide", leaveCatForm)    -- nil
523 RegisterStateDriver(Manager, "visibility", "[stance:3] show; hide")
524 if(GetShapeshiftForm() == 3) then
525 intoCatForm()                                  -- ← 加载期调用 nil
526 end
528 HuaGuDuo.APL_FeralDruid = { ... }              -- ← 报错后不再执行
```

复现证据（用仓库自带 `tools/apl_ticks.lua` 的桩，仅改初始形态，A/B 对照）：

```text
# 尖端 320174c，加载期处于猫形态（GetShapeshiftForm()==3）
@LOADFAIL .../APL/titan/APL_FeralDruid.lua:525: attempt to call a nil value (global 'intoCatForm')
# specs=29 ticks=18 errors=0          ← 30 个专精只注册了 29 个

# 基线 51eba78，同条件（桩补 SetCVar 垫片，模拟真实客户端）
# specs=30 ticks=18 errors=0          ← DRUID:FERAL 正常注册并出推荐

# 尖端 320174c，加载期非猫形态
# specs=30 ticks=18 errors=0          ← 现有门禁全部落在这一口径，所以测不出来
```

影响：`HuaGuDuo.APL_FeralDruid` 注册语句在 525 行之后，报错即中断 → `HuaGuDuo.APLs.DRUID.FERAL` 缺失；`APLLoader.Select()` 找不到该专精直接 `return nil` → **本次会话泰坦猫德全程无推荐**（不是降级 6603，是 HUD 不亮）。
触发条件：在猫形态下 `/reload`（含改设置后重载）；登录本身不在形态，不受影响。

判定：**不通过**。红线删除必须保留，但需补回"空实现/删除调用点"，并给门禁加"加载期形态≠0"的用例（见 §5 打回条件）。

### 3.2 【通过（mop/tbc）／未实测（vanilla 缺口）】24 个近战 APL 射程门

- 覆盖与声明一致：`APL/mop/` **15 个**、`APL/tbc/` **9 个**，共 **24 个**文件含 `Callback = rangeGuard(APLCallback_X)`，且每个文件都有 `local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end` 兜底别名；
- 清单与近战专精集合吻合：mop 15（三系战士、三系 DK、三系盗贼、增强萨、猫德、守护德、酒仙、踏风、防骑）；tbc 9（三系战士、三系盗贼、增强萨、猫德、防骑）；`APL/{mop,tbc}/APL_RetPaladin.lua` 未包装（R1 冻结，与声明一致，已核）；
- `U.rangeGuard` 语义核对（`APL/HGD_APLUtil.lua:127-138`）：非数字/≤0/6603 直接放行；无目标或目标死亡放行；`Compat.SpellInRange(id,"target") == 0` 才降级 6603；`nil` 放行 —— 与 `Executor` 的 `SpellInRange==0` 口径一致，不会把"无射程/查不到"误判成超距；
- 审计 `@RANGE` 近战清单与包装集合**完全一致**（mop 15 / tbc 9）；基线 24 条违规 → 尖端 0 条；去掉一处包装可复现（负向对照 exit=1）。

**未声明的缺口**：`APL/titan/` 与 `APL/vanilla/` **各 0 处** `rangeGuard`。titan 另有自有判定（9 个文件用 `inMeleeRange`、32 处 `IsSpellInRange`），而 **vanilla 全部 20 个专精 0 处射程判定**。交付说明只写"冻结惩戒骑与远程/治疗有意不加"，未提 vanilla 近战仍会"提示了但放不出"。是否补需要产品/契约裁决（vanilla 客户端可能不提供 `IsSpellInRange`，`Compat.SpellInRange` 会返回 `nil` → 门恒放行，属"加了也无效"），但**口径必须在文档里说清**，不能默认已全覆盖。

### 3.3 【通过（附 4 条轻微偏差）】契约 `Nodes` / §6 导入

| 契约条款 | 实现 | 复核 |
| --- | --- | --- |
| §1 顶层 `Nodes` | 导入侧 `compileNodes`（`APL/APL_Importer.lua:729`）；装载器侧 `APLLoader.normalizeDeclarative`（`APL/APL_Loader.lua:609-630`） | 与契约一致；Nodes-only 可激活 |
| §2.2 命名表节点 | `normalizeNode`：`id/kind/name/icon` 落位，`kind` 缺省 `spell`、`name` 必填 ≤64、`enabled=false` 跳过 | 一致 |
| §2.3 节点约束 | 重复 id 后者忽略（`APL_WARN_DUP_ID`）；>64 行只警告；6603 缺失自动补 | 偏差①：契约写"6603 必须是最后一行"，实现为"自动补"，宽松于契约（可接受，需契约确认） |
| §3.1–3.3 条件 | `checkCondSymbols` 静态白名单 → `loadstring` + `setfenv(受限 env)`；单条 >2 KB 拒绝；求值抛错跳过节点，单拍 >3 次回退 6603 | 一致；另测 `Engine["x"]` 括号写法会被判 `APL_ERR_UNKNOWN_SYMBOL`（裸 `Engine` 不在白名单），未发现绕过 |
| §3.2 白名单 | 13 个 `Engine.*` + 6 个包装 + `MAX_COMBO_POINTS/MAX_POWER` | 与契约表 13 项**一致**（报告正文写"12 个"，属笔误） |
| §6 版本字段 | `schemaVersion` 主版本≠1 拒绝、`minAddonVersion` 高于当前拒绝、`gameVersion` 仅警告；`select(4, GetBuildInfo())` 显式多返回值（D11 已修） | 一致 |
| §6 "未知节点字段 → 忽略并警告" | 实际静默忽略，无警告 | 偏差②（低） |
| §3.3 "记 APL_ERR_EVAL" | 只计数、未输出该错误码 | 偏差③（低） |
| §2.2 `note` ≤128 | 未校验 | 偏差④（低） |

兼容读取符合声明：同时给出 `Callback + ActionList` 时完全走原路径（D13 用例）；装载器侧对命令式对象零改写（B1 用例）。用例实测：导入 **26/26**、装载器 **8/8**。

补充观察（低）：`normalizeDeclarative` 编译失败时 `print` 后原样返回，而 `APLLoader.Check()` 是周期调用，坏 Nodes 对象会导致**每次 Check 重复打印**；同时 loader 侧只补 `Callback/ActionList`，不校验 `schemaVersion/minAddonVersion`（与报告"装载器侧只补运行时形态"的口径一致，但与 §6 的"版本字段"能力不对等，需要在合并说明里写清）。

### 3.4 【通过（清单准确，契约仍待裁决）】治疗 APL 行数例外

用工具自带 `APL_AUDIT_ROWS=1` 独立复算 111 个专精的 `ActionList` 行数，16 个治疗文件与报告 §8.4 表**逐项吻合**：

```text
tbc  HOLY_PRIEST 523 | DISC_PRIEST 522 | RESTO_SHAMAN 428 | HOLY_PALADIN 382 | RESTO_DRUID 381
titan RESTO_DRUID 323 | mop HOLY_PALADIN 322 | mop HOLY_PRIEST 292 | titan HOLY_PRIEST 276
mop  RESTO_SHAMAN 259 | titan HOLY_PALADIN 240 | mop DISC_PRIEST 233 | mop RESTO_DRUID 228
mop  MISTWEAVER 198 | titan RESTO_SHAMAN 190 | titan DISC_PRIEST 189
非治疗最大：mop PRIEST:SHADOW 37 行
```

契约 `contracts/apl_schema.md` §2.3 确实写"单专精 ActionList ≤ 64 行"，冲突真实存在。"不可拆（拆即改语义）"的定性我认同：这些行是同一技能按"目标/焦点/预读/引导裁剪"展开的虚拟行，`Callback` 返回虚拟 ID，拆表就没有单一有序 ActionList 可注入。
判定：**通过**（例外清单可用于评审），但这是**未裁决的契约偏差**，不能算"已解决"，需契约方给结论（按角色分类放宽 / 后续模板压缩）。

### 3.5 【代码层通过／7 项实机全部未实测】香草连击点

代码复核（4 个文件：`APL/vanilla/APL_FeralDruid.lua`、`{Combat,Sub,Mutilate}Rogue.lua`）：

- 统一 `comboPoints()`：`pcall(GetComboPoints,"player","target")` → 失败或无返回值再 `pcall(GetComboPoints)` → 仍拿不到退回 `UnitPower(...,4)`；结果 clamp 到 0..5；
- 残留的 `UnitPower(unit,4)` 只剩**兜底路径与注释**，无"只读 UnitPower"的旧写法；
- 猫德 `debug()` 的 `Engine.getEnergy()` 改为 `UnitPower("player",3)`。

离线我做的补充证据（自建探针，未改产品代码）：

| 实验 | 结果 |
| --- | --- |
| 模拟"连击点只走 GetComboPoints、`UnitPower(unit,4)` 恒 0"的香草语义 | 4 个专精均能取到 CP，不抛错 |
| 模拟老客户端签名（带参调用直接报错） | 回退到无参调用成功，取到 `CP=5` |
| `/hgd` 诊断 `debug()` | 基线：`attempt to call a nil value (field 'getEnergy')`；尖端：正常输出"连击点=…" |
| 强制 `autoBurst=false` 后对比 CP=1 / CP=5（猫德） | CP=1 → `9830`；CP=5 → `22829`（凶猛撕咬）→ 5 星分支确实由连击点驱动 |

**但报告 §9.6 的"离线补强"推断不成立**：审计 `nocd-cp1` 与 `nocd-cp5` 对 4 个专精返回**完全相同**（猫德均 `9000001`、三系盗贼均 `6774`）；根因是桩里 `cd(id)` 会减去 `GCD`（`getSpellCD(61304)`），场景级 `S.cdAll` 同时把 GCD 设为 5 → `cd(猛虎)=5-5=0`，爆发门恒开，CP 分支不可达。因此"香草单结果专精 6→0"是**其它新场景**（all-buffs/form/pet）带来的，**不能作为连击点生效的证据**。

7 项实机判据（报告 §8.5）逐条状态：

| # | 判据 | 状态 | 离线能到哪一步 |
| --- | --- | --- | --- |
| 1 | 猫德木桩 2 分钟：5 星推割裂/凶猛撕咬，不出现"满星仍推撕碎" | **未实测** | 定向实验（关爆发）CP=5 → 凶猛撕咬，方向正确，但非实机序列 |
| 2 | 战斗贼：切割断档前推切割、5 星推刺骨 | **未实测** | 桩里 CD 行优先，CP 影响被掩盖 |
| 3 | 敏锐贼：5 星推刺骨/割裂，不重复刷切割 | **未实测** | 同上 |
| 4 | 毁伤贼：5 星推毒伤/割裂 | **未实测** | 同上 |
| 5 | 切目标后连击点归零重算，不沿用旧点 | **未实测** | 桩 `GetComboPoints` 与目标无关，无法模拟 |
| 6 | 猫德 `/hgd` 诊断不再报 `Engine.getEnergy` | **通过（离线）** | 基线报错 → 尖端正常，见上表 |
| 7 | 副本 BOSS 战推荐不抖动、不断档 | **未实测** | 无法离线 |

### 3.6 【待复验】香草惩戒骑 31801

- 尖端仍是 `@FROZEN @UNMAPPED PALADIN:RETRIBUTION id=31801`，场景为 `all-cd` / `no-power` / `nocd-cp1` / **`nocd-cp5`**（报告 §9.7 只写 3 个场景，漏了 `nocd-cp5`）；
- 机制与危害成立：`31801`（命令圣印）不在 `ActionList` → `Executor.mapSpellToIndex` 落空 → 推荐清空（HUD 熄灭）；`titan/mop/tbc` 惩戒骑未复现；
- 按通知"**香草惩戒骑 31801 的 R1 单点修复还在提交中**"，本版不作为结论，记 **待复验**；复验条件见 §5。

---

## 4. 缺陷单

| 编号 | 级别 | 对象 | 现象 | 证据 | 建议（不含代改） |
| --- | --- | --- | --- | --- | --- |
| **QA-01** | **P0 阻断** | `APL/titan/APL_FeralDruid.lua:514/515/525` | 删除 `intoCatForm/leaveCatForm` 后仍被调用；猫形态 `/reload` 时文件加载报错，`DRUID:FERAL` 不注册，泰坦猫德整场无推荐 | `@LOADFAIL …:525 attempt to call a nil value (global 'intoCatForm')`，`specs=29`（基线同条件 30）；非猫形态 `specs=30` | 保留红线删除，补回空实现或删掉 3 处调用；并给门禁加"加载期 `GetShapeshiftForm()≠0`"用例，否则同类问题仍然测不出 |
| **QA-02** | 待复验 | `APL/vanilla/APL_RetPaladin.lua` | `31801` 不在 `ActionList`，4 个场景 `@UNMAPPED` → HUD 熄灭 | `@FROZEN @UNMAPPED PALADIN:RETRIBUTION …id=31801` × 4 | 解冻补行（R1 放行后）；复验需 tu 端实机 + 审计 `@UNMAPPED` 归零 |
| **QA-03** | 低（文档） | `MERGE_NOTES.md`、`AUDIT_REPORT.md` | ①`MERGE_NOTES` §1 仍写"12 个提交"（实为 18）；②§4 合并顺序 `cherry-pick 51eba78..4e5b710` 漏掉后 6 个提交；③§8 写"报告快照与 `4e5b710` 一致"（实际更新到 `320174c`）；④报告 §8.1/§9.4 称两函数"无调用点（死代码）"，实测 3 处调用；⑤§9.11 写 `unmapped 0`，工具输出 `unmapped=4`；⑥§9.7 场景少了 `nocd-cp5`；⑦§3.2 白名单写"12 个"，实为 13 个 | 逐条给出正确读数 | 改文档，不要改代码；合并前必须让文档读数与工具输出一致 |
| **QA-04** | 低（覆盖/口径） | `APL/vanilla/APL_*.lua` | vanilla 20 个专精 0 处射程判定，交付说明只声明"冻结惩戒骑与远程/治疗不加" | `grep -rl rangeGuard APL/vanilla` = 0；`IsSpellInRange` 0 处 | 契约/产品裁决是否补；无论补不补，文档要写明"vanilla 近战未覆盖及原因" |
| **QA-05** | 低（契约） | `APL/APL_Importer.lua` | 与契约 4 处轻微偏差：未知字段无警告、无 `APL_ERR_EVAL` 输出、6603 由"必须末行"改为自动补、`note` 未校验长度 | 见 §3.3 | 契约方确认"宽容实现"是否可接受，或补齐 |
| **QA-06** | 中（验证手段） | `tools/apl_audit.lua` + 报告 §9.6 | 审计 `nocd-cp*` 场景因 GCD 被同置冷却导致爆发门恒开，`cp1/cp5` 输出完全相同；报告据此推断"决策随连击点变化"不成立 | 见 §3.5 trace | 修桩（GCD 与技能 CD 分开注入）或撤回该推断，把连击点明确列为纯实机项 |
| **QA-07** | 低（门禁） | `tools/apl_audit.lua` | `@WARN` 不阻断（exit=0），缺 known 门这类回归不会被 CI 拦住（负向对照 exit=0） | 见 §2 负向对照 2 | 至少把"非冻结专精的 `@WARN` 数量不得增加"做成基线比对 |

---

## 5. 打回意见与复验条件

**打回理由**：QA-01 是加载期 P0，且现有门禁（gates + 27 场景审计）全部在"非猫形态"口径下运行，属于"跑绿但线上会坏"，不能放行。

**放行前必须满足**：

1. `APL/titan/APL_FeralDruid.lua` 不再有悬空调用（保持 `SetCVar` 清零）；重跑 `gates.sh` **rc=0**；
2. 提供"加载期 `GetShapeshiftForm()==3`"的加载用例（`tools/apl_ticks.lua` 桩支持 `S.form`），四端均 `@LOADFAIL=0`、`specs` 数量与默认口径一致（111）；
3. QA-02（31801）修复到位后：vanilla 审计 `unmapped` 归零（不再是 `@FROZEN`），并附香草实机一次；
4. QA-03 文档读数与工具输出对齐（提交数 18、快照 `320174c`、`unmapped` 实际值、白名单 13 个、`nocd-cp5`）；
5. QA-04 在合并说明里显式登记"vanilla 近战射程门未覆盖"及原因。

**香草连击点 7 项**：在 M6 按 §3.5 表逐条实机执行；未执行前，结论只能是"代码层通过、实机未实测"，不得写成"通过"。

**合并提醒（非本分支缺陷）**：`MERGE_NOTES` §1 称 `origin/refactor/unified` 已前进到 `ea7c7ce` 且删除了 `gates.sh` 依赖的 `tools/` 脚本。本沙箱无法访问该远端，**无法核实**；合并前需确认目标分支是否仍有 `check_toc.py / core_ticks.lua / ui_smoke.lua / package.py / check_voice.py`，否则本次全部回归读数无法复跑。

---

## 6. 复验边界（如实声明）

- 未实机：四个客户端（泰坦 38002 / MoP / TBC / Vanilla）全部未上机，实机类判据一律"未实测"，不做替代性结论；
- 未验证真机 API：`GetComboPoints` 真实返回值、`IsSpellInRange` 在香草端是否存在、`SetScript(nil)` 的客户端行为，均以桩/静态推断为限；
- 未改产品代码：所有实验在 `/tmp/hgd-qa/repo2` 及其副本中进行，仅改了桩/探针与副本里的一处包装做负向对照；本仓库只新增 `docs/qa/` 报告；
- 未做设计裁决：治疗行数上限、vanilla 射程门、R1 冻结解冻均只给结论与证据，不代开发决定。

原始输出见 [复验证据摘录](computer:///workspace/HuaGuDuo-qq221p7y/docs/qa/evidence/apl-audit-2026-12-30.md)。
