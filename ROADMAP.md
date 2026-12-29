# 路线图（ROADMAP）

按"能不能在一个 PR 里做完"分三档。标 **欢迎认领** 的条目可以任何人来做，认领方式见 [SPEC_OWNERS.md](SPEC_OWNERS.md#怎么认领)；动手前先看 [DEVELOPMENT.md](DEVELOPMENT.md) 与 [CONTRIBUTING.md](CONTRIBUTING.md)。

> 全部条目以 `main`（泰坦 38002）为基准。`client/mop` / `client/tbc` / `client/vanilla` 的待办不在此列——那是各端热修，走对应分支。

## 近期（一个 PR 能完成）

| # | 事项 | 验收标准 | 认领 |
| --- | --- | --- | --- |
| N1 | **逐专精复核法术 ID**：APL 里的 ID 来自外部数据源，部分与泰坦客户端不一致。用 `/lyid` 在客户端遍历核对，一个专精一个 PR | 该专精 APL 的 `S` 表 ID 与客户端实测一致；PR 写明客户端版本 + 核对方式；不动循环结构 | **欢迎认领**（30 个专精可按 [SPEC_OWNERS.md](SPEC_OWNERS.md) 拆开） |
| N2 | **补 `aplVersion` 字段**：30 个 APL 目前都没有 `aplVersion`（契约 `contracts/apl_schema.md` §1 的可选字段），报 bug 时无法定位循环数据版本 | 30 个文件各加一个 `aplVersion = "1.0.0"`（起始值自定）；`/hgd diag` 或 `/hgd test` 能打出该值更佳 | **欢迎认领** |
| N3 | **补 6 个专精的爆发项**：`APL_Loader.lua` 的 `BurstDefs` 里 `PALADIN:HOLY`、`PRIEST:HOLY`、`PRIEST:DISCIPLINE`、`SHAMAN:RESTORATION`、`DRUID:RESTORATION`、`DEATHKNIGHT:BLOOD` 是空表，面板上没有爆发可勾 | 该专精在「爆发」面板出现至少一项，勾选后能实机触发；`SPEC_OWNERS.md` 状态由「无爆发项」改为「已实现」 | **欢迎认领** |
| N4 | **`tools/api_static_check.js` 缺事实库时给可读提示**：现在直接 `ENOENT` 栈回溯，新人以为仓库坏了 | 缺 `api_facts.json` 时打印一行"请先运行 build_api_factbase.js"并退出码 2 | **欢迎认领** |
| N5 | **`sync.ps1` 增加 `-Target all` 预览**：现在要逐个 `-Target` 跑 | 一条命令列出四个客户端的差异清单；不加 `-Apply` 不写文件 | 欢迎认领 |
| N6 | **专精认领**：把 `SPEC_OWNERS.md` 里你熟悉的那几行改成自己的 handle | 表格「认领人」列更新；PR 里附一次该专精的木桩结论 | **欢迎认领** |

## 中期（需要设计或跨文件改动）

| # | 事项 | 现状与卡点 | 认领 |
| --- | --- | --- | --- |
| M1 | **把 RFC 流程落成可操作的模板**：`contracts/*.md` §8 要求 RFC + 双签才能动冻结项，但仓库里没有 RFC 模板 | 需要一个 `.github/ISSUE_TEMPLATE/rfc.yml`（影响面、契约章节、红线触碰、回滚方案） | 欢迎认领 |
| M2 | **四专精解冻评估**：`APL_FrostMage.lua`、`APL_BalanceDruid.lua`、`APL_RetPaladin.lua`、`APL_BMHunter.lua` 被 `contracts/apl_schema.md` §9 冻结 | 需要至少一次真实 RFC 走通全流程，证明冻结不是死锁；解冻后补实机回归结论 | 原作者主导 |
| M3 | **治疗专精的辅助施放**：`README.md`「已知边界」第 4 条声明治疗辅助需各 APL 登记 `registerHealSpell`，而代码里**尚无该函数** | 需要先在 `Engine`/`Executor` 定义登记接口并改契约，再逐专精接入；不做自动加血 | 欢迎认领（先开 issue 讨论接口） |
| M4 | **`client/mop` 独有模块是否回灌 main**：MoP 分支多出 `HGD_APLEditor.lua`、`HGD_HealerCore.lua`、`HGD_Profiles.lua`、`HGD_StringDecode.lua`、`Shadow.lua` 与武僧三系 APL | 必须人工逐文件比对（`PROCESS.md` §0 禁止硬覆盖）；回灌要按模块拆成多个 PR | 原作者主导 |
| M5 | **工具链可复现性**：事实库产物在 `docs/qa/`（不入库），别人 clone 后跑不了静态检查 | 要么文档化"没有 wow-ui-source 镜像时怎么降级"，要么提供一份最小可用的公开事实库子集 | 欢迎认领 |
| M6 | **遥测落地**：`contracts/telemetry_schema.md` 已定义事件与字段，但**没有实现**（仓库无 `telemetry/` 目录） | 新建目录需 RFC；实现后要能给 `/hgd` 提供推荐命中率、失败归因 | 欢迎认领 |

## 长期（方向性）

| # | 事项 | 说明 |
| --- | --- | --- |
| L1 | **四客户端核心收敛**：目前 `main` 与三个 `client/*` 的核心文件是四条独立演进线（TOC、核心文件、APL 集合都不同） | 目标是一套核心按 `WOW_PROJECT_ID` 运行时分支；前提是先有跨端回归手段，否则仍是硬覆盖风险 |
| L2 | **性能基线可复现**：`contracts/engine_api.md` §7.2 定了 P95 ≤ 0.3 ms 等预算 | 需要一个可重复的测量脚本（`/hgd` 已有 `rec`、`status` 等诊断命令可作数据源） |
| L3 | **首领战时间轴数据众包**：`Data/BossLibrary.lua` 是纯数据表 | 需要定义数据格式与提交校验方式，按首领拆分认领 |
| L4 | **APL 编辑器的跨端统一**：MoP 分支有 `HGD_APLEditor.lua` / `HGD_APLUtil.lua`，`main` 没有 | 与 L1 绑定，先解决核心收敛 |

## 明确不做

- **不代打**：不自动施法、不自动选目标、不自动移动。所有施放必须由玩家的硬件点击经安全信道触发（`contracts/engine_api.md` §7.1 R4）。
- **不联网**：插件侧零网络请求，采集只落本地 SavedVariables。
- **不碰释放层禁区**：`Core/Executor.lua` 顶部 1–5 条不受理任何"优化"PR（见 `contracts/engine_api.md` §7.3）。
- **不做一键覆盖四端**：不接受"用 `main` 覆盖所有客户端目录"的同步方案。

## 这份路线图怎么维护

- 完成一条就在对应 PR 里删掉该行（不要留 `~~删除线~~` 堆历史），并在 PR 描述里写验收证据。
- 新增条目请说明：**为什么要做、验收怎么判、卡在哪**。说不清验收的不进路线图。
