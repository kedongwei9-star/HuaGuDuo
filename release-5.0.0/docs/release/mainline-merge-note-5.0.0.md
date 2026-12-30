# 主线合并说明：5.0.0 发布登记与三端回滚（基线 `ff58b02`）

> 收件人：主线开发 / 架构师
> 发件人：发布运维
> 日期：2026-12-30（正式包定版后更新）
> 状态：**挂起**——不发布、不打新 tag；合并与发布解耦，可先合

## 1. 基线变了：旧补丁作废

正式包已重新定为 `dist/HuaGuDuo-5.0.0.zip`（5005 文件 / 8 717 112 字节 /
`e417c5de…bf39509c`），代码基线为 **`ff58b02`（`refactor/unified`，91 提交）**。

| 补丁 | 适用基线 | 结论 |
| --- | --- | --- |
| `0001-release-5.0.0-readiness.patch` | `ca6e745`（旧） | **不要再应用**。其内容已被主线吸收或过期，见 §2 |
| `0002-release-register-5.0.0.patch` | **`ff58b02`** | 现行补丁，包含仍未并入主线的两项 |

## 2. 0001 为什么不适用（已逐条核对）

在 `ff58b02` 上检查过，0001 的四处改动里三处已不需要、一处会冲突：

| 0001 中的改动 | `ff58b02` 现状 | 处理 |
| --- | --- | --- |
| `tools/package.py` 加 `EXTRA_FILES = ('LICENSE','THIRD_PARTY_NOTICES.md')` | 主线已有等价实现 `ROOT_COMPLIANCE = ('LICENSE','THIRD_PARTY_NOTICES.md')`，且"LICENSE 缺失即判失败"，正式包内两个文件都在 | **丢弃 0001 该段**，以主线实现为准 |
| `compatibility-matrix.md` 改 43/50/53/57/134、UI 362/363 | 主线已是 `43 / 50 / 53 / 57 / 134` 与 `363 / 362 / 362 / 362 / 362`（UI 冒烟已扩到 392/393 口径） | **丢弃 0001 该段** |
| `m5-rollback-drill.md` 包哈希沿革 + 三端回滚 | 主线**仍是旧哈希 `5d670ee4…`，且没有 §3.3 三端方案** | **由 0002 通过** |
| `docs/release/release-notes-5.0.0.md` | 主线无此文件（只有 `m6-release-notes.md`） | 由 0002 新增 |

## 3. 0002 的内容与用法

| 项 | 值 |
| --- | --- |
| 补丁文件 | `release-5.0.0/0002-release-register-5.0.0.patch` |
| **适用基线** | **`ff58b0211c3aabd2fcdc9646c80738221ff08d12`** |
| 改动 | `docs/release/m5-rollback-drill.md`（§2.5 哈希沿革、§3.3 三端回滚、§4 结论补行）、新增 `docs/release/release-notes-5.0.0.md`、新增本文件 |
| 业务代码 | **零改动**（`Core/ APL/ UI/ Data/ Media/ Libs/` 一字未动） |
| 对安装包的影响 | **无**：`docs/` 不进包，应用后重打包仍是 `e417c5de…bf39509c` |

```bash
git switch -c merge/5.0.0-register ff58b0211c3aabd2fcdc9646c80738221ff08d12
git am release-5.0.0/0002-release-register-5.0.0.patch
git diff --name-only ff58b02..HEAD    # 只应有 3 个 docs 文件
python3 tools/package.py --out /tmp/post-merge
sha256sum /tmp/post-merge/HuaGuDuo-5.0.0.zip   # 仍须是 e417c5de…bf39509c
```

> 若主线后续重写了 `m5-rollback-drill.md` 的 §2.4/§4，补丁可能冲突；冲突时保留主线措辞，
> 只把"三端无回滚包"这一节与哈希沿革表并进去即可——这两项是**用户可感知**的对外口径，不能丢。

## 4. Ref 现状（已按 refs-only bundle 核对，无需补建 tag）

refs bundle：`huaguduo-5.0.0-refs.bundle`，13 261 522 字节，
SHA256 `5087518003c5b0f068423fb333684514058c19fd9d89591d4565d5b880e17732`，`git bundle verify` 通过。

| ref | 指向 | 说明 |
| --- | --- | --- |
| `refs/heads/main` | `ff58b02` | 与正式包同点（91 提交） |
| `refs/heads/refactor/unified` | `ff58b02` | 与 `main` 同点 |
| `refs/tags/v5.0.0` | annotated `c857f2b` ➜ `ff58b02` | `cat-file -t` = `tag`，`v5.0.0^{}` = `ff58b02` |

**更正**：前一轮记录的 `v5.0.0 = 6e82ed4 → 51eba78` 与 `origin/main = 56086c3` 都来自**定版前的旧 bundle**
（前者是旧 tag，后者是未推送的远端跟踪引用），登记已更正，结论不影响正式包 —— 从 `ff58b02` 重打包
仍为 `e417c5de…bf39509c`。

发布动作因此只剩**推送三个 ref**（`main`、`refactor/unified`、`v5.0.0`），不需要新打或移动 tag。
推送需远端凭据，本任务无凭据，未执行，已记账于 HANDOFF 发布台账。

## 5. 交给主线清理的两项（发布运维不改）

| 项 | 现状 | 建议 |
| --- | --- | --- |
| `Core/Executor.lua` 带 UTF-8 BOM | 门禁剥 BOM 后编译能过；三端老客户端未实机确认 | 主线决定是否去 BOM；改则需重跑门禁 + 三端实机 |
| `tools/__pycache__/*.pyc` 入库 | 不进安装包 | 主线加 `.gitignore`（`__pycache__/`、`*.pyc`）并 `git rm --cached` |

## 6. 边界

- 合并不等于发布：仍需三端实机（泰坦战斗面已按"已接受缺口"处理，见 `release-notes-5.0.0.md` §4.1）。
- 发布运维不改业务代码、不推送 refs（无凭据）；tag 已就位，不需要重打。
- 合规红线不变：**`LICENSE` 必须随包**，不接受外置方案。
