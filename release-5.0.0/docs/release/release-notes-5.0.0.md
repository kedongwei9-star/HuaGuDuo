# HuaGuDuo 5.0.0 发布说明（发布前版）

> 状态：**待质检签字**。本文件由发布运维在 2026-12-30 发布评审后编写，
> 用于发布动作的唯一口径；**在质检签字前不得对外发布**。

## 1. 发布物身份

| 项 | 值 |
| --- | --- |
| 版本 | 5.0.0（五个 TOC 的 `## Version`、包名、`v5.0.0` tag 三者一致） |
| 安装包 | `HuaGuDuo-5.0.0.zip` |
| 文件数 | **5005** |
| 解压原始字节 | **11 568 920** |
| zip 字节 | **8 702 888**（8.30 MB，红线 12 MB） |
| zip SHA256 | **`a976ab37a0b40cc1ceb6773527fead4e03c19c8fbd9b0f0d637d452b7cc8476b`** |
| 随包音频 | 4851 个 mp3 / 7 670 088 字节（7.31 MB，红线 8 MB，余量 0.69 MB） |
| 顶层目录 | 仅 `HuaGuDuo/`（`APL Core Data Libs Media UI` + 5 TOC + `LICENSE` + `THIRD_PARTY_NOTICES.md`） |
| 回滚包 | `HuaGuDuo-4.9.0-rollback.zip`（143 文件 / `93bf2f49…30aee26`，**仅泰坦端可用**） |

## 2. 构建纪律（硬约束，不要靠记忆）

1. **必须从 `ca6e745f8267f20dc52777cfa2fecdf6e4ace91c` 打包**（tree `7d1512e1…20434e`，`v5.0.0` 指向它）。
2. **禁止从工作区直接打包。** `main` 之外的本地工作区可能停在 4.9.0 形态
   （单提交、单 TOC、`## Version: 4.9.0`），在那里跑 `package.py` 会打出一个**看起来正常但版本不对**的包。
   正确做法是先校验工作树再打：

   ```bash
   git rev-parse HEAD                 # 必须是 ca6e745…
   git status --porcelain             # 必须为空（评审整改提交除外，见 §2.1）
   python3 tools/package.py --out dist
   sha256sum dist/HuaGuDuo-5.0.0.zip  # 必须等于 §1 的 SHA256
   ```

3. 打包脚本已固定时间戳，**同树重打必然同哈希**；哈希对不上就说明树不对，不要继续发布。
4. **不要手工改 zip 内容**（哪怕只是补一个文件）：任何改动都会让 §1 的哈希与清单失效。

### 2.1 本轮整改后的树状态

发布评审（2026-12-30）在 `ca6e745` 之上分支 `release/5.0.0-readiness` 提交了一次**纯分发层**整改：
`tools/package.py` 白名单纳入 `LICENSE` 与 `THIRD_PARTY_NOTICES.md`，并同步
`docs/release/compatibility-matrix.md`、`docs/release/m5-rollback-drill.md`、本文件。
**业务代码（`Core/ APL/ UI/ Data/ Media/ Libs/`）零改动**——包内这 5003 个文件与 `ca6e745` 逐字节相同。

发布时以该分支 HEAD（而非 `ca6e745`）打包，并在 tag 说明里写明包含这次分发层整改。

## 3. Tag 与远端

| 项 | 现状 | 发布前必须做 |
| --- | --- | --- |
| `v5.0.0` tag | **只存在于 `huaguduo-m5.bundle` 内**，未推送到任何远端 | 推送分支与 `v5.0.0`，并核对远端 `v5.0.0^{commit}` = `ca6e745…`（若按 §2.1 另打 tag，指向新提交并同步本文件哈希） |
| 远端 `refactor/unified` | 仍停在 `ea7c7ce`（早于 5.0.0） | 推送后核对 `git rev-parse origin/refactor/unified` |
| 发布渠道 | 未发布到任何第三方渠道 | 仅在质检签字后执行 |

> 风险提示：当前 5.0.0 的完整历史只在本机 `huaguduo-m5.bundle` 里。bundle 丢失 = 发布物无法从远端重建，
> 必须在发布前完成推送。

## 4. 门禁口径（诚实表述）

- 12 组门禁（`runner/gates.sh`）总体 `rc=0`，读数见 `docs/release/compatibility-matrix.md` §2。
- **第 8 组「Node 静态 API」是「跳过」，不是「通过」**：缺 `docs/qa/api_factbase/api_facts.json`
  （事实库不入库、不伪造，见 `DEVELOPMENT.md` §6.2）。对外只能说"该项未执行"。
- **四端实机全部未验证**：`docs/release/compatibility-matrix.md` §3 六列没有任何一格是"通过"。
  这是发布评审判定的 **P0 阻塞项**——质检签字前不发布。

## 5. 安装

包内 5 个 TOC 由客户端按版本自动挑一个加载，用户只需把整个 `HuaGuDuo` 文件夹放进对应客户端的
`Interface\AddOns\`：

| 客户端 | 目标目录 | Interface | 应加载的 TOC |
| --- | --- | --- | --- |
| 泰坦 / 巫妖王 3.80.2 | `_classic_titan_\Interface\AddOns\HuaGuDuo` | 38002 | `HuaGuDuo_Wrath.toc`（53） |
| 熊猫人之谜 5.5.4 | `_classic_\Interface\AddOns\HuaGuDuo` | 50504 | `HuaGuDuo_Mists.toc`（57） |
| 燃烧的远征 2.5.6 | `_anniversary_\Interface\AddOns\HuaGuDuo` | 20506 | `HuaGuDuo_TBC.toc`（50） |
| 经典旧世 1.15.9 | `_classic_era_\Interface\AddOns\HuaGuDuo` | 11509 | `HuaGuDuo_Vanilla.toc`（43） |

- 装过旧版的先**删除整个 `HuaGuDuo\` 目录**再放入新目录，不要覆盖式混装。
- 进游戏执行 `/hgd diag` 核对 flavor / TOC / 专精挂载；插件列表应只出现一个 `HuaGuDuo`。
- 校验文件完整性：在 `HuaGuDuo\` 目录内 `sha256sum -c HuaGuDuo-5.0.0-SHA256SUMS.txt`。

## 6. 回滚

| 端 | 可回滚到 | 动作 |
| --- | --- | --- |
| 泰坦 / 巫妖王 | 4.9.0 | 删整个 `HuaGuDuo\` → 解压 `HuaGuDuo-4.9.0-rollback.zip` → `sha256sum -c` → `/reload` |
| 熊猫人 / 燃烧远征 / 经典旧世 | **无旧版可退** | ① 删四个 `HuaGuDuo_*.toc` 回落兜底 TOC（功能不丢），或 ② 卸载插件 |

详细步骤与演练结论见 `docs/release/m5-rollback-drill.md`（§3.1 泰坦、§3.3 另外三端）。
**不要让三端用户使用 4.9.0 回滚包**：它是单端包（Interface 38002），装到这三端等于装一个不匹配的版本。

## 7. 已知问题（记录在案，不在本轮修）

| 项 | 影响 | 处置 |
| --- | --- | --- |
| `Core/Executor.lua` 带 UTF-8 BOM | 门禁是「剥 BOM 后」用真 Lua 5.1 编译（`bom=1`）；4.9.0 仅在泰坦端实机跑过，Vanilla 1.15.9 / TBC 2.5.6 对 BOM 的容忍度未经实机确认 | 交开发/主线清理（去 BOM 属业务文件改动，发布运维不改）；质检在四端 `/reload` 时先看有无 Lua 报错 |
| `tools/__pycache__/*.pyc` 已入库 | 不影响安装包（`tools/` 不进包，已实测） | 交主线加 `.gitignore` 并清理 |
| 语音为 espeak 机械音 | 听感一般 | 已知取舍，非缺陷 |
| 无施放前视线/距离 API | 超距/卡视野表现为"按了没反应" | 客户端能力限制，已在 README 说明 |
| Vanilla 无治疗专精 APL | 一键驱散在该端不激活 | 数据边界，非缺陷 |

## 8. 发布前检查（顺序执行）

- [ ] 质检签字（四端实机验收单，见 `compatibility-matrix.md` §3）
- [ ] 工作树 HEAD 正确、`git status` 干净
- [ ] 重打包，`sha256sum` 与 §1 一致；`python3 tools/package.py --verify` 通过
- [ ] `python3 tools/check_toc.py` / `check_voice.py` 通过（包内复跑）
- [ ] 包内确认有 `LICENSE`、`THIRD_PARTY_NOTICES.md`、`Libs/LibCustomGlow-1.0/LICENSE`
- [ ] 推送分支与 tag，核对远端指向
- [ ] 发布文案如实标注：门禁 #8 未执行、三端无回滚包
- [ ] 回滚值班就绪（§6 四级动作）
