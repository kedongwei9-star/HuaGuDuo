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
