# M5 回滚演练记录（v5.0.0 → pre-m5）

> 目的：证明 5.0.0 出问题时**能真的退回去**，且退回的那一套本身是过的了门禁的。
> 演练对象不是"git checkout 一下"，而是**普通用户拿到的那个回滚 zip**：解压 → 装 → 跑门禁。
> 演练日期 2026-12-29，环境：Linux 容器 + Lua 5.1（lupa）编译检查 + liblua5.4 运行垫片（与 M1–M4 同口径）。

---

## 1. 回滚点与回滚包

| 项 | 值 |
| --- | --- |
| 回滚点 tag | `pre-m5` = `fe67e78cfab464e001d93918cfbb279748e16bbf`（M4 交接 HEAD） |
| 回滚包 | `HuaGuDuo-4.9.0-rollback.zip` |
| 回滚包 sha256 | `93bf2f49047cb11126f6ee0640e67ee0bb3cdba8df54a71c4981262b530aee26` |
| 回滚包大小 | 988 777 字节（143 文件 / 3 736 631 字节原始） |
| 回滚包内 TOC | **1 个** `HuaGuDuo.toc`，`Interface 38002`、`Version 4.9.0`（M4 形态） |
| 生成方式 | `git worktree add --detach /tmp/pre-m5-wt pre-m5` + **同一套**白名单脚本 `tools/package.py --no-toc-check` |
| 清单 | `HuaGuDuo-4.9.0-rollback-{SHA256SUMS,MD5SUMS,MANIFEST}.txt` + `.zip.sha256` |

`--no-toc-check` 只跳过"必须 5 个 TOC"这一条（历史树只有 1 个），白名单/黑名单、
版本与包名一致、结构断言、逐文件哈希复算全部照常执行。

---

## 2. 演练步骤与结果

### 2.1 回滚包与回滚点逐文件一致

```bash
git worktree add -q --detach /tmp/pre-m5-wt pre-m5          # fe67e78
python3 tools/package.py --root /tmp/pre-m5-wt --version 4.9.0 \
        --label rollback --no-toc-check --out /tmp/m5-rollback
unzip -q /tmp/m5-rollback/HuaGuDuo-4.9.0-rollback.zip -d /tmp/rb-install
# 按 MANIFEST/SHA256SUMS 逐条对 /tmp/pre-m5-wt 的工作树取哈希
```

结果：**清单 143 个文件，与 `pre-m5` 工作树不一致 0 个**；包内只有 `HuaGuDuo.toc` 一个 TOC。

### 2.2 结构校验（`tools/package.py --verify`）

```
  结构校验：顶层 HuaGuDuo/、1 个 TOC、143 个文件、无 docs/tools/contracts/.git、哈希逐条复算一致
```

顶层目录名 `HuaGuDuo`、无 docs/tools/contracts/.git、无 `.md/.ps1/.json`——白名单在历史树上同样生效。

### 2.3 装进干净目录后复跑关键门禁

把回滚包解压到 `/tmp/rb-install/HuaGuDuo`（模拟用户装进 `Interface/AddOns/`），
再把这棵历史树的 `tools/`（M4 版）复制进去跑门禁：

| 门禁 | 结果 |
| --- | --- |
| Lua 语法（真 Lua 5.1 编译，剥 BOM） | 129 文件 / **0 失败**（`Core/Executor.lua` 带 BOM，与 M4 记录一致） |
| flavor 层级纪律（M4 版工具，`--core-zero`） | 违规 **0**，核心层 0 直调 |
| 兼容冒烟四档 | 泰坦 72 / 熊猫人 74 / 远征 68 / 经典旧世 55，全 0 失败 |
| 表现层加载冒烟（单 TOC，129 文件） | **15 通过 / 0 失败** |
| 逐专精逐拍（对 M3 交接基线） | 30+34+27+20 = 111 专精 / 1998 条，**diff=0** |

> 即：回滚点不是"能跑就行"，而是**与 M4 交接验收时同一组读数**（72/74/68/55、15/0、1998 条 diff=0）。
> 这也顺带验证了"用新脚本打旧树"不会把旧包打坏（白名单与旧目录结构兼容）。

### 2.4 回滚后再回到 5.0.0（可逆性）

```bash
git worktree remove --force /tmp/pre-m5-wt      # 清掉回滚工作树
git symbolic-ref -q HEAD                        # refs/heads/refactor/unified
python3 tools/package.py --out /tmp/m5-restore  # 重新打 5.0.0
sha256sum /tmp/m5-final/dist/HuaGuDuo-5.0.0.zip /tmp/m5-restore/HuaGuDuo-5.0.0.zip
```

结果：两个 5.0.0 包 sha256 **完全相同**（演练时 `64ed5cf5…33ee30a`；
M6 预检修复后重建的当前发布包为 `5d670ee4…8117f4`，同样两打一致），
说明"回滚 → 复位 → 重新打包"不会引入差异（打包是确定性的，见设计文档 §4.3）。
回滚包与回滚点未受这次修复影响：`HuaGuDuo-4.9.0-rollback.zip` 仍是 `93bf2f49…30aee26`。

---

## 3. 真回滚操作手册（用户/维护者视角）

### 3.1 用户侧（已装 5.0.0，要退回 4.9.0）

1. 关闭游戏；
2. 删除 `Interface\AddOns\HuaGuDuo\` 整个目录（**不要**只覆盖，5.0.0 多了 4 个 TOC 与 `APL\` 分池目录）；
3. 解压 `HuaGuDuo-4.9.0-rollback.zip`，把里面唯一的 `HuaGuDuo\` 目录放进 `Interface\AddOns\`；
4. 用 `sha256sum -c HuaGuDuo-4.9.0-rollback-SHA256SUMS.txt`（在 `HuaGuDuo\` 目录内执行）核对文件；
5. 进游戏 `/reload`，`/hgd diag` 确认专精识别与循环挂载。
6. 存档 `HuaGuDuoDB` 无需改动：5.0.0 未改配置结构，回退只补不改。

### 3.2 维护者侧（仓库回滚）

```bash
git switch -c rollback/v5  pre-m5        # 从回滚点开分支（不要在 detached HEAD 上改）
# 或直接在主线 revert：M5 是可逐个撤的独立提交
git revert --no-commit a6547ed 8231de8 61567c5 8ed2d60 7ee0b15 3063893
#   五 TOC → lint 升 error → 白名单打包 → 设计/矩阵文档 → 回滚打包+演练 → .gitignore
```

- 只想"关掉多 TOC"而不整体回滚：删除四个 `HuaGuDuo_*.toc`，只留兜底 `HuaGuDuo.toc`
  （它本就是四端全量清单），客户端行为等价 M4；
- 只想"关掉 lint 升 error"：`node tools/check_flavor_discipline.js --api-warn`（仅诊断，别进 CI）。

---

## 4. 结论

| 问题 | 结论 |
| --- | --- |
| 回滚包能恢复吗 | 能：解压即装，143 文件与 `pre-m5` 逐字节一致 |
| 恢复后还能过门禁吗 | 能：语法 0、纪律 0、冒烟 72/74/68/55、UI 15/0、1998 条 diff=0 |
| 回滚可逆吗 | 可逆：复位后重打 5.0.0，sha256 与发布包相同 |
| 有没有不可逆动作 | 无：M5 全程只加文件（4 个 TOC、2 个脚本、3 个文档）+ 改 TOC 头，无删文件、无改业务 Lua |

---

## 5. M6 之后的回滚点（2026-12-30 补充）

| 回滚目标 | 做法 | 代价 |
| --- | --- | --- |
| 退回 4.9.0（M5 前） | 解 `rollback/HuaGuDuo-4.9.0-rollback.zip`（143 文件 / sha256 `93bf2f49…30aee26`）替换安装目录 | 丢失 5 TOC、HUD 规范、一键驱散、语音、审计修复；存档结构向后兼容（`applyDefaults` 只补不删） |
| 退回 `pre-m5`（`fe67e78`） | `git checkout pre-m5` 重新打包（143 文件） | 同上，但保留仓库历史 |
| 只关特效/功能 | `hudFade=false`、`hideHud=false`、`dispelEnabled=false`（默认即关）、删四个 flavor TOC 只留兜底 | 无需回滚安装包，改动可逆 |
| 退回集成前（`ca6e745`） | `git revert -m 1 e147677` 或 `git checkout ca6e745` 重打包（5003 文件，无合规物） | 丢 `audit/apl-bugs` 的 26 个提交修复 |

- `pre-m5` / `pre-m4` / `pre-m3` / `m0-baseline-*` 本轮**未移动**；`v5.0.0` 的移动只允许在 QA 最终签字后执行。
- readiness 补丁只动 `tools/package.py` 与发布文档，**不改变**回滚包内容（4.9.0 回滚包 sha256 仍为 `93bf2f49…`）。
- 回滚演练的判据不变：装回滚包后语法 0 失败、纪律 0、兼容冒烟四档、1998 条逐拍 diff=0。
