# 质检签字结论：`audit/apl-bugs` @ `292510a`（第五轮复验）

- 复验对象：`audit/apl-bugs` @ `292510a4d43b5134cd746abc36eed457d5cb0361`（22 提交）
- 上一轮结论：[第四轮复验（不通过）](apl-audit-review-2026-12-30.md)
- 本轮结论：**通过（代码/离线门禁层面），同意合入 `refactor/unified`；实机项按 M6 清单执行，仍为"未实测"**
- 未改动任何产品代码（全部在 `/tmp` 克隆与探针中进行）

---

## 0. 打回项逐条闭环

| 打回项 | 要求 | 本轮实测 | 判定 |
| --- | --- | --- | --- |
| QA-01 泰坦猫德 3 处悬空调用 | 清零且加载期形态≠0 不报错 | `grep intoCatForm\|leaveCatForm` 全仓只剩 1 行**注释**；独立探针 `form=3` → `specs=30`、`@REG DRUID:FERAL`、无 `@LOADFAIL`；`form=0` 同为 30 | **通过** |
| `@SPECCOUNT` 专精数 | 30/34/27/20 | `# profile=titan files=30 specs=30`、`mop 34/34`、`tbc 27/27`、`vanilla 20/20`；无 `@SPECCOUNT` | **通过** |
| `APL_LOAD_FORM=3` | 不再 `@LOADFAIL` | 四端 `APL_LOAD_FORM=3`：无 `@LOADFAIL`/`@SPECCOUNT`，场景 810/918/729/540、errors 0 | **通过** |
| 31801 解冻 | `unmapped`/`@FROZEN` 归零 | vanilla `unmapped=0`、`@FROZEN=0`；4 个场景（`all-cd`/`no-power`/`nocd-cp1`/`nocd-cp5`）均返回 `20375`（表内命令圣印行） | **通过** |
| 文档读数对齐 | 提交数/快照/`unmapped`/死代码表述/射程门口径 | 见 §4（主体已改，仅剩 2 处计数小项） | **通过（附 2 条小项）** |
| vanilla 近战射程门 | 明确登记为未覆盖 | `MERGE_NOTES` §5/§7/§9、`AUDIT_REPORT` §8.2/§9.5/§9.14 均写明"香草端近战未覆盖，`@RANGE` 在 vanilla 档不生效" | **通过** |

**关键一点：新护栏是真的会红，不是摆设。** 我在 `/tmp` 副本里把缺陷重新注入后复跑：

```text
# 注入回 intoCatForm() 调用 + APL_LOAD_FORM=3
@LOADFAIL ./APL/titan/APL_FeralDruid.lua ...:525: attempt to call a nil value (global 'intoCatForm')
# profile=titan files=30 specs=29
@SPECCOUNT titan 注册专精 29 != 期望 30（有 APL 文件在加载期抛错, 看 @LOADFAIL）
exit=1
# 同一命令跑尖端 292510a
# profile=titan files=30 specs=30
exit=0

# 撤回 31801 归一（改回 return seal）
@UNMAPPED PALADIN:RETRIBUTION all-cd/no-power/nocd-cp1/nocd-cp5 id=31801
exit=1                      ← 香草惩戒骑已从 @FROZEN 豁免名单移除（apl_audit.lua:69），回归会真红
```

---

## 1. 交付物与身份

| 项目 | 声明 | 实测 |
| --- | --- | --- |
| bundle 字节数 | 13,530,698 | 13,530,698 ✔ |
| bundle SHA256 | `94a56b062e657a5fcb16c676a5a65306b5eb175036de99815d1d019eac369e61` | 一致，且与 `SHA256SUMS.txt` 一致 ✔ |
| 尖端 | `292510a4d43b5134cd746abc36eed457d5cb0361` | 一致 ✔（`git symbolic-ref` = `audit/apl-bugs`，非 detached） |
| 提交数 | 22 | `git rev-list --count 51eba78..HEAD` = 22 ✔ |
| 报告/说明 | 48,684 B `ebf539b4…` / 15,673 B `889b0812…` | 字节数与 SHA256 均一致 ✔ |
| 工作区 | — | `git status --porcelain` = 0 ✔ |
| 基线 tag | 需可复跑 gates | bundle 内含 `m0-baseline-main` 等 8 个 tag ✔ |

本轮新增 4 个提交：`061a9df`（31801 单点解冻）、`058208d`（文档 §9.13）、`79a111a`（删悬空调用 + 两个护栏）、`292510a`（文档 §9.14）。改动面均与声明一致（`061a9df` 只碰 `APL/vanilla/APL_RetPaladin.lua` + 审计工具，`79a111a` 只碰 `APL/titan/APL_FeralDruid.lua` + 审计工具）。

---

## 2. 门禁复跑

| 门 | 实测 | 判定 |
| --- | --- | --- |
| `gates.sh` 总体 | **rc=0** | 通过 |
| 多 TOC | 5 TOC、无缺失/多余/重复、共享段逐行一致 | 通过 |
| Lua 语法 | `checked=142 errors=0 bom=1`（BOM 为既有） | 通过 |
| flavor 纪律（含 `--core-zero`） | 违规 0 处 | 通过 |
| 兼容冒烟四档 | 72 / 74 / 68 / 55，0 失败 | 通过 |
| 核心层逐拍 | `titan 核心层 diff=0`；其余三端无报错 | 通过 |
| 逐专精逐拍 | **111 专精 1998 拍**（30+34+27+20 ×18），四端 `diff行=0` | 通过 |
| 逐 flavor TOC 逐拍 | 四端"对 M3 基线 diff=0、对兜底 TOC diff=0" | 通过 |
| 四套同端同载 | 四端 `与单套 diff行=0` | 通过 |
| UI 冒烟 | 343 / 343 / 343 / 344（+ Wrath 343） | 通过 |
| 打包 / 结构 / 哈希 / 包内复跑 / 音频 | 全部通过（包内语法 134/0、包内逐拍 diff=0、音频 7.31 MB ≤ 8 MB） | 通过 |

四端审计（27 场景）：

```text
titan    files=30 specs=30   # scenarios=810 errors=0 unmapped=0 globalmiss=0   exit=0
mop      files=34 specs=34   # scenarios=918 errors=0 unmapped=0 globalmiss=0   exit=0
tbc      files=27 specs=27   # scenarios=729 errors=0 unmapped=0 globalmiss=0   exit=0
vanilla  files=20 specs=20   # scenarios=540 errors=0 unmapped=0 globalmiss=0   exit=0
四端 @ERR=0 @STRUCT=0 @UNMAPPED=0 @FROZEN=0 @RANGE=0 @WARN=0 @GLOBALMISS=0
```

`APL_LOAD_FORM=3` 四端复跑：`810 / 918 / 729 / 540`，全部 errors 0、unmapped 0、无 `@LOADFAIL`、无 `@SPECCOUNT`。

用例：导入 **26/26**、装载器 **8/8**。

`@INFO` 仍为 48 条（`末行非 6603` 38 + `全部场景只返回 1 种结果` 10，后者全为治疗专精），与基线同构，非本轮引入。

---

## 3. 两项修复的实质复核（不只是"跑绿"）

### 3.1 泰坦猫德（`79a111a`）

- 3 处调用点（`SetScript OnShow` / `OnHide` / 加载期 `if GetShapeshiftForm()==3`）与只服务于它们的 `RegisterStateDriver` 一并删除；帧只剩 CLEU 统计；
- `grep -rn "intoCatForm\|leaveCatForm"` 全仓仅剩注释；`SetCVar` 全仓仅剩注释（红线保持）；
- **独立探针**（我上一轮自建的 `tools/apl_ticks.lua` 改造版，不依赖开发新加的审计开关）：

  ```text
  QA_FORM=3（等价猫形态 /reload）: @REG DRUID:FERAL；# specs=30 ticks=18 errors=0
  QA_FORM=0（原有门禁口径）      : # specs=30 ticks=18 errors=0
  ```

  → 上一轮"只在 form=0 口径跑绿"的漏检已被真正补上，且我用两套独立手段（开发护栏 / 自建探针）得到同一结论。

### 3.2 香草惩戒骑 31801（`061a9df`，R1 单点解冻）

- `ActionList` 补入 `20154 正义圣印`（原表只有 `20375` 命令圣印）；
- 新增 `sealRowID()`：把 `Engine.pickSeal()` 的返回值（本端已学客户端 ID，实测 31801）归一到表内行 ID，未识别时兜底 `20375`；
- 场景 trace：`all-cd` / `no-power` / `nocd-cp1` / `nocd-cp5` 均返回 `20375`（表内行）→ 映射成功、HUD 不再熄灭；
- 审计 vanilla `unmapped=0`、`@FROZEN=0`；且惩戒骑已从 `@FROZEN` 豁免名单移除（`tools/apl_audit.lua:69`），**同类回归今后会直接让门禁变红**（负向对照 exit=1 已验证）；
- 观察（低，不阻断）：`pickSeal` 候选仅 `{31801, 348704, 20375, 20164}`（命令/正义两系），`sealRowID` 对其它圣印一律归到命令圣印；若将来扩到智慧/光明/十字军圣印，需同步补行，否则会"归一到命令圣印"而非玩家配置。当前候选集下无影响。
- 治理提示：这是对契约 §9 R1 冻结名单的**单点偏离**，报告 §9.13 已作偏离声明；合并时请契约方追认这一个文件的解冻记录。

---

## 4. 文档对齐复核

| 上轮指出 | 本轮实际 | 状态 |
| --- | --- | --- |
| `MERGE_NOTES` 写"12 个提交" | 已改为 22 提交 / 尖端 `292510a` / `51 files +2618 −58` | 已改（插入行数与 git 的 `+2620` 差 2，见下） |
| `MERGE_NOTES` cherry-pick 区间停在 `4e5b710` | 已改为 `51eba78..292510a` | 已改 |
| `MERGE_NOTES` "快照与 `4e5b710` 一致" | 已改为"与尖端 `292510a` 一致" | 已改 |
| 报告称两函数"无调用点死代码" | §8.1/§9.4 已改为"**仍有 3 处调用点（不是死代码）**"，并指向 §9.14 | 已改 |
| 报告写 `unmapped 0`（当时实为 4） | §8.6/§9.11 改注"当时 unmapped 4，走 `@FROZEN`；§9.13 单点解冻后归零"，§9.13/§9.14 给归零读数 | 已改 |
| §9.7 场景数少 `nocd-cp5` | §9.14 ② 明确 4 个场景（含 `nocd-cp5`） | 已改 |
| 白名单"12 个"（实为 13） | **仍写 12 个**（`AUDIT_REPORT.md` §3.2 表；代码 `COND_ENGINE_FN` 实测 13 条） | **未改（文档小项）** |
| vanilla 近战射程门未登记 | 已登记（见 §0 末行，3 处文档） | 已改 |

结论：**文档与工具输出已实质对齐**，仅剩 2 处纯计数小项（白名单 13 写 12、插入行数 2620 写 2618），不影响合并判断，建议下次改文档时顺手修掉。

---

## 5. 残留跟踪项（不阻断本次合入）

| # | 项 | 状态 | 说明 |
| --- | --- | --- | --- |
| 1 | 香草连击点 7 项实机判据 | **未实测** | 代码层已通过（新旧签名取值、`/hgd` 诊断）；7 条判据（木桩 2 分钟 ×4、切目标、`/hgd`、副本一致性）必须在 M6 香草客户端执行，未执行前不得写成"通过" |
| 2 | 治疗 APL 超契约 §2.3 的 64 行 | 待裁决 | 16 个文件、最大 523 行，本轮数据仍逐项吻合；需契约按角色分类放宽或后续压缩 |
| 3 | vanilla 近战射程门未覆盖 | 已登记 | 已按"未覆盖"入档；补不补需产品裁决（先定香草推荐口径，并避开 R1 项） |
| 4 | 内置 111 个 APL 仍是命令式 | 已知 | 契约允许，属后续重构 |
| 5 | 远端 `refactor/unified` 是否仍带 gates 依赖的 `tools/` | 未能核实 | 本沙箱无该远端；合并前需确认，否则回归读数无法复跑 |

---

## 6. 签字

- **结论：通过。** 上一轮唯一 P0（泰坦猫德加载期悬空调用）已清零，并用"专精数硬断言 + 加载期形态开关"补上了原门禁漏检的那一环；31801 已修且回归会让门禁真红；文档读数与工具输出实质对齐。
- **放行范围**：代码与离线门禁层面，同意按 `MERGE_NOTES` 顺序合入 `refactor/unified`（不合并 main）。
- **不覆盖范围**：四端实机（加载/切专精/木桩/战斗/存档迁移/功能提示）与香草连击点 7 项判据**未实测**，由 M6 按清单执行；本签字不代表实机验收通过。
- 复验可复现命令与全部原始读数见 [本轮证据摘录](computer:///workspace/HuaGuDuo-qq221p7y/docs/qa/evidence/apl-audit-round5-2026-12-30.md)。

质检：traeagent（独立复验，未改产品代码）
日期：2026-12-30
