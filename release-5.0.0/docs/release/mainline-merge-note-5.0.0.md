# 主线合并说明：5.0.0 发布评审整改

> 收件人：主线开发 / 架构师
> 发件人：发布运维
> 日期：2026-12-30
> 目的：把 5.0.0 发布评审的分发层整改合并进主线，供后续 M6 签字后的正式发布使用
> 状态：**挂起**——不发布、不打 tag；合并本身与发布解耦，可以先合

## 1. 补丁位置与适用基线

| 项 | 值 |
| --- | --- |
| 补丁文件 | `release-5.0.0/0001-release-5.0.0-readiness.patch`（交接包内，`git format-patch` 单提交格式） |
| 源分支 | `release/5.0.0-readiness`（从基线拉出，仅 1 个提交，未推送） |
| **适用基线** | **`ca6e745f8267f20dc52777cfa2fecdf6e4ace91c`**（`v5.0.0` 指向，tree `7d1512e105b4cf1ae3d833639cc075a42120434e`） |
| 补丁大小 | 约 27 KB，5 个文件，纯文本 |
| 业务代码 | **零改动**（`Core/ APL/ UI/ Data/ Media/ Libs/` 与基线逐字节相同） |

补丁内容只有五处，全部是分发层与文档：

| 文件 | 改动 |
| --- | --- |
| `tools/package.py` | 新增 `EXTRA_FILES = ('LICENSE', 'THIRD_PARTY_NOTICES.md')`，`collect()` / `verify()` / MANIFEST 头三处同步；缺失即判打包失败 |
| `docs/release/compatibility-matrix.md` | TOC 内 .lua 改实测 43/50/53/57/134；UI 冒烟 362/363；四端六列补状态；补三端无回滚包一行 |
| `docs/release/m5-rollback-drill.md` | 包哈希沿革；三端回滚方案 §3.3；结论补行 |
| `docs/release/release-notes-5.0.0.md` | 新增发布说明（构建纪律 / tag 现状 / 门禁口径 / 分端回滚 / 发布登记） |
| `docs/release/mainline-merge-note-5.0.0.md` | 本文件 |

## 2. 应用方式（二选一）

**A. 用补丁（推荐，适用于本机没有 `release-5.0.0-readiness` 分支时）**

```bash
git switch -c merge/5.0.0-readiness ca6e745f8267f20dc52777cfa2fecdf6e4ace91c
git am release-5.0.0/0001-release-5.0.0-readiness.patch
git log --oneline -1        # 应只有一个 chore(release) 提交
git diff --name-only ca6e745..HEAD   # 只应出现上表 5 个文件
```

**B. 直接拉分支**（`release-5.0.0-readiness` 已随 `huaguduo-m5.bundle` 之外的交接目录提供补丁，若你本机有该分支则直接 `git merge --ff-only release/5.0.0-readiness`）。

**冲突预期**：只要主线在 `ca6e745` 之后没动过 `tools/package.py` 与 `docs/release/`，补丁可干净应用（已在独立克隆上实测 `git am` 成功）。
若主线已改过打包脚本，以主线为准确认：白名单必须继续包含 `LICENSE` 与 `THIRD_PARTY_NOTICES.md`，且 `verify()` 不得把它们判成"非运行文件"。

## 3. 合并后必须复验（三分钟）

```bash
export PYTHONDONTWRITEBYTECODE=1
python3 tools/package.py --out /tmp/post-merge
# 期望：文件 5005 / 原始 11 568 920 字节 / zip 8 702 888 字节
#       sha256 a976ab37a0b40cc1ceb6773527fead4e03c19c8fbd9b0f0d637d452b7cc8476b
python3 tools/package.py --verify /tmp/post-merge/HuaGuDuo-5.0.0.zip
python3 tools/check_toc.py --root /tmp/post-merge-toc   # 解压后跑，应为 43/50/53/57/134 通过
python3 tools/check_voice.py /tmp/post-merge-toc
bash runner/gates.sh /tmp/gate-post-merge .             # 末行 总体 rc=0
```

哈希对不上就不要继续——说明合并时动了包内文件或打包脚本行为变了。

## 4. 合并对 tag 的影响（需要主线决定）

- `v5.0.0` 目前仍指向 `ca6e745`，而**发布用的树是合并后的提交**，两者不是同一个 commit。
- 建议：M6 签字后，把发布用的提交另打 `v5.0.0`（或保留原 tag、新增 `v5.0.0+dist` 类说明），并在
  `release-notes-5.0.0.md` §9.1 同步最终哈希。**不要**在没签字前移动或新建 tag。
- 旧的 5003 文件包（`f780d779…888e24`）已作废，任何文档、脚本、渠道都不要再引用它的哈希。

## 5. 留给主线清理的两项（发布运维不改）

| 项 | 现状 | 建议 |
| --- | --- | --- |
| `Core/Executor.lua` 带 UTF-8 BOM | 门禁是「剥 BOM 后」用真 Lua 5.1 编译（`bom=1`），能过；但 Vanilla 1.15.9 / TBC 2.5.6 对 BOM 的容忍度未实机确认 | 由主线决定是否去 BOM；去 BOM 属业务文件改动，需重新跑门禁与实机 |
| `tools/__pycache__/*.pyc` 已入库 | 不进安装包（已实测），属仓库卫生 | 主线加 `.gitignore`（`__pycache__/`、`*.pyc`）并 `git rm --cached` |

## 6. 边界

- 合并补丁 **不等于** 发布：发布仍需 M6 质检对四端签字。
- 发布运维不会在合并期间改动 `Core/ APL/ UI/ Data/ Media/ Libs/`，也不会打 tag 或推远端。
- 若主线对补丁有异议（例如不同意把许可文件放进包内），请先在主线明确结论再回退这部分改动——
  但请注意：**合规风险外置是已否决的方案**，`LICENSE` 必须随包分发。
