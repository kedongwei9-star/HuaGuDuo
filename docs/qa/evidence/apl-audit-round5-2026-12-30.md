# 第五轮复验证据摘录（`audit/apl-bugs` @ 292510a，2026-12-30）

> 结论见 [质检签字结论](../apl-audit-signoff-2026-12-30.md)；上一轮见 [第四轮复验](../apl-audit-review-2026-12-30.md)。
> 全部命令在 `/tmp/hgd-qa/repo3`（`git clone -b audit/apl-bugs`）执行；产品代码未改，负向对照只在 `/tmp` 副本里做。

---

## E1 交付物身份

```text
$ ls -l audit-apl-bugs.bundle AUDIT_REPORT.md MERGE_NOTES.md
-rw-r--r-- 13530698 audit-apl-bugs.bundle
-rw-r--r--    48684 AUDIT_REPORT.md
-rw-r--r--    15673 MERGE_NOTES.md

$ sha256sum audit-apl-bugs.bundle
94a56b062e657a5fcb16c676a5a65306b5eb175036de99815d1d019eac369e61

$ cat SHA256SUMS.txt
94a56b062e657a5fcb16c676a5a65306b5eb175036de99815d1d019eac369e61  audit-apl-bugs.bundle
ebf539b48247c887846bd5b97aba5c7fd614d8ce89d5b69c643794069bbe8bc2  AUDIT_REPORT.md
889b08127be5cc145f3a965a9d0e0b9f3f9fe8e3be600c906908588a964800f2  MERGE_NOTES.md

$ cd repo3 && git log -1 --format='%H %s'
292510a4d43b5134cd746abc36eed457d5cb0361 docs(audit): 新增 §9.14 质检复验收口; 更正死代码/未覆盖射程门/unmapped 口径
$ git symbolic-ref --short HEAD     → audit/apl-bugs
$ git rev-list --count 51eba78..HEAD → 22
$ git diff --shortstat 51eba78..HEAD → 51 files changed, 2620 insertions(+), 58 deletions(-)
$ git status --porcelain | wc -l     → 0
$ git tag → m0-baseline-client-mop m0-baseline-client-tbc m0-baseline-client-vanilla m0-baseline-main pre-m3 pre-m4 pre-m5 v5.0.0

$ git log --oneline 320174c..HEAD
292510a docs(audit): 新增 §9.14 质检复验收口; 更正死代码/未覆盖射程门/unmapped 口径
79a111a fix(titan/feral): 删掉 intoCatForm/leaveCatForm 的 3 处悬空调用; 审计加专精数与加载期形态用例
058208d docs(audit): 报告 §9.7 改判 + 新增 §9.13 单点解冻声明与第四轮读数
061a9df fix(vanilla/apl): 单点解冻惩戒骑, 修 31801（命令圣印）不在 ActionList 导致 HUD 熄灭
```

---

## E2 门禁（`gates.sh` 总体 rc=0）

```text
== 0) 多 TOC 校验 ==   通过（无缺失、无多余、无重复、共享段逐行一致）
== 1) Lua 语法 ==      checked=142 errors=0 bom=1（BOM Core/Executor.lua 为既有）
== 2) flavor 纪律 ==   违规 0 处 — 通过（含 --core-zero）
== 3) 兼容冒烟 ==      72 / 74 / 68 / 55，全 0 失败
== 4) 核心层逐拍 ==    titan 核心层 diff=0；mop/tbc/vanilla 全部节拍无报错
== 5) 逐专精逐拍 ==    titan 30 diff行=0 / mop 34 diff行=0 / tbc 27 diff行=0 / vanilla 20 diff行=0
                       → specs 合计 111，拍数 111×18 = 1998
== 6) 逐 flavor TOC == 四端"对M3基线diff=0 对兜底TOC diff=0"
== 7) 四套同载 ==      四端"与单套diff行=0"
== 9) UI 冒烟 ==       343 / 343 / 343 / 344（+ Wrath 343）
== 10) 打包 ==         包内语法 134/0；包内冒烟与逐拍复跑一致
== 12) 音频 ==         4851 文件 / 7.31 MB（红线 8MB）
总体 rc=0
```

---

## E3 四端审计（默认口径）

```text
titan    # profile=titan files=30 specs=30   # scenarios=810 errors=0 unmapped=0 globalmiss=0   exit=0
mop      # profile=mop files=34 specs=34     # scenarios=918 errors=0 unmapped=0 globalmiss=0   exit=0
tbc      # profile=tbc files=27 specs=27     # scenarios=729 errors=0 unmapped=0 globalmiss=0   exit=0
vanilla  # profile=vanilla files=20 specs=20 # scenarios=540 errors=0 unmapped=0 globalmiss=0   exit=0

四端：@SPECCOUNT 0、@LOADFAIL 0、@FROZEN 0、@WARN 0、@RANGE 0、@ERR 0、@STRUCT 0、@UNMAPPED 0
@INFO 合计 48（末行非 6603：38；全部场景只返回 1 种结果：10，全为治疗专精）
```

---

## E4 `APL_LOAD_FORM=3`（加载期形态≠0）

```text
# 每端头部均有： # 加载期形态 form=3（用例: 形态≠0 时加载不得中断注册）
titan    # profile=titan files=30 specs=30   # scenarios=810 errors=0 unmapped=0   exit=0
mop      # profile=mop files=34 specs=34     # scenarios=918 errors=0 unmapped=0   exit=0
tbc      # profile=tbc files=27 specs=27     # scenarios=729 errors=0 unmapped=0   exit=0
vanilla  # profile=vanilla files=20 specs=20 # scenarios=540 errors=0 unmapped=0   exit=0
无 @LOADFAIL / @SPECCOUNT
```

---

## E5 负向对照（护栏是否真会红）

```text
# 5-1 重新注入悬空调用 + APL_LOAD_FORM=3（/tmp 副本）
@LOADFAIL ./APL/titan/APL_FeralDruid.lua ./APL/titan/APL_FeralDruid.lua:525: attempt to call a nil value (global 'intoCatForm')
# profile=titan files=30 specs=29
@SPECCOUNT titan 注册专精 29 != 期望 30（有 APL 文件在加载期抛错, 看 @LOADFAIL）
exit=1

# 5-2 同命令跑尖端 292510a
# profile=titan files=30 specs=30
exit=0

# 5-3 撤回 31801 归一（改回 return seal）
@UNMAPPED PALADIN:RETRIBUTION all-cd     id=31801 (ActionList 无此行 → 推荐被清空)
@UNMAPPED PALADIN:RETRIBUTION no-power   id=31801
@UNMAPPED PALADIN:RETRIBUTION nocd-cp1   id=31801
@UNMAPPED PALADIN:RETRIBUTION nocd-cp5   id=31801
# scenarios=540 errors=0 unmapped=4 globalmiss=0
exit=1        ← 惩戒骑已从 @FROZEN 豁免移除（tools/apl_audit.lua:69），同类回归会真红
```

---

## E6 独立探针（我自建的桩，不依赖开发新增开关）

```text
# QA_FORM=3（等价"猫形态下 /reload"）
@REG DRUID:BALANCE / @REG DRUID:FERAL / @REG DRUID:RESTORATION …
# specs=30 ticks=18 errors=0        ← 无 @LOADFAIL，猫德正常注册

# QA_FORM=0
# specs=30 ticks=18 errors=0
```

---

## E7 悬空调用 / 红线 / 31801 静态复核

```text
$ grep -rn "intoCatForm\|leaveCatForm" --include=*.lua . | grep -v "^./tools"
./APL/titan/APL_FeralDruid.lua:481:--[2026-12-30 红线修复: 原 intoCatForm()/leaveCatForm() 会 SetCVar(...)   ← 仅注释

$ grep -rn "SetCVar" --include=*.lua . | grep -v "^./tools"
（仅注释 2 处：APL/titan/APL_FeralDruid.lua:481、APL/APL_Importer.lua:176）

$ grep -n "31801" APL/vanilla/APL_RetPaladin.lua
65:  -- pickSeal 返回的是"本角色已学圣印的客户端 ID"(…实测香草会给 31801)
139: --[2026-12-30 单点解冻修复: 返回前归一到 ActionList 行 ID …]
ActionList 行：{ 20375, "spell", "命令圣印" } / { 20154, "spell", "正义圣印" }

$ APL_AUDIT_TRACE=1 COMPAT_PROFILE=vanilla …
@RET PALADIN:RETRIBUTION steady 20924
@RET PALADIN:RETRIBUTION all-cd 20375
@RET PALADIN:RETRIBUTION no-power 20375
@RET PALADIN:RETRIBUTION nocd-cp1 20375
@RET PALADIN:RETRIBUTION nocd-cp5 20375     ← 全部映射到表内行
```

---

## E8 用例与文档

```text
$ /home/trae/m5-tools/lua tools/apl_import_test.lua        → # 用例 26 条, 失败 0 条
$ /home/trae/m5-tools/lua tools/apl_loader_nodes_test.lua  → # 用例 8 条, 失败 0 条

# 文档对齐抽查
MERGE_NOTES: 尖端 292510a ✔ | 22 个提交 ✔ | cherry-pick 51eba78..292510a ✔ | 快照"与尖端 292510a 一致" ✔
             | unmapped 0 / @FROZEN 0 ✔ | "香草端近战未覆盖" ×3 处 ✔ | 插入行数写 +2618（git 为 +2620）
AUDIT_REPORT: §8.1/§9.4 "仍有 3 处调用点（不是死代码）" ✔ | §9.13 单点解冻声明 ✔ | §9.14 收口 ✔
             | §3.2 白名单仍写"12 个"（代码 COND_ENGINE_FN 实测 13 条：getSpellCD getBuff getDebuff
               targetHpPct manaPct powerRegen getRange isMoving inEncounter inBossFight getHastePercent
               getGearScore isKnownSpell）
```

---

## E9 香草连击点（仍为未实测项）

本轮 APL 代码未再改动该部分；上一轮离线证据（新旧签名取到 CP=5、`/hgd` 诊断由报错转正常）
与本轮 `gates`（vanilla 20 专精 18 拍 diff=0）均保持有效。
7 项实机判据（木桩 2 分钟 ×4 / 切目标 / `/hgd` / 副本一致性）**本轮仍未执行**，须由 M6 在香草客户端完成。
