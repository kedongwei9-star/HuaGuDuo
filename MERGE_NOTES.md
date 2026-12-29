# MERGE_NOTES：`origin/refactor/unified`（`ea7c7ce`）tools 缺失审计

| 项目 | 内容 |
| --- | --- |
| 审计对象 | `origin/refactor/unified` = `ea7c7ceb2cb0e19a2671073231b1a0d3425bc915`（`feat: update workspace`，作者 大咕咕，2026-12-29 14:39） |
| 审计基线 | 本仓库 `m6/hud-spec` = `ca6e745`（58 提交，完整历史） |
| 审计结论 | **既不是误删，也不是迁移**：该分支停在 M2 早期，`tools/` 下后加的门禁脚本从未在它上面存在过 |
| 处置 | **本地一律以 `ca6e745` 为准**，不 merge / 不 rebase 到 `ea7c7ce`；`origin` 侧由发布运维从最终 bundle 推送覆盖 |
| APL 分支 | **未动**（`client/mop`、`client/tbc`、`client/vanilla`、`refactor/unified` 全部分支未改、未推送；本次仅 `git fetch` 拉取只读引用） |

## 1. 关键事实

1. `ea7c7ce` 只改了一个文件：`.../file_sw-9o-mfc.y0mo_UNIFY_SINGLE_PACKAGE.md`（+267 行），**没有任何删除**。
2. `git merge-base ca6e745 ea7c7ce` = **`24158ee`**（M2 早期“方案第 7 节逐条核对”），即两者在 21 个提交处分叉：
   `ea7c7ce` 侧只有 1 个提交（上面那个文档），`ca6e745` 侧另有 **38 个提交**（M3–M6：APL 统一、表现层收敛、多 TOC 打包、驱散、HUD 调度、语音、本轮复验）。
3. `git log --diff-filter=D ea7c7ce -- tools` → **空**：该分支历史上从未删除过 `tools/` 下任何文件。
4. 审计报告里的 “≈ -27964 行” 已定位到具体比较范围：`git diff --shortstat 51eba78..ea7c7ce`
   = `5034 files changed, 1925 insertions(+), 27964 deletions(-)` —— 这是**方向**造成的读数，不是删除动作：
   该范围以 `ea7c7ce` 为目标，等于“把本线（51eba78）的 27964 行拿掉才能变成 M2 老分支”；
   反向 `51eba78` 相对 `ea7c7ce` 是 `+27964 / -1925`。参考：`ca6e745..ea7c7ce` = `+1926 / -28214`，
   `24158ee..ea7c7ce`（该分支自身）= `1 file changed, 267 insertions(+)`，`56086c3..ea7c7ce` = `+2245 / -204`。
   `tools/` 单目录在 `ea7c7ce..ca6e745` 方向是 **10 A + 2 M，+4700 / -14**，也不是删除。

## 2. `ea7c7ce` 的 tools（5 个，均为 M2 期已有）

```
tools/api_static_check.js
tools/build_api_factbase.js
tools/check_flavor_discipline.js
tools/compat_smoke.lua
tools/extract_apidocs.lua
```

## 3. 缺失文件清单与引入提交（全部在 M3–M6，都在 merge-base 之后）

| 文件 | `ea7c7ce` | `ca6e745` | 引入提交（在本线） | 说明 |
| --- | --- | --- | --- | --- |
| `tools/core_ticks.lua` | 无 | 有 | `e362a81` | 核心层逐拍对拍（门禁第 4 组） |
| `tools/ui_smoke.lua` | 无 | 有 | `c09e523`（M4 目录归位） | 表现层加载冒烟（门禁第 9 组 + 本轮施法条断言） |
| `tools/package.py` | 无 | 有 | `61567c5` | 白名单打包/哈希复算（门禁第 10 组） |
| `tools/check_toc.py` | 无 | 有 | `a6547ed` | 五 TOC 校验（门禁第 0 组） |
| `tools/apl_ticks.lua` | 无 | 有 | `17595e5` | APL 逐专精逐拍（门禁第 5/6/7 组） |
| `tools/check_voice.py` | 无 | 有 | `c029de1` | 随包音频门禁（门禁第 12 组） |
| `tools/gen_voice.py` | 无 | 有 | `c029de1` | 语音索引/音频生成器 |
| `tools/voice_extra.txt` | 无 | 有 | `51eba78` | 语音补充名单（`圣光之锤` 等） |
| `tools/__pycache__/check_toc.cpython-313.pyc` | 无 | 有 | 随 `check_toc.py` 入库 | 生成缓存（历史既有，非门禁依赖） |
| `tools/__pycache__/gen_voice.cpython-313.pyc` | 无 | 有 | 随 `gen_voice.py` 入库 | 同上 |

同名的 2 个文件也不是“被回退”，而是后续增强未同步到旧分支：`tools/check_flavor_discipline.js`（+207/-…）、
`tools/compat_smoke.lua`（+61/-…），合计 `+254 / -14`。

## 4. 本地 gates 依赖完整性（工作区 `ca6e745` 树，逐项实跑）

| 工具 | 结果 |
| --- | --- |
| `python3 tools/check_toc.py` | exit=0（5 TOC，无缺失/多余/重复，共享段逐行一致） |
| `python3 .../syntax_check.py .` | exit=0（139 文件 0 错误；`Core/Executor.lua` BOM 为历史既有） |
| `node tools/check_flavor_discipline.js --core-zero` | exit=0（违规 0 处） |
| `lua tools/compat_smoke.lua`（titan） | exit=0（72 通过 0 失败） |
| `lua tools/ui_smoke.lua`（titan） | exit=0（362 通过 0 失败） |
| `lua tools/core_ticks.lua`（baseline vs unified） | exit=0，**diff=0** |
| `lua tools/apl_ticks.lua`（titan） | exit=0（specs=30 ticks=18 errors=0） |
| `python3 tools/check_voice.py` | exit=0（539 名 / 4851 文件 / 7.31MB 一一对应） |
| `python3 tools/package.py --verify dist/HuaGuDuo-5.0.0.zip` | exit=0（结构/哈希逐条一致） |

`runner/gates.sh` 位于 `/home/trae/huaguduo-hud-minimal-handoff/runner/gates.sh`，权限 `-rwxr-xr-x`（可直接执行，
也可 `bash runner/gates.sh <输出目录> <仓库目录>`）；其外部依赖 `/home/trae/m5-tools/lua`、`/home/trae/m5-tools/syntax_check.py`、
`/home/trae/huaguduo-m3-handoff/verification/new-*.txt`（M3 逐拍基线）均存在可读。**无缺失、无需恢复**。

## 5. 处置建议（最保守）

1. **本地以 `ca6e745` 为准**（必要时再接后续修复提交），**不要** merge / rebase / cherry-pick 整棵树到 `ea7c7ce`：
   它落后 38 个提交，合并会把 M3–M6 全部倒退回 M2 状态（门禁脚本、`Media/`、`APL/` 统一、HUD 调度层、语音全没了）。
2. `refactor/unified` 若要保留，只应保留它那**一个文档提交**（`UNIFY_SINGLE_PACKAGE.md`）：需要时单独 `git show ea7c7ce:<path>` 取文件，
   或 `git cherry-pick -n ea7c7ce`（只带那一个 md），**绝不合并其树**。
3. `origin` 侧由**发布运维**在最终 bundle 确认后从 `ca6e745`（或其后继提交）强推覆盖 `refactor/unified`；
   本次审计**未推送、未改写任何远端历史**。
4. APL 分支（`client/mop`、`client/tbc`、`client/vanilla`）在香草惩戒骑 R1 修复与最终 bundle 之前**保持不动**。

## 6. 复现命令

```bash
git fetch origin refs/heads/refactor/unified:refs/remotes/origin/refactor/unified   # 只读引用
git show --stat ea7c7ce
git merge-base ca6e745 ea7c7ce                       # -> 24158ee
git rev-list --count ca6e745..ea7c7ce                # -> 1（ea7c7ce 侧独有提交）
git rev-list --count ea7c7ce..ca6e745                # -> 38（本线领先）
git log --diff-filter=D ea7c7ce -- tools             # -> 空（该分支从未删 tools）
git ls-tree -r --name-only ea7c7ce -- tools          # -> 5 个 M2 期脚本
git diff --name-status ea7c7ce..ca6e745 -- tools     # -> 10 A + 2 M
git diff --shortstat ea7c7ce..ca6e745                # -> +28214 / -1926（反向即审计看到的 -28214）
```

---

# 第二部分：一次性合并集成记录（2026-12-30，仍不发布）

| 项目 | 内容 |
| --- | --- |
| 集成基线 | `af3de3c`（59 提交，父 `ca6e745`，含本文件第一部分） |
| 目标分支 | `refactor/unified`（新建于 `af3de3c`，集成结果即该分支尖端） |
| 合并提交 | `5b196b3`（`--no-ff`，双亲 `af3de3c` + `292510a`，**未压扁/未改写**） |
| 清理提交 | `48d64a3`（BOM + `tools/__pycache__` + `.gitignore`） |
| 审计来源 | `/home/trae/huaguduo-apl-audit/audit-apl-bugs.bundle`，SHA256 `94a56b06…369e61` 与交付值一致；`git bundle verify` 通过 |

## 7. tools 复核（先做，结论：完整，无需恢复）

- 工作树 `tools/` 共 **12 个脚本 + `voice_extra.txt`**：
  `api_static_check.js`、`apl_audit.lua`（审计新增）、`apl_ticks.lua`、`build_api_factbase.js`、
  `check_flavor_discipline.js`、`check_toc.py`、`check_voice.py`、`compat_smoke.lua`、`core_ticks.lua`、
  `extract_apidocs.lua`、`gen_voice.py`、`package.py`、`ui_smoke.lua`。
- `runner/gates.sh` 为 `-rwxr-xr-x`；外部依赖 `/home/trae/m5-tools/{lua,syntax_check.py}` 与
  `/home/trae/huaguduo-m3-handoff/verification/new-*.txt` 均在位。
- **未合入 `ea7c7ce` 的树**（第一部分已证其为 M2 过期分支）；合并后 `git diff --name-status af3de3c HEAD -- tools`
  只有审计新增的 3 个文件（`apl_audit.lua`/`apl_import_test.lua`/`apl_loader_nodes_test.lua`），**无缺失、无覆盖**。

## 8. 合入 APL 审计分支（22 提交，保留历史）

- `git fetch --no-tags <bundle> refs/heads/audit/apl-bugs:refs/remotes/audit/apl-bugs`；tag 未覆盖
  （bundle 内 `v5.0.0=1ecb12c` 与本地 `v5.0.0=6e82ed4` 不同，按"不覆盖已有 tag"处理）。
- `git merge-base af3de3c 292510a` = **`51eba78`**（审计基线，本线祖先）；本线领先 3 个提交、审计侧 22 个提交。
- 实测 `git diff --stat 51eba78 292510a` = **51 文件 +2620/−58**（报告写 +2618/−58，差 2 行是报告成文后
  最后一次 `docs(audit)` 的正文变化；提交数与文件数一致）。
- **零冲突**：审计只动 `APL/`（48 个）+ `AUDIT_REPORT.md` + `tools/apl_*`；本线 3 提交只动 `UI/UI.lua`、
  `docs/design/m6-fix-c029de1.md`、`tools/ui_smoke.lua`、`MERGE_NOTES.md`，两边文件不相交。
- 回退核对 `git diff --name-status af3de3c HEAD -- UI Core Libs '*.toc'`：**空**；
  HUD/Dispel/Voice/HudData/HudManager 与 gates 依赖的 `tools/` 全部保留。

## 9. readiness 补丁 `ec0675a`：**不存在，无法合入（实际差异）**

- `git cat-file -t ec0675a` → `Not a valid object name`；
- 本地全部 13 个 bundle（M0~M6 历史包 + 本次审计包）`git bundle list-heads` 均无 `release/*`；
- `git ls-remote --heads origin` 也没有 `release/5.0.0-readiness`（远端 13 个分支，无 release 前缀）。
- 结论：该提交从未进入任何可用引用，**未伪造、未替代**；`tools/package.py` 保持本线现值（包内复跑见 §10）。

## 10. 清理与包内核对

| 项 | 结果 |
| --- | --- |
| `Core/Executor.lua` BOM | 去掉首 3 字节 `EF BB BF`；正文与 4043 行 CRLF 未动；`syntax_check.py .` → `checked=142 errors=0 bom=0` |
| `tools/__pycache__/*.pyc` | `git rm --cached` 两个 pyc 并删除目录；`.gitignore` 新增 `__pycache__/`、`*.pyc` |
| 是否进包 | 白名单只收 `Core/APL/UI/Data/Media/Libs` + 5 个 TOC，`tools/` 不进包；包内复跑 TOC/纪律/冒烟/逐拍/UI 全过 |

## 11. 验证读数（合并后重跑，全部本机实测）

| 门 | 读数 |
| --- | --- |
| 多 TOC / 语法 / 纪律（含 core-zero） | 5 TOC 通过；`checked=142 errors=0 bom=0`；违规 0 处 |
| 兼容冒烟四档 | 72 / 74 / 68 / 55 全通过 |
| 核心层逐拍（titan baseline vs unified） | **diff=0** |
| 逐专精逐拍（主门） | 111 专精（30/34/27/20）× 18 拍 = **1998 拍**：对 M3 基线 **diff=0**、对兜底 TOC **diff=0**、四套同载 **diff=0**、包内复跑 **diff=0** |
| UI 冒烟 | 362 / 362 / 362 / 363（兜底 + 四 flavor TOC）；预置存档 365×4 + 366 |
| 四端审计（27 场景） | titan 810 / mop 918 / tbc 729 / vanilla 540 = **2997 场景**；errors 0、unmapped 0、globalmiss 0、`@FROZEN` 0、`@RANGE` 0（仅 mop/tbc）、`@WARN` 0 |
| 加载期形态 `APL_LOAD_FORM=3` | 四端 `files==specs`（30/34/27/20），无 `@LOADFAIL`/`@SPECCOUNT` |
| 导入用例 / 装载器用例 | **26/26**、**8/8** |
| 音频门 | 539 个技能名 / 4851 个 mp3 / 7.31MB，一一对应 |
| 打包 | 5003 文件，zip 8,702,141 字节，`package.py --verify` 结构/哈希逐条一致 |

## 12. 逐项新增差异（不假设 diff=0，按通道列全）

`apl_ticks` 的 1998 拍在桩条件下（`IsSpellKnown` 恒真、`IsSpellInRange` 恒 1）覆盖不到本次修复，
故逐拍 diff=0；真实行为变化由审计 27 场景的 `@RET` 对拍给出（同一份 `tools/apl_audit.lua`，
合并前 = `af3de3c` 的 APL 数据，合并后 = `refactor/unified`）：

| 端 | 变化数 | 逐项内容 |
| --- | --- | --- |
| titan | 1 条推荐 + 2 条结构 | `ROGUE:ASSASSINATION all-buffs`：`@ERR C_NamePlate nil` → **48666**（剑舞分支恢复推荐）；`@STRUCT DRUID:FERAL row18 id=50334 重复` 消除；`errors 1→0` |
| mop | 18 条推荐 | 15 个近战专精 `out-of-range` 由"照推技能"降级为 **6603**（血/冰/邪 DK、猫/守护德、踏风/酒仙、防骑、三系盗贼、增强萨、武器/狂暴/防战）；3 个 `no-spells` 爆发宏由合成行 **9000001 → 77575 / 30451 / 348**（冰 DK / 奥法 / 毁灭术，known 门生效）；`@RANGE` 15 条、`@WARN` 3 条归零 |
| tbc | 9 条推荐 + 1 条结构 | 9 个近战专精 `out-of-range` → **6603**（猫德、防骑、三系盗贼、增强萨、武器/狂暴/防战）；元素萨空宏行 `@STRUCT` 消除；`@RANGE` 9 条归零 |
| vanilla | 11 条推荐 | 惩戒骑 4 个场景 **31801 → 20375**（命令圣印归一，`unmapped 4→0`，HUD 不再熄灭）；7 个 `no-spells` 爆发宏 **9000001 → 真实技能**（猫德 9907、暗牧 15473、元素 29228、增强 10432、三系术士 25311/25311/25309），`@WARN 7→0` |

> 差异全部来自审计分支自身的修复与断言，方向与 `AUDIT_REPORT.md` §9 一致；未出现"为了 diff=0 而改行为"。

## 13. 记录项（不为凑数改行为）

1. **治疗 APL 超契约 64 行**：16 个文件（最大 tbc 神圣牧 523 行），拆表即改语义，保持例外，待契约裁决。
2. **vanilla 近战射程门未覆盖**：`APL/vanilla/` 20 个 APL 均未加 `U.rangeGuard`，`@RANGE` 在 vanilla 档不生效；
   "四端 @RANGE 0"只代表 mop/tbc。补不补需先定香草推荐口径（并避开 R1 冻结项）。
3. **香草连击点 7 项实机判据**：已写入 `docs/design/m6-fix-c029de1.md` §9（M6 清单）。
