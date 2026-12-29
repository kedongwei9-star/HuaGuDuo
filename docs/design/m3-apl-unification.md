# M3 · APL 统一与按 flavor 裁剪（设计与验证）

| 项目 | 内容 |
| --- | --- |
| 里程碑 | M3（方案 §8 / §11） |
| 回滚点 | tag `pre-m3`（= M2 交接 HEAD `9d0a240`） |
| 提交 | `17595e5`（运行环境 + 对拍工具 + 试点 3 专精）、`7b5c278`（全量归类 + 分池装载） |
| 结论 | 通过。四端逐专精逐拍与基线 **diff = 0**（1998 条推荐读数），0 报错；四端兼容冒烟与层级纪律全绿 |
| 未做 | 实机（留 M6）；版本号（留 M5）；多 TOC 与打包（M5） |

---

## 1. 目标与做法

M3 要解决三件事：

1. **446 处 APL 直调原生 API** 必须收敛到兼容层——APL 是数据文件，逐点改会把数据变成代码。
   采用已授权的**环境注入一行法**：每个 APL 文件头 `setfenv(1, HuaGuDuo.APLEnv.<SET>)`。
2. **四端专精差异**（熊猫人武僧三系、守护德；燃烧远征/经典旧世无 DK/武僧）由装载器按 flavor 裁剪。
3. **一套交付**：APL 归入 `APL/`，不再依赖四个分支。

---

## 2. 关键事实：四端 APL 数据并非同一份

重构前对四分支同专精文件取哈希（`git show <branch>:APL_X.lua | sha1sum`）：

| 专精文件 | main(泰坦) | client/mop | client/tbc | client/vanilla |
| --- | --- | --- | --- | --- |
| APL_ElementalShaman.lua | c4515f | 2a9357 | 3c4f1f | d067f6 |
| APL_FrostMage.lua | cf1e87 | bd5ad3 | 21eba3 | a091c0 |
| APL_RetPaladin.lua | dc124b | 51f06e | 561c96 | ce4293 |
| APL_UnholyDK.lua | 61d411 | 5e6fc0 | —（无 DK） | —（无 DK） |

30 个同名专精文件在四端**无一相同**：泰坦是 3.3.5 内核 + 泰坦重编号（>1,000,000），
熊猫人是 MoP 技能组且由 `HGD_APLUtil`/`HGD_HealerCore` 两个公共判定层搭建，
燃烧远征/经典旧世各有自己的 era 技能 ID 表（例如元素萨：泰坦熔岩爆裂 60043、
熊猫人 51505、经典旧世根本没有熔岩爆裂）。

**结论**：把四端数据合并成一份，必然改变至少三端的推荐序列，直接违反验证门
「与 M0/M2 基线对比无差异」。因此 M3 统一的不是"数据文本"，而是：

- 一套**运行环境**（`Core/APLEnv.lua`：缺失 API 桥接 + 审计 + 每套数据独立注册池）；
- 一个**装载器**（`APL/APL_Loader.lua`：按 flavor 只挂载本端的池，并按能力矩阵裁专精）；
- 一致的**文件契约**（一专精一文件、文件头 2 行注入、文件尾注册到本端池）。

数据按 `APL/<titan|mop|tbc|vanilla>/` 分目录保存，正文与分支原文**逐字节一致**（仅多 2 行文件头）。

---

## 3. 方案取舍

| 方案 | 做法 | 结论 |
| --- | --- | --- |
| A 逐点桥接 | 446 处全改 `Compat.*` | 否：数据文件变代码文件，diff 不可审，冻结 4 项还要 4 份 RFC |
| B 单一数据集 | 只保留泰坦 APL，四端共用 | 否：熊猫人/远征/经典旧世技能 ID 与机制不同，会推荐放不出的技能 |
| **C 环境注入 + 按端分池（采用）** | 30 行文件头注入 + 分池 + 装载器裁剪 | 是：数据零改动、各端序列可证不变、失败可单文件回滚 |

方案 C 的风险（`docs/design/m2-api-convergence.md` §4）在本轮的落地情况：

| 风险 | 处置 |
| --- | --- |
| `setfenv` 四端可用性未实测 | 客户端内核为 5.1，`setfenv` 属标准库；**实机仍需 M6 复核**（已记风险 R1） |
| 环境转发写漏→战斗中报错 | `__index` 回退真 `_G`；只对"客户端确实没有的名字"给桥接；开审计可查未命中键 |
| 掩盖"哪些 API 真的缺失" | `HuaGuDuo.APLEnvShims` 记录实际安装的桥接名；`/hgd` 侧可读 |
| 静态检查对 APL 失效 | 保留 `tools/check_flavor_discipline.js` 的 APL 分组计数（越界项单列） |
| 与按端裁剪的文件边界冲突 | 一专精一文件、文件名不变，裁剪按目录/池粒度 |

---

## 4. 目录与加载时序

```text
APL/
├── APL_Loader.lua          # 装载器: 选池 + 能力矩阵裁剪 + 专精识别/切换
├── APL_ImportDecode.lua    # 导入串解码
├── APL_Importer.lua        # 导入沙箱(回退 APLEnvBase)
├── HGD_APLUtil.lua         # 熊猫人公共判定层(原分支文件, 未改正文)
├── HGD_HealerCore.lua      # 熊猫人治疗构建器(Expansion 依赖改指 Compat; 宏行顺序修复)
├── titan/APL_*.lua         # 30 个专精(泰坦 3.80.2)
├── mop/APL_*.lua           # 34 个专精(含武僧三系、守护德)
├── tbc/APL_*.lua           # 27 个专精(无 DK/武僧)
└── vanilla/APL_*.lua       # 20 个专精(无 DK/武僧)
```

TOC 顺序（`HuaGuDuo.toc`）：`Core/Compat.lua` → `Core/APLEnv.lua` → 第三方库 →
`Engine/AuraQuery` → HGD 数据模块 → `APL/HGD_APLUtil.lua`、`APL/HGD_HealerCore.lua` →
四套 APL 数据 → `APL/APL_Loader.lua` → 导入器 → `Executor/UI`。

> 单 TOC 会把四套数据全部读进来（定义数据，不执行业务）。M5 出多 flavor TOC 时，
> 各端只列自己那一套即可进一步省内存；装载器对"只加载了一套"同样成立（已验证）。

---

## 5. APL 运行环境（`Core/APLEnv.lua`）

### 5.1 结构

- `HuaGuDuo.APLPool.<TITAN|MOP|TBC|VANILLA>`：四端的注册池，互不可见。
- `HuaGuDuo.APLEnv.<SET>`：数据文件头 `setfenv` 的目标环境。
  - 环境里的 `HuaGuDuo` 是**门面**：读回退真表；写只有 `APLs`/`APL`/`APL_*` 留在门面，
    其余落回真表。这样四套数据各自的 `if HuaGuDuo.APL_Frost then return end` 幂等守卫互不干扰
    （否则先加载的一端会把别名占住，后续各端直接 return，池里缺专精——实测踩到过）。
  - 预置只读库（`math/string/table/pairs/...`）减少 `__index` 开销；
    **`GetSpellCooldown` 这类会被求值期屏蔽临时替换的 API 不预置**，否则 0.9s 防重荐等屏蔽会失效。
- `HuaGuDuo.APLEnvBase`：给导入沙箱用的同一套回退（桥接 + `_G`）。

### 5.2 桥接清单（只补客户端确实没有的名字）

`GetSpellInfo` / `GetSpellName` / `GetSpellTexture` / `GetSpellCooldown` / `GetSpellCharges` /
`GetSpellPowerCost` / `IsSpellInRange` / `IsSpellKnown` / `IsPlayerSpell` / `IsUsableSpell` /
`UnitBuff` / `UnitDebuff` / `UnitAura` / `UnitCastingInfo` / `UnitChannelInfo` /
`GetItemSpell` / `GetItemCooldown` / `GetInventoryItemCooldown` / `CheckInteractDistance` /
`GetNumTalentTabs` / `GetTalentTabInfo` / `GetActiveTalentGroup` / `GetNumTalentGroups` /
`GetActiveSpecGroup` / `GetSpecialization` / `GetSpecializationInfo`。

返回口径按**旧全局布局**（`GetSpellInfo` 为 rank 布局，`UnitCastingInfo` spellID 在第 9 位、
引导在第 8 位），与泰坦/远征已在实机校准的取位一致；`_G` 里已有的名字一律不覆盖，
因此泰坦/远征/经典旧世的 APL 口径零变化（这也是四端 diff = 0 的根本原因）。

### 5.3 旧版适配门面 `HuaGuDuo.Expansion`

熊猫人数据里有 8 处走 `HuaGuDuo.Expansion.*`（`GetSpellCharges` / `ParseSpellcastArgs` /
`GetAuraList`）。分支自带的 `HGD_Expansion.lua` 已被 `Core/Compat.lua` 取代，
这里提供同名的只读门面、全部转发 Compat，**不再引入第二份跨端垫片**；
已有 `HuaGuDuo.Expansion` 时不覆盖。

### 5.4 自定义导入的 APL

`APL/APL_Importer.lua` 的沙箱 `__index` 从"直接回退 `_G`"改为"先回退 `APLEnvBase`"，
桥接、禁写名单、`env._G` 隔离全部不变。导入 APL 与内置 APL 因此拿到同一份兼容层，
在缺旧全局的客户端上同样可跑。

---

## 6. 装载器裁剪（`APL/APL_Loader.lua`）

1. **选池**：`Compat.Flavor` → 同名池；未识别 flavor 兜底泰坦池并在 `APLLoader._poolName`
   记为 `TITAN`（便于 `/hgd diag` 定位，M6 复核）。
2. **能力矩阵** `SPEC_AVAIL`：按"客户端真实存在的职业/专精"裁剪，不存在的直接跳过、不报错。
   泰坦 30 / 熊猫人 34（+武僧三系、+守护德）/ 远征 27 / 经典旧世 20。
3. **专精识别**：新增武僧三系特征技能与中文名映射；德鲁伊同时认 `野性战斗` 与熊猫人的
   `野性`/`守护`；熊猫人专精索引顺序单独覆盖（`平衡/野性/守护/恢复`），其余职业共用一份。
4. 原有 `Select/Check/PreloadSpecGroups/ACTIVE_TALENT_GROUP_CHANGED` 逻辑不变，
   仅在"挂哪个池"与"哪些专精允许注册"上增加 flavor 维度。

---

## 7. 验证数据

工具：`tools/apl_ticks.lua`（新增）——四端桩 + 18 拍，逐专精调用 `APL.Callback`，
打印 `@TICK <专精> <拍号> <推荐结果>`；基线/统一版同桩同拍逐字节 `diff`。

节拍覆盖：稳态 → 冷却中 → 资源低 → 3 目标 → 6 目标 → 斩杀 → 光环全清 → 移动 →
读条 → 引导 → `ENCOUNTER_START` → `UNIT_SPELLCAST_SUCCEEDED` → `PLAYER_TARGET_CHANGED` →
`ENCOUNTER_END` → `PLAYER_REGEN_DISABLED` → `PLAYER_REGEN_ENABLED` → 冷却全部转好（切换时机）→
目标死亡。

| 端 | 专精数 | 节拍 | 推荐读数 | 与基线 diff | 报错 |
| --- | --- | --- | --- | --- | --- |
| 泰坦 38002 | 30 | 18 | 540 | **0** | 0 |
| 熊猫人 50504 | 34 | 18 | 612 | **0** | 0 |
| 燃烧远征 20506 | 27 | 18 | 486 | **0** | 0 |
| 经典旧世 11509 | 20 | 18 | 360 | **0** | 0 |
| 合计 | 111 | — | **1998** | **0** | 0 |

- 基线口径：泰坦 = M2 HEAD（`pre-m3`）根目录 APL 数据；其余三端 = 分支原始 APL 数据
  （`client/mop|tbc|vanilla`）+ 统一引擎 + 同一套环境包装，隔离出"M3 数据归类/注入/装载"的影响。
- 重新产出（任一 Lua 5.1/5.4 均可）：

```bash
# 基线(分支原始数据)
COMPAT_PROFILE=mop APL_DIR=/tmp/apl-base/mop APL_ENV=MOP APL_LOADER=0 lua tools/apl_ticks.lua > base.txt
# 统一版
COMPAT_PROFILE=mop APL_DIR=APL/mop lua tools/apl_ticks.lua > new.txt
diff base.txt new.txt
```

| 其它门 | 命令 | 结果 |
| --- | --- | --- |
| Lua 语法 | `luac -p` 等价的 `--syntax .` | 133 文件 / **0 失败** |
| flavor 层级纪律 | `node tools/check_flavor_discipline.js` | **违规 0**（允许项 35；APL 数据越界项 6，见 §9） |
| 核心层清零 | `node tools/check_flavor_discipline.js --core-zero` | 核心层 0 处，退出码 0 |
| 兼容冒烟 | `tools/compat_smoke.lua` ×4 | 72 / 74 / 68 / 55 **全过** |
| 核心层逐拍（回归 M2） | `tools/core_ticks.lua`（M0 基线 vs 统一） | 6 拍 × 38 项 **diff = 0** |
| 四套数据在同端同时加载 | `APL_ALL=1 tools/apl_ticks.lua` ×4 | **0 加载错误**，挂载结果与单套一致 |
| Node 静态 API 检查 | `node tools/api_static_check.js` | **跳过**：缺 `docs/qa/api_factbase/api_facts.json`（`DEVELOPMENT.md §6.2`，不伪造） |
| 实机 | — | **未做**（M6） |

直调计数（`check_flavor_discipline.js`）：核心层保持 **0**；APL 数据层 446 → **611**，
总数 551 → **641**。增量全部来自"仓库内现在有四套数据"（泰坦 446 + 熊猫人/远征/经典旧世 165），
不是新增直接调用；四端序列不变已由上面的逐拍对拍证明。

---

## 8. 已记录修正项（与基线不同之处，全部有意为之）

| 编号 | 内容 | 影响 | 依据 |
| --- | --- | --- | --- |
| C1 | `HGD_HealerCore` 宏行生成由 `pairs(healKeySet)` 改为声明顺序 | 宏 ID（83800xx）不再随 Lua 字符串哈希种子漂移，`/reload` 后稳定；技能选择不变 | 离线复跑三遍 md5 一致；对拍 diff=0 |
| C2 | `HGD_HealerCore` 的 `Expansion` 依赖改指 `Compat`，并新增 `HuaGuDuo.Expansion` 门面 | 熊猫人分支的 `GetSpellCharges/ParseSpellcastArgs/GetAuraList` 路径恢复可用，且不再需要第二份跨端垫片 | 方案 §7.2「版本差异只写在 Compat」 |
| C3 | 熊猫人 APL 在严格桩下原无法加载（`GetSpellTexture` 等缺失）：现由 APLEnv 桥接 | 熊猫人端 APL 从"加载即错"变为可用 | 基线复现 34 个 LOADFAIL，统一后 0 |
| C4 | APL 注册别名按池隔离（门面只截留 `APLs/APL/APL_*`） | 四套数据的幂等守卫互不干扰；`HuaGuDuo.APLs` 只暴露当前端 | 交叉加载测试：修前 mop 只剩 23 专精、tbc 2、vanilla 0；修后 34/27/20 |

---

## 9. 已知缺口与风险（M6 必读）

| 编号 | 风险 | 现状 / 应对 |
| --- | --- | --- |
| R1 | `setfenv` 与 `WOW_PROJECT_ID` 四端实机未复核 | 离线桩全绿；M6 逐端 `/hgd diag` 回填（M1/M2 已登记同项） |
| R2 | 熊猫人端缺旧全局的判定来自 M1 能力位，未实机复核 | 桥接只在"`_G` 没有"时生效；实机若存在则自动不覆盖，行为与本分支一致 |
| R3 | 未识别 flavor 兜底泰坦池 | 泰坦池是主线口径；M6 若遇未知客户端，先看 `/hgd diag` 的 flavor 行 |
| R4 | APL 数据里 6 处直调命名空间（`C_Container`/`C_Item`，均在泰坦数据） | 已登记为 APL 越界项，M4/M6 处理（改成 Compat 或加保护）；现网与基线一致 |
| R5 | 熊猫人 `HGD_HealerCore` 属分支业务代码，本轮只做最小适配 | 逐拍 diff=0 覆盖不到真实队伍/坦克选择，M6 需实机看治疗循环 |
| R6 | 单 TOC 加载四套数据的内存/加载耗时 | 属 M5 多 TOC 的优化项；当前仅多读约 700KB Lua 文本 |
| R7 | 四端数据仍是四份（未文本级合并） | 有意为之（§2）；后续若要合并，须按"单专精单次改造 + 四端逐拍对拍"推进 |

---

## 10. 回滚

- 整阶段：`git reset --hard pre-m3`（= M2 交接 HEAD，`refactor/unified` 上已打 tag）。
- 单端数据：`git revert` 对应目录（`APL/mop` 等）即可，装载器与运行环境不必回滚。
- 逆向迁移到分支：`APL/<flavor>/APL_X.lua` 去掉头部 2 行即与分支原文逐字节一致。
