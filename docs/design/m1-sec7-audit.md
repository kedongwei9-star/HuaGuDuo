# M1 · 方案第 7 节逐条核对（偏差清单）

| 项目 | 内容 |
| --- | --- |
| 原文 | `.attachments/.../UNIFY_SINGLE_PACKAGE.md`（2026-12-29 用户提供，补齐了 M1 首轮的文档缺口） |
| 核对对象 | `Core/Compat.lua` 与 M1 配套迁移（`Engine/AuraQuery/APL_Loader/Executor/UI/TOC`） |
| 修正提交 | `9a070ba` `Compat: fix 按方案 §7 补齐 flavor/距离档位/施法信息/MakeBackdrop` |
| 状态 | 已按 §7 修正可修项；有意偏差与环境缺口逐条列出，等用户裁决 |

---

## 1. 偏差清单

### 1.1 已修正（提交 `9a070ba`）

| # | 原文要求 | 修正前现状 | 处理 |
| --- | --- | --- | --- |
| 1 | §7 首段：`Core/Compat.lua` **TOC 中第一个加载** | 排在 `Libs\LibStub` / `LibCustomGlow` 之后 | 移到 TOC 第一行（Compat 不依赖 LibStub，无顺序风险） |
| 2 | §7.1.1：flavor 检测**优先 `WOW_PROJECT_ID`**，缺失时才用 `GetBuildInfo()` 兜底 | 以 `Interface` 号为主，`WOW_PROJECT_ID` 只记录不参与判断 | 加 `PROJECT_FLAVOR = {2=经典,5=TBC,11=泰坦,19=熊猫人}`，ProjectID 命中即用；不认识/缺失才走 Interface 分档。`19` 标注"待实测" |
| 3 | §7.1.1：输出 `HGD.flavor` 与能力位 | 只有 `Compat.Flavor` / `Compat.Caps`，无 `HGD.*` 口径 | 落 `HuaGuDuo.flavor` + `HuaGuDuo.C = Compat`（`HGD` 在本仓库的等价命名空间是 `HuaGuDuo`；contracts §0 禁止新增裸全局，故不新建 `HGD` 表） |
| 4 | §7.1.2：**距离档位**属屏蔽差异项 | 在 `Engine.getRange` 内直接 `CheckInteractDistance`（4 档顺序） | 下沉为 `Compat.Range(unit)`（3→2→4→1，9.9/11.1/28/30 码，无 API 或目标不存在返回 999），`Engine.getRange` 只保留对外语义 |
| 5 | §7.1.2：**施法信息**属屏蔽差异项 | 只有 `ParseSpellcast`（事件参数）与 `CombatLog`，无读条/引导查询 | 新增 `Compat.CastInfo(unit)` / `Compat.ChannelInfo(unit)`：统一返回 `name, spellID, startMS, endMS`；读条 spellID 取第 9 位、引导取第 8 位（并兼容返回表的现代端），全程 `pcall` |
| 6 | §7.1.4：面板背景统一，提供 `HGD.MakeBackdrop(frame)`；优先 `Mixin(BackdropTemplateMixin)`，最稳妥 `CreateTexture` 手拼底/边框，避免 `SetBackdrop` nil 报错 | 只有 `Media.Texture` 材质档位；UI 自绘贴图，无统一入口，也没有 `BackdropTemplate` 分支 | 新增 `Compat.MakeBackdrop(frame, opts)`：路径 A `Mixin + SetBackdrop`，路径 B `CreateTexture` 拼 1 张底色 + 4 条 1px 边线，两条都不可用返回 nil；返回 `{mode="backdrop"\|"manual"}`。注明战斗内不得对受保护帧调用 |
| 7 | §7.1.3：绝不硬报错 | `Range`/`CastInfo`/`MakeBackdrop` 尚未纳入 | 三者均 `pcall` 隔离，失败返回 `nil`/`999` |

### 1.2 有意偏差（保留，需用户裁决）

| # | 原文要求 | 现状 | 理由 / 可选方案 |
| --- | --- | --- | --- |
| 8 | §7 首段：把 `HGD_Expansion` / `VFCompat` / `HuaGuDuoIDCheck` 收敛为一个 `Core/Compat.lua` | **能力面**已收敛（三处垫片的 flavor/元组/法术/物品/专精/天赋/日志/材质全部有对应接口）；`HuaGuDuoIDCheck` 未迁入，`VFCompat` 的 `VF_*`/`WA_*` APL 别名未迁入 | IDCheck 是 `/lyid` 诊断工具（自述"上架前删除"）而非兼容层，其唯一客户端依赖 `GetSpellInfo` 已由 Compat 覆盖；`VF_*`/`WA_*` 是 APL 的调用契约（APL 数据用），应随 §8「APL 统一与运行时裁剪」一并处理。二者建议在 M2/M4 关闭，不在 M1 硬搬 |
| 9 | §7.1.2：光环差异含**来源限定** | 层数语义（`applications`/`count`/`stackCount`）已在 `AuraScan` 归一；来源限定仍在 `Engine.findAura`（`wantPlayer` + `UnitIsUnit`） | `findAura` 一次扫描要同时判「spellID / 名称 / 来源」，若把来源过滤塞进 `AuraScan`，非玩家来源会返回 nil 导致 Engine 的 `if not name then break` 提前中断。要下沉必须把整套查找下沉为 `Compat.AuraFind`（新增接口、改 Engine 循环语义）→ 建议 M2 连同引擎统一一起做 |
| 10 | §7.1.2：业务代码只调 `HGD.C.*` | 统一 API 表是同一个对象（`HuaGuDuo.C == Compat`），但 M1 迁移的调用点写的是局部 `Compat.` | 行为完全一致，差异只是命名口径。若要求字面统一，M2 一次性重命名（约 40 处引用），本轮不做以免把已验收的迁移 diff 再翻一遍 |
| 11 | §7.1.3：能力检测用 `pcall` 隔离 | 除**光环原生热路径**外全部 `pcall`；`Compat.AuraRaw` 直调 `UnitAura/UnitBuff/UnitDebuff` 未包 `pcall` | 该路径被 `Engine.findAura` 每帧扫描（单次查询最多 40 条），每帧可能上千次调用；每调用包 `pcall` 会突破 contracts §7.2 的 0.3ms 预算。基线代码同样直调，行为未变；已在 §3 风险表登记。若要绝对隔离，可改为"首次失败后降级并锁存" |
| 12 | §7.1.3：查询缺失→**默认放行** | `ItemCooldown`/`SpellCharges` 缺失视为就绪（放行）；`Range` 缺失返回 999（视为超距，不放行） | 按语义分档：物品/充能查不到时"当作可用"不会造成误判；距离查不到时若"默认放行"会让近战 AOE 对 30 码目标输出，违反"不乱放技能"的红线。若用户要求严格照抄"一律放行"，改 `Range` 返回 0 即可（一行） |
| 13 | §7.1.2：专精差异屏蔽 | `Compat.Spec*` 屏蔽了 API 差异；**专精识别**（特征技能指纹、天赋点数、中文页名映射）仍在 `APL_Loader` | 识别是游戏规则而不是 API 差异，放进兼容层会让该层无法独立测试。M1 方案 §2.2 已登记，用户已确认该边界 |

### 1.3 环境/流程缺口（无法在本机闭合）

| # | 原文要求 | 现状 | 说明 |
| --- | --- | --- | --- |
| 14 | §7.2：任何纳入的 API **先在 `D:\wow-ui-source-titan` 源码核实**存在与签名 | 未做 | 本任务沙箱是 Linux 且无 `wow-ui-source` 镜像（`DEVELOPMENT.md` §6.2：没有镜像就跳过，不要伪造）。替代证据：四端基线代码的调用点实证（M1 方案 §1.2 表）+ 存疑项标"待实测"。**这是流程偏差，需在 M6 前用镜像逐条复核** |
| 15 | §7.2：文档同步 | 本轮补齐 | 本文 + `m2-api-convergence.md` + `m1-compat-layer.md` 第 0.1/4/7/8/10 节更新 |
| 16 | §7.1.2 冷却三路「已验证」 | 与原文一致 | `C_Spell.GetSpellCooldown` → `GetSpellCooldown(ID)` → `GetSpellCooldown(名称)`，顺序与原文一致，无偏差 |

---

## 2. 与原文其他章节的冲突（需用户裁决，M1 不擅自执行）

| 原文条款 | 冲突点 | M1 现状 |
| --- | --- | --- |
| §3 / §9.1：彻底原生极简，删除 HUD、自定义发光、`Libs/`、全部 `Media/*.tga` | 用户本轮边界明确「视觉保留立体浮雕风格和 HUD，只砍冗余装饰」 | 按用户边界执行：材质只做取图单点化，一张不删、版式不改 |
| §8：APL 统一与运行时按端裁剪 | M1 明确"不做多 TOC/打包/旧分支归档" | 未执行，接口已在 `Compat` 预留（`AuraRaw`/`SpellBook` 等按端差异有单点） |
| §13：视觉精简程度/目录归类/发布节奏/旧分支归档需拍板 | 本轮只到修正与建议 | 见 `m1-compat-layer.md` §10，另加"APL 收敛方式"一项 |

---

## 3. 修正后的门禁

| 门 | 结果 |
| --- | --- |
| Lua 语法（`luac -p` 等价，Lua 5.1） | 47 文件 / 0 失败 |
| flavor 层级纪律（`node tools/check_flavor_discipline.js`） | 0 违规；允许项 35（诊断探测 + `APL_Importer` 例外）；APL 数据文件 6 处登记待 M2 |
| 兼容冒烟（`lua tools/compat_smoke.lua`，四档） | 4/4 档位通过，**220 条断言**（新增 flavor/ProjectID/别名/Range/CastInfo/ChannelInfo/MakeBackdrop 及 vanilla 端缺 API 的降级用例） |
| Node 静态 API 检查 | 仍跳过：缺 `docs/qa/api_factbase/api_facts.json`（需本机 `~/.wowdoc` 镜像），按 `DEVELOPMENT.md` §6.2 不伪造 |
| 实机加载/木桩 | 未做（需游戏客户端） |
