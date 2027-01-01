# M2 核心层收敛报告（Engine / AuraQuery / Executor → Core/Compat.lua）

| 项目 | 内容 |
| --- | --- |
| 分支 | `refactor/unified` |
| 起点 | `24158ee`（M1 交接 HEAD，12 提交前史保留） |
| 代码改动终点 | `518560e`（核心层清零）；其后只有文档提交 |
| 交付 HEAD | 以 `/home/trae/huaguduo-m2-handoff/HEAD.txt` 为准 |
| 提交数 | 代码 7（`ea64cc8` … `518560e`）+ 文档 2（本报告与一次更正） |
| 范围 | 方案 §3 的 Step 0 / Step 1 / Step 2（批次②-1/②-2/②-3） |
| 结论 | 核心层 14 个跨版本敏感 API 直调 **81 → 0**；四道验证门全过；Executor 逐拍对拍缺席已登记为工具缺口 |

---

## 1. 提交清单（做了什么 / 为什么）

| 提交 | 内容 | 为什么 |
| --- | --- | --- |
| `ea64cc8` | Compat v2：新增 `SpellInRange` / `SpellPowerCost` / `IsUsable` / `CheckInteractDistance` / `WithCooldownMask`，`SpellCooldown` 支持求值期屏蔽 | Step 1/2 的前置缺口（射程 34 处、资源门 2 处、开关屏蔽） |
| `74bc44a` | Step 0：`check_flavor_discipline.js` 增加「直调原生 API 清单」+ `--core-zero`；`m2-api-convergence.md` 补 §1.4 冻结快照 | 先固化计数，否则后续三步无法判断"减了多少、是否清零" |
| `ba9552f` | Step 1：Engine 10 处 + AuraQuery 9 处改走 Compat；Compat v3（`SpellCastTime` 改每次直查）；删除业务层的 `IsSpellInRange`/`CheckInteractDistance`/`UnitDebuff` 存在性探测 | 核心层剩余只读调用统一到兼容层，版本判断不再散落业务文件 |
| `e362a81` | 新增 `tools/core_ticks.lua`（6 拍 × 38 项读数，基线 vs 统一逐字节对拍）+ `DEVELOPMENT.md §6.3` | 语义等价必须有可复现证据，语法/兼容冒烟覆盖不到调用点 |
| `51de9bf` | ②-1 只读判定 26 处：读条/引导取位、射程、光环扫描、图标、读条时间 | 风险最低的一批，独立可回滚 |
| `074e177` | ②-2 文本与诊断 21 处：推荐日志/战斗日志/检测器/绑定校验/宏解析的名称与 spellID | 元组取位不再在业务层各写一份，诊断输出四端一致 |
| `518560e` | ②-3 释放前置 12 处 + `withCastOffMask` 结构收敛（删除自建 `_G.GetSpellCooldown` 接管） | 禁区只做取数改桥；自建全局接管在现代端会凭空造单例（taint 风险），下沉到 Compat |
| `89055da` | 新增 `docs/design/m2-convergence-report.md`（本文件） | 证据链留档，供 M3/M6 复核 |

## 2. 关键映射与语义核对

| 原直调 | 收敛后 | 语义核对要点 |
| --- | --- | --- |
| `GetSpellInfo(id)` 仅取名 | `Compat.SpellName(id)` | 名字是静态数据，Compat 缓存；未知名返回 nil，与旧全局一致 |
| `GetSpellInfo(...)` 第 7 位 spellID | `Compat.SpellInfo(...)` 第 6 位 spellID | Compat 统一 rank/flat 两种布局，业务层不再数位置 |
| `select(4, GetSpellInfo(id))` 读条毫秒 | `Compat.SpellCastTime(id)`（秒） | 唯一消费点是 `>0` 判定，秒/毫秒不影响结论；`getCastTime` 仍返回秒 |
| `UnitCastingInfo/UnitChannelInfo` 解包 | `Compat.CastInfo/ChannelInfo` → `name, spellID, startMS, endMS` | 读条 spellID 第 9 位 / 引导第 8 位的错位只在 Compat 内处理 |
| `UnitBuff/UnitDebuff(unit,i)` | `Compat.AuraScan(unit,i,isDebuff)` | 返回归一化 10 值；原代码在光环扫描处使用 name/count/duration/exp/spellID，位置与归一化口径一致 |
| `IsSpellInRange(id[, name])` 两段查询 | `Compat.SpellInRange(id, unit)` | 名称兜底已内置；缺接口返回 nil = 不拦，与原"仅在明确 0 时拦"一致 |
| `GetSpellCooldown(q)` | `Compat.SpellCooldown(q)` | 返回 `start, duration, enabled`；全路径不可用返回 nil（原值也是 nil 系） |
| `GetSpellTexture(id)` | `Compat.SpellTexture(id)` | 先命名空间再旧全局，最后退图标 |
| `pcall(IsUsableSpell, id)` | `Compat.IsUsable(id)` | `nil` = 该端无接口；`canUse` 放行、`isUsable` 判否，与改动前 pcall 失败分支一致 |
| 自建 `_G.GetSpellCooldown` 包装 | `Compat.WithCooldownMask(ids, names, fn)` | `HGD_castOffMask` 仍由 Executor 设/恢复（APL 契约）；`(ok,res)` 返回语义不变；现代端不再造全局 |

## 3. 验证数据（全部门禁）

| 门 | 命令 | 结果 |
| --- | --- | --- |
| Lua 语法 | `python3 /tmp/lua54.py --syntax .`（ctypes 调 liblua5.4 的 `luaL_loadbufferx`） | **48 文件 / 0 失败** |
| flavor 层级纪律 | `node tools/check_flavor_discipline.js` | **违规 0**；允许项 35（诊断 + 已登记例外）；APL 越界项 6（M1 已登记） |
| 核心层清零 | `node tools/check_flavor_discipline.js --core-zero` | **核心层 0 处**，退出码 0 |
| 兼容冒烟 | `COMPAT_PROFILE=<titan\|mop\|tbc\|vanilla> … tools/compat_smoke.lua` | **72 / 74 / 68 / 55 断言全过** |
| 离线逐拍（泰坦） | `core_ticks.lua`：`ENGINE_IMPL=baseline`（tag `m0-baseline-main`）vs `unified` | **6 拍 × 38 项读数 diff = 0**（stdout 逐字节一致） |
| 离线逐拍（另三档） | `COMPAT_PROFILE=mop\|tbc\|vanilla ENGINE_IMPL=unified` | **6 拍全部无 ERR**（基线在这三档依赖旧全局，本就无法加载，只做统一版冒烟） |
| Node 静态 API 检查 | `node tools/api_static_check.js` | **跳过**：缺 `docs/qa/api_factbase/api_facts.json`（ENOENT），按 `DEVELOPMENT.md §6.2` 不建、不伪造事实库 |

### 3.1 直调计数变化（工具口径，14 个跨版本敏感 API）

| 分组 | 冻结基线 | M2 后 | 变化 |
| --- | --- | --- | --- |
| 合计 | 551 | **470** | −81 |
| `Engine.lua` | 10 | 0 | −10 |
| `AuraQuery.lua` | 9 | 0 | −9 |
| `Executor.lua` | 62 | 0 | −62 |
| 核心层小计 | 81 | **0** | −81 |
| `APL_*.lua` | 446 | 446 | 0（M3） |
| `UI.lua` | 19 | 19 | 0（M4） |
| `HGD_*.lua` | 5 | 5 | 0（后续） |

### 3.2 与方案文档 592 口径的对账

| 口径 | 值 | 说明 |
| --- | --- | --- |
| 方案 §1.2 宽口径 | 592 | `9a070ba` 时点，含注释行与诊断 allow 块 |
| 本机宽口径复算 | 594 | 同规则在 `ea64cc8` 复算；差 2 处来自 `AuraQuery` 的注释改写 |
| 工具冻结口径（严格） | **551** | 排除纯注释行与 `--@compat-allow … --@compat-end` 块 |
| 差 43 处去向 | 43 | 诊断只读探测（`/hgd env`、`datadiag`）+ 说明性注释 |

结论：两个口径不矛盾，592 是"文本提及总数"，551 是"真实调用点数"，M2 以 551 为基线递减。

## 4. 遗留风险

| # | 风险 | 影响 | 现状/缓解 |
| --- | --- | --- | --- |
| 1 | **Executor 无离线逐拍对拍** | 释放层回归只能靠实机 | 缺口已登记：`withCastOffMask`/投递链依赖受保护帧与硬件点击事件，离线桩无法复现。替代验证 = 逐点映射核对 + 语法 + 四档冒烟 + M6 实机（工程手套/饰品/药水/CD 段、技能开关屏蔽、0.9s 防重荐、引导粘性） |
| 2 | `Compat.SpellCastTime` 改为每次直查 | 读条判定每帧多几次原始 API 调用 | 静态字段仍走 `SpellInfo` 缓存；读条时间因真机校准记录"随急速变化"而刻意不缓存。M6 需复核 P95 帧耗 |
| 3 | `Compat.SpellCooldown` 在泰坦优先 `C_Spell.GetSpellCooldown` | 若命名空间与旧全局的 `enabled` 语义不同，暂停型 CD 分支可能变化 | M6 需实测"暂停型 CD"技能；发现差异只改 Compat 一处 |
| 4 | APL 数据 446 处仍直调旧全局 | 熊猫人端在 M3 之前仍跑不起来 | 跨阶段依赖，M2 不宣称多端可用；M3 环境注入所需的 Compat 接口已就绪 |
| 5 | 泰坦 `GetSpellInfo` 布局为**推定的 rank 位** | 若实为 flat，则基线 `getCastTime` 一直读到 minRange(0)，统一版属"修正"而非"等价" | 对拍桩按 rank 布局构造（基线取第 4 位）；M6 用 `/hgd env` 回填实测，若不符只改桩与文档，不改业务代码 |
| 6 | `UI.lua` 19 处、`HGD_*.lua` 5 处未收敛 | 现代端面板/HUD 可能取不到图标与冷却 | M4 范围；Compat 对应接口齐备 |

## 5. 保守取舍清单（均与已确认方案一致、可回滚）

1. **不扩充 14 API 清单**：`IsUsableSpell`/`CheckInteractDistance` 已进 Compat 并一并在核心层收敛，但不改文档冻结口径；验证用 grep 确认核心层这两项残留为 0。
2. **不动 UI/HGD**：19 + 5 处留给 M4，避免同一处改两遍；`--core-zero` 只约束 Engine/AuraQuery/Executor。
3. **不动目录结构**：Core/APL/UI/Data/Media 的迁移放在 M3/M4 打包期，M2 只依赖 M1 已建的 `Core/Compat.lua`。
4. **不动版本号**：留 M5。
5. **保留 `HGD_castOffMask` 全局**：它是 5 个治疗 APL 的既有契约（按行 ID 读开关），只把 `_G.GetSpellCooldown` 接管下沉到 Compat。
6. **保留 `Executor` 的 datadiag 直调块**（`--@compat-allow`）：该段用于"插件值 vs 原始接口"对拍，改走 Compat 会失去对拍意义。
7. **`Compat.SpellCastTime` 选择"不缓存"而非"改文档"**：宁可持续优化读条读取，也不把可能随急速变化的读数固化。
8. **未改 `Libs/`、未手写 `tools/` 产物**：`api_facts.json` 缺失时按 §6.2 跳过并如实标注。

## 6. 跨阶段依赖（M3/M4/M6 需要知道的）

- **M3（APL 451 处）**：环境注入只需覆盖 `GetSpellInfo` / `GetSpellTexture` / `GetSpellCooldown` / `IsSpellKnown` / `UnitBuff/UnitDebuff/UnitAura` / `UnitCastingInfo/UnitChannelInfo`；Compat 侧接口已全部就绪（v3）。`setfenv` 可用性仍未实测，属 M3 前置门。
- **M4（UI 19 处）**：直接用 `Compat.SpellTexture/SpellInfo/SpellCooldown/CastInfo`，无需新增接口。
- **M6（实机）**：必须覆盖 Executor 释放路径（本阶段唯一无离线对拍的模块）与 `SpellCastTime` 实时性、暂停型 CD、`GetSpellInfo` 布局回填。
- **打包**：本次没有新增/移动需要进 TOC 的文件（`tools/core_ticks.lua` 属开发工具，不进 TOC）。

## 7. 交接

- HEAD：以交接包的 `HEAD.txt` 为准（代码改动终点 `518560e`，其后只有本文档提交）
- 交接包：`/home/trae/huaguduo-m2-handoff/`（`huaguduo-m2.bundle` + `SHA256SUMS.txt` + `HEAD.txt` + `HANDOFF.md`），含 `refactor/unified`、`main`、`client/mop|tbc|vanilla` 与 4 枚 `m0-baseline-*` tag。
- 远端推送：本环境无远端凭据，未推送（`ls-remote` 只读可用，远端 `refactor/unified` 落后）；推送方式见交接包 `HANDOFF.md`。
