# HuaGuDuo 5.0.0 发布说明与发布登记（发布前版）

> 状态：**挂起**。等 **熊猫人 / 燃烧远征 / 经典旧世三端实机** 与 **战斗面**（实战循环）验收签字。
> 挂起期间：不发布、不打新 tag、不推远端。泰坦端实机已由 QA 验收。

## 1. 发布物身份

| 项 | 登记值 |
| --- | --- |
| 版本 / 包名 | 5.0.0 / `HuaGuDuo-5.0.0.zip` |
| 文件数 | **5005** |
| 解压原始字节 | **11 602 326** |
| zip 字节 | **8 717 112**（8.31 MB，红线 12 MB） |
| zip SHA256 | **`e417c5de4681661c5354c27076b046a0fcdfbe0cf9700009fde3e170bf39509c`** |
| 构建来源 | `refactor/unified` HEAD **`ff58b0211c3aabd2fcdc9646c80738221ff08d12`**（91 提交） |
| 与 QA 关系 | **与 QA 签字件同包，未重打**（同 sha256） |
| 随包音频 | 4851 mp3 / 7 670 088 字节（7.31 MB，红线 8 MB，余量 0.69 MB） |
| 包内许可 | `LICENSE`（GPL-3.0）、`THIRD_PARTY_NOTICES.md`、`Libs/LibCustomGlow-1.0/LICENSE`（MIT） |
| 五套 TOC | 全 `## Version: 5.0.0`；Interface `11509 / 20506 / 38002 / 50504` + 兜底逗号列表 |
| 登记时间 | 2026-12-30 |

> 本地复验：由 `ff58b02` 用 `tools/package.py` 重打，得到同尺寸同 sha256（`e417c5de…`），
> 说明包确由该提交产出且打包确定性成立。

## 2. 构建纪律（硬约束）

1. **必须从 `ff58b02` 打包**（`refactor/unified` HEAD）。评审前基线 `ca6e745` 已过期。
2. **禁止从 4.9.0 形态的工作区打包**——那里只有一个 TOC、`## Version: 4.9.0`，会打出看起来正常但版本错误的包。
3. 打包脚本固定时间戳，**同树重打必然同哈希**；哈希对不上说明树不对，不要发布。

```bash
git rev-parse HEAD                       # 必须是 ff58b02…
git status --porcelain                   # 必须为空
python3 tools/package.py --out dist
sha256sum dist/HuaGuDuo-5.0.0.zip        # 必须是 e417c5de…bf39509c
```

4. **不要手工改 zip**：任何改动都会让 §1 的哈希与清单失效。

## 3. Tag 与远端（按实测记录）

| 项 | 实测（refs-only bundle `huaguduo-5.0.0-refs.bundle`） | 说明 |
| --- | --- | --- |
| `refs/heads/main` | `ff58b02` | 91 提交，与正式包一致 |
| `refs/heads/refactor/unified` | `ff58b02` | 与 `main` 同点 |
| `refs/tags/v5.0.0` | annotated **`c857f2b`** ➜ commit **`ff58b02`** | `git cat-file -t v5.0.0` = `tag`，`v5.0.0^{}` = `ff58b02` |
| 远端推送 | 未执行（本机无远端凭据） | 记账见 HANDOFF 发布台账 |

refs bundle 身份：**13 261 522 字节**，
SHA256 `5087518003c5b0f068423fb333684514058c19fd9d89591d4565d5b880e17732`，`git bundle verify` 通过。

### 3.1 前一轮两处"不一致"已澄清（登记更正）

前一轮依据的是定版前的旧 bundle（`HuaGuDuo-refactor-unified-integrated.bundle`），结论作废：

| 前一轮记录 | 实际 | 处置 |
| --- | --- | --- |
| "`origin/main` = `56086c3`，`main` 不等于 `ff58b02`" | `56086c3` 是**定版前未推送的远端跟踪引用**，不是本地 `main`；现 `refs/heads/main` = `ff58b02` | 登记更正为 `main = ff58b02` |
| "`v5.0.0` = `6e82ed4 → 51eba78`，`c857f2b` 不存在" | `6e82ed4 → 51eba78` 是**定版前的旧 tag**；定版后已重打为 annotated `c857f2b` ➜ `ff58b02` | 登记更正为 `v5.0.0 = c857f2b → ff58b02` |

**结论：tag 已指向正式包基线 `ff58b02`，"包 ↔ tag"可互证，发布前不需要补建或移动 tag。**
发布动作只剩推送三个 ref：`main`、`refactor/unified`、`v5.0.0`（待三端 + 战斗面签字后执行）。


## 4. 门禁与签字口径（诚实表述）

- 12 组门禁总体 `rc=0`；包内复跑：语法 0 错、TOC 43/50/53/57/134、冒烟 72/74/68/55、
  逐拍 1998 条 `diff=0`、UI 冒烟 392/393。
- **第 8 组「Node 静态 API」是「跳过」不是「通过」**：缺 `docs/qa/api_factbase/api_facts.json`。
  对外只能说"该项未执行"。
- **实机**：泰坦端已由 QA 验收；**熊猫人 / 燃烧远征 / 经典旧世三端与战斗面未签**。
  签字前不发布；三端六列状态见 `compatibility-matrix.md` §3。

## 5. 安装

把整个 `HuaGuDuo` 目录放进对应客户端的 `Interface\AddOns\`，客户端自动挑一个 TOC：

| 客户端 | 目标目录 | 应加载 TOC（条目数） |
| --- | --- | --- |
| 泰坦 / 巫妖王 3.80.2 | `_classic_titan_\Interface\AddOns\HuaGuDuo` | `HuaGuDuo_Wrath.toc`（53） |
| 熊猫人之谜 5.5.4 | `_classic_\Interface\AddOns\HuaGuDuo` | `HuaGuDuo_Mists.toc`（57） |
| 燃烧的远征 2.5.6 | `_anniversary_\Interface\AddOns\HuaGuDuo` | `HuaGuDuo_TBC.toc`（50） |
| 经典旧世 1.15.9 | `_classic_era_\Interface\AddOns\HuaGuDuo` | `HuaGuDuo_Vanilla.toc`（43） |

- 装过旧版的先**删除整个 `HuaGuDuo\` 目录**再放新目录，不要覆盖混装。
- 进游戏 `/hgd diag` 核对 flavor / TOC / 专精挂载；插件列表应只有一个 `HuaGuDuo`。
- 完整性校验：目录内 `sha256sum -c HuaGuDuo-5.0.0-SHA256SUMS.txt`。

## 6. 回滚

| 端 | 可回滚到 | 动作 |
| --- | --- | --- |
| 泰坦 / 巫妖王 | 4.9.0 | 删整个 `HuaGuDuo\` → 解压 `HuaGuDuo-4.9.0-rollback.zip`（`93bf2f49…30aee26` / 143 文件）→ `sha256sum -c` → `/reload` |
| 熊猫人 / 燃烧远征 / 经典旧世 | **无旧版可退** | ① 删四个 `HuaGuDuo_*.toc` 回落兜底 TOC（功能不丢），或 ② 卸载 |

**不要让三端用户使用 4.9.0 回滚包**（单端包，Interface 38002）。详见 `m5-rollback-drill.md` §3.3。

## 7. 已知问题（记录在案，本轮不修）

| 项 | 影响 | 处置 |
| --- | --- | --- |
| `Core/Executor.lua` 带 UTF-8 BOM | 门禁剥 BOM 后编译能过；三端老客户端对 BOM 容忍度未经实机确认 | 交主线决定；三端实机验收时先看 `/reload` 有无 Lua 报错 |
| `tools/__pycache__/*.pyc` 入库 | 不影响安装包（`tools/` 不进包） | 交主线加 `.gitignore` 并清理 |
| 语音为 espeak 机械音 | 听感一般 | 已知取舍 |
| 无施放前视线/距离 API | 超距/卡视野表现为"按了没反应" | 客户端能力限制 |
| Vanilla 无治疗专精 APL | 一键驱散在该端不激活 | 数据边界 |

## 8. 发布前检查（顺序执行）

- [ ] 熊猫人 / 远征 / 经典旧世三端实机签字 + 战斗面签字
- [ ] `git rev-parse HEAD` = `ff58b02`，`git status` 干净
- [ ] 重打包 `sha256sum` = `e417c5de…bf39509c`（或直接发 QA 签字件，不重打）
- [ ] `python3 tools/package.py --verify` / `check_toc` / `check_voice` 通过
- [ ] 包内有 `LICENSE`、`THIRD_PARTY_NOTICES.md`、`Libs/LibCustomGlow-1.0/LICENSE`
- [ ] 核对 refs：`refs/heads/main` = `refs/heads/refactor/unified` = `ff58b02`，`v5.0.0` = annotated `c857f2b` ➜ `ff58b02`
- [ ] 推送三个 ref：`main`、`refactor/unified`、`v5.0.0`（tag 已就位，**不需要重打**；需远端凭据，当前无）
- [ ] 发布文案如实标注：门禁 #8 未执行、三端无回滚包
- [ ] 回滚值班就绪（§6）

## 9. 发布登记（Release Register）

**状态：挂起（HOLD）** —— 等三端实机与战斗面签字。签字前不发布、不打新 tag、不推远端。

### 9.1 现行发布物（唯一有效）

| 项 | 登记值 |
| --- | --- |
| 包路径 | `<工作区>/dist/HuaGuDuo-5.0.0.zip`（交接副本：`huaguduo-hud-minimal-handoff/dist/`） |
| 文件数 / 原始字节 / zip 字节 | **5005 / 11 602 326 / 8 717 112** |
| SHA256 | **`e417c5de4681661c5354c27076b046a0fcdfbe0cf9700009fde3e170bf39509c`** |
| 代码基线 | `ff58b0211c3aabd2fcdc9646c80738221ff08d12`（91 提交） |
| 与 QA 件关系 | 同包未重打 |
| 状态 | **HOLD**（等三端 + 战斗面） |

### 9.2 作废登记

| 包 | 文件数 | SHA256 | 作废原因 | 处置 |
| --- | --- | --- | --- | --- |
| 评审整改包（`ca6e745`+补丁） | 5005 | `a976ab37a0b40cc1ceb6773527fead4e03c19c8fbd9b0f0d637d452b7cc8476b` | 代码基线过期（缺 M6 HUD 修复），已被正式包取代 | **作废**：不再分发、不作回滚源、文档不再引用 |
| 评审前包（`ca6e745`） | 5003 | `f780d779b26a66c735adebc3ecb39c755ab5d7c757fd53ab1bbe581e0d888e24` | 缺包内许可文件 + 基线过期 | 作废 |
| `41ce196` 重建 | 5003 | `5d670ee4…8117f4` | 历史读数 | 作废 |
| M5 演练包 | — | `64ed5cf5…33ee30a` | 历史读数 | 作废 |

### 9.3 补丁登记

| 补丁 | 适用基线 | 状态 |
| --- | --- | --- |
| `0001-release-5.0.0-readiness.patch` | `ca6e745` | **不再应用**：其 `tools/package.py` 部分已被主线等价实现（`ROOT_COMPLIANCE`），矩阵部分主线已更新；仅留档追溯 |
| `0002-release-register-5.0.0.patch` | `ff58b02` | 现行：把"三端回滚方案"补进 `m5-rollback-drill.md`（§2.5 / §3.3 / §4 行），并新增本文件与 `mainline-merge-note-5.0.0.md` |

### 9.4 挂起原因与放行条件

| 项 | 内容 |
| --- | --- |
| 挂起原因 | 熊猫人 / 远征 / 经典旧世三端实机未签；战斗面未签 |
| 放行条件 | 三端 + 战斗面签字 → §8 清单全绿 → 核对 refs（`main`=`refactor/unified`=`ff58b02`、`v5.0.0`=`c857f2b`）→ 有凭据后推送这三个 ref → 公示 §9.1 哈希 |
| 挂起期间允许 | 合并补丁到主线、继续修业务、跑离线门禁 |
| 挂起期间禁止 | 对外分发任一包、推送 refs、引用作废包哈希 |
