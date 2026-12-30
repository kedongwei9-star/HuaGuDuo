# HuaGuDuo 5.0.0 发布就绪评审报告

| 项目 | 内容 |
| --- | --- |
| 评审对象 | `HuaGuDuo-5.0.0.zip` + `huaguduo-m5-handoff/` 交接件 |
| 评审范围 | 文件数、五套 TOC、版本号、音频索引、SHA256、白名单、门禁复跑、回滚可验证性 |
| 评审日期 | 2026-12-30 |
| 评审角色 | 发布运维（只评审，**未**打 tag、**未**发版、**未**改业务代码） |
| 权威源 | bundle `huaguduo-m5.bundle` → `ca6e745f8267f20dc52777cfa2fecdf6e4ace91c`（tree `7d1512e105b4cf1ae3d833639cc075a42120434e`） |
| 评审结论 | **暂缓发布（No-Go）**：P1/P2 已按 §九 完成整改，仅剩 **P0 质检签字** 未取得；未打 tag、未发布 |

> **第三轮（2026-12-30 正式包定版）**：发布登记已切到正式包
> **`e417c5de4681661c5354c27076b046a0fcdfbe0cf9700009fde3e170bf39509c`**
> （5005 文件 / 11 602 326 字节原始 / 8 717 112 字节 zip，基线 `ff58b02`，与 QA 签字件同包未重打）。
> 此前的 `a976ab37…`（评审整改包）与 `f780d779…`（评审前包）**全部作废**。详见 §十。

> **第二轮（2026-12-30 整改后复查）**：P1 三项、P2 三项已处理或转交，详见 §九。
>
> **裁决与状态（2026-12-30）**：保留 5005 新包，许可证必须随包、合规风险不外置；
> 旧包作废。**仍挂起**：不发布、不打新 tag、不推远端，等熊猫人/远征/经典三端实机与战斗面签字。

---

## 一、结论摘要

**包本身是干净的、可复现的、可验证的**：5003 个文件、8 689 470 字节、sha256 `f780d779…888e24`，我在独立沙箱里从 bundle 重新导入 `ca6e745` 并用同一套脚本重打包，得到**逐字节相同**的 zip；12 组门禁复跑 `总体 rc=0`，读数与交接件一致。

**但现在不能发**，原因不在包，在流程与文档：

1. 质检未签字，四端实机一栏在兼容矩阵里全部写着「未验证（M6）」；
2. 兼容矩阵（自称「唯一口径」）的 TOC 文件数与 UI 冒烟读数仍是 M4 阶段的旧值，与实际包不符；
3. 包内不含 `LICENSE`（GPL-3.0）与 `THIRD_PARTY_NOTICES.md`。

详见第六节阻塞项。

> 说明：交接件中未找到「自检 85/85」的原始记录文件。本报告以可复核的 12 组门禁读数（`runner/gates.sh` 复跑）为准；若 85/85 指某份清单，请指明出处以便并入本报告的检查清单口径。

---

## 二、核对结果

### 2.1 版本库与 tag

| 核对项 | 期望（交接件） | 实测 | 结论 |
| --- | --- | --- | --- |
| HEAD | `ca6e745…` | `ca6e745f8267f20dc52777cfa2fecdf6e4ace91c` | 一致 |
| HEAD tree | `7d1512e…` | `7d1512e105b4cf1ae3d833639cc075a42120434e` | 一致 |
| 提交数 | 58 | 58 | 一致 |
| tag 数 | 8 | `v5.0.0`、`pre-m5`、`pre-m4`、`pre-m3`、`m0-baseline-{main,client-mop,client-tbc,client-vanilla}` | 一致 |
| `v5.0.0` | → `ca6e745` | `ca6e745f8267f20dc52777cfa2fecdf6e4ace91c` | 一致 |
| `pre-m5` | `fe67e78` | `fe67e78cfab464e001d93918cfbb279748e16bbf` | 一致 |
| `pre-m4` | `c3b9b4f` | `c3b9b4f214d568f49fca529c0ff5acb1856b85db` | 一致 |
| `pre-m3` | `9d0a240` | `9d0a2404b97b7bdf2ff03f5241b0dad07ab8c0f9` | 一致 |

`git clone huaguduo-m5.bundle` 为自包含全量历史，独立环境下可直接复现上述引用。

### 2.2 安装包

| 核对项 | 交接件声明 | 实测 | 结论 |
| --- | --- | --- | --- |
| 文件数 | 5003 | 5003（`unzip -Z1` 非目录条目 5003，**无重复条目**） | 一致 |
| zip 字节 | 8 689 470 | 8 689 470 | 一致 |
| 解压原始字节 | 11 532 053 | 11 532 053 | 一致 |
| zip SHA256 | `f780d779…888e24` | `f780d779b26a66c735adebc3ecb39c755ab5d7c757fd53ab1bbe581e0d888e24` | 一致 |
| 顶层目录 | 仅 `HuaGuDuo/` | 仅 `HuaGuDuo/`（`APL Core Data Libs Media UI` + 5 TOC） | 一致 |
| 逐文件 SHA256 | 5003 行清单 | `sha256sum -c` 全通过（rc=0，无输出） | 一致 |
| 逐文件 MD5 | 5003 行清单 | `md5sum -c` 全通过 | 一致 |
| MANIFEST | 5003 条 size/md5/sha256/path | 5003 条，与两份 SUM 清单同源 | 一致 |
| `package.py --verify` | 逐条通过 | 通过：`顶层 HuaGuDuo/、5 个 TOC、5003 个文件、无 docs/tools/contracts/.git、哈希逐条复算一致` | 一致 |
| 可复现性 | 两打一致 | 从 bundle 的 `ca6e745` 重打包，sha256 **完全相同** | 一致 |

### 2.3 五套 TOC

| TOC | Interface | 装载条目 | `## Version` | APL 池 | 缺失/重复 |
| --- | --- | --- | --- | --- | --- |
| `HuaGuDuo_Vanilla.toc` | 11509 | 43 | 5.0.0 | `APL/vanilla`（20 专精） | 0 / 0 |
| `HuaGuDuo_TBC.toc` | 20506 | 50 | 5.0.0 | `APL/tbc`（27 专精） | 0 / 0 |
| `HuaGuDuo_Wrath.toc` | 38002 | 53 | 5.0.0 | `APL/titan`（30 专精） | 0 / 0 |
| `HuaGuDuo_Mists.toc` | 50504 | 57 | 5.0.0 | `APL/mop`（34 专精） | 0 / 0 |
| `HuaGuDuo.toc`（兜底） | 11509,20506,38002,50504 | 134 | 5.0.0 | 四端全量（111 专精） | 0 / 0 |

- 五个 TOC 引用的路径**全部存在**，装载条目**无重复**；包内 134 个 `.lua` **全部被至少一个 TOC 引用**（孤儿 0）。
- 版本号一致性：五个 TOC 的 `## Version` = 5.0.0 = 包名 `HuaGuDuo-5.0.0.zip` = 发布 tag `v5.0.0`。
- 编码：五个 TOC 均为 UTF-8 无 BOM、LF 换行，中文 `## Title` 正常。
- 加载顺序不变量（兜底 TOC）：`Engine`(42) → `VoiceIndex`(49) → `Executor`(181) → `Dispel`(184) → `HudData`(186) → `HudManager`(188) → `Voice`(193)，与交接件声明逐行一致。
- 元数据差异是有意为之且已在提交 `41ce196` 记录理由：只有兜底与 Vanilla 声明 `## SavedVariables: LianYunDB`（经典旧世旧插件迁移来源），TBC/Wrath/Mists 不加。
- `tools/check_toc.py` 在解压后的包上独立运行：`结果：通过（无缺失、无多余、无重复、共享段逐行一致）`。

### 2.4 音频索引

| 核对项 | 实测 | 结论 |
| --- | --- | --- |
| 索引技能名 | 539 | 与交接件一致 |
| 期望文件 | 539 × 3 音色 × 3 音量 = 4851 | — |
| 实有 mp3 | 4851（无其它扩展名） | 一致 |
| 一一对应 | 缺失 0 / 多余 0（逐哈希 × 9 条路径全命中） | 通过 |
| 0 字节文件 | 0（单文件 656–3716 字节） | 通过 |
| 总体积 | 7 670 088 字节 = 7.31 MB，红线 8 MB，余量 0.69 MB | 通过 |
| 音色分布 | `female_calm` 2.61 MB / `female_bright` 2.09 MB / `male_calm` 2.61 MB，各 1617 个 | 通过 |
| `tools/check_voice.py` 独立复跑 | `每个名字 9 个文件齐全、与可推荐技能名一一对应、体积达标` | 通过 |

### 2.5 白名单与包内容溯源

- 包内 **无** `docs/`、`tools/`、`contracts/`、`.git/`、`.github/`、`__pycache__`；**无** `*.md`、`*.ps1`、`*.json`。
- 反向溯源：把包内 5003 个文件与 `ca6e745` 树逐字节比对，**哈希不一致 0 个**，说明包确实由该提交打出，没有夹带未提交改动。
- `ca6e745` 共 5057 个受版本控制文件，未进包的 54 个全部属于白名单排除项（`docs/`、`tools/`、`contracts/`、`.github/`、根目录 `*.md`、`sync*.ps1`、`*.pyc`）。
- 12 张 `Media/*.tga` 与代码中的贴图名字引用一一对应，无缺图。

### 2.6 门禁复跑（独立环境，12 组）

| # | 门禁 | 复跑读数 |
| --- | --- | --- |
| 0 | 多 TOC 校验 | 通过，5 TOC / 运行文件 4998 / 无缺失无多余无重复 / 版本全 5.0.0 |
| 1 | Lua 语法（真 5.1） | `checked=139 errors=0`；包内 `134/0`；BOM 1 处（`Core/Executor.lua`） |
| 2 | 层级纪律 + 直调 API | 扫描 131 个 .lua，违规 0；`--core-zero` 通过；核心层直调 0 处 |
| 3 | 兼容冒烟四档 | 泰坦 72 / 熊猫人 74 / 远征 68 / 经典旧世 55，全 0 失败 |
| 4 | 核心层逐拍 | 泰坦对 M0 基线 diff=0；另三档 exit=0 |
| 5 | 逐专精逐拍（兜底） | 30+34+27+20 = 111 专精 × 18 拍 = 1998 条 diff=0 |
| 6 | 逐 flavor TOC 逐拍 | 四档对 M3 基线 diff=0、对兜底 diff=0 |
| 7 | 四套同端同时加载 | 四端 exit=0，与单套 diff=0 |
| 8 | Node 静态 API | **跳过**（缺 `docs/qa/api_factbase/api_facts.json`） |
| 9 | 表现层加载冒烟 | 泰坦/熊猫人/远征 362 通过 0 失败；经典旧世 363 通过 0 失败 |
| 10 | 白名单打包 + 包内复跑 | 5003 文件 / 8 689 470 字节 / sha256 `f780d779…888e24`；包内语法 134/0、TOC 通过、冒烟 72/74/68/55、逐拍 diff=0、UI 362/362/362/363 |
| 11 | 预置存档回归 | 兜底/Wrath/Mists/TBC 各 365 / 0；Vanilla 366 / 0 |
| 12 | 随包音频 | 539 名 / 4851 文件 / 7.31 MB，一一对应 |
| — | **总体** | **rc=0** |

### 2.7 回滚包

| 核对项 | 实测 | 结论 |
| --- | --- | --- |
| 包名 | `HuaGuDuo-4.9.0-rollback.zip` | — |
| SHA256 | `93bf2f49047cb11126f6ee0640e67ee0bb3cdba8df54a71c4981262b530aee26` | 与交接件一致 |
| 文件数 | 143 | 一致 |
| 包内 TOC | 仅 1 个 `HuaGuDuo.toc`，`Interface 38002`、`Version 4.9.0` | 一致 |
| 逐文件哈希 | `sha256sum -c` 全通过 | 通过 |
| 存档兼容 | 4.9.0 与 5.0.0 的 `CONFIG_VERSION` 均为 **30** | 「回退只补不改」成立 |

---

## 三、四端安装步骤

### 3.0 前置（四端通用）

1. **完全退出游戏**（含战网客户端后台残留进程）。
2. 备份存档目录 `<客户端根目录>\WTF\Account\<账号>\SavedVariables\`，重点备份 `HuaGuDuoDB.lua`（Vanilla 端另备份 `LianYunDB.lua`）。
3. 校验安装包哈希（任选其一）：

```bash
sha256sum HuaGuDuo-5.0.0.zip
# 期望 f780d779b26a66c735adebc3ecb39c755ab5d7c757fd53ab1bbe581e0d888e24
```

4. 解压后确认顶层是**唯一的** `HuaGuDuo\` 目录，且该目录直属包含 5 个 `.toc` 与 `APL Core Data Libs Media UI` 六个子目录、共 5003 个文件。
5. **若曾装过旧版本，先删除整个 `Interface\AddOns\HuaGuDuo\` 再放新目录**（不要覆盖式混装）。

### 3.1 泰坦 / 巫妖王 3.80.2（Interface 38002）

| 步骤 | 操作 |
| --- | --- |
| 1 | 拷贝到 `<客户端根目录>\_classic_titan_\Interface\AddOns\HuaGuDuo\` |
| 2 | 落地校验：`Interface\AddOns\HuaGuDuo\HuaGuDuo.toc` 存在，且同目录有 `HuaGuDuo_Wrath.toc` |
| 3 | 进游戏 → 角色选择界面「插件」列表应只出现**一个** `HuaGuDuo`（不勾选「载入过期插件」也应可见） |
| 4 | 进游戏执行 `/hgd diag`：flavor 应为 `Wrath`，TOC 选取 `HuaGuDuo_Wrath.toc`，循环数据 `APL\titan`（30 专精） |
| 5 | 切一次专精，确认推荐条出现且无 Lua 报错（`/console scriptErrors 1` 打开错误框观察） |

### 3.2 熊猫人之谜 5.5.4（Interface 50504）

| 步骤 | 操作 |
| --- | --- |
| 1 | 拷贝到 `_classic_\Interface\AddOns\HuaGuDuo\` |
| 2 | 落地校验：`HuaGuDuo_Mists.toc` 与 `HuaGuDuo.toc` 同目录 |
| 3 | 插件列表只出现一个 `HuaGuDuo` |
| 4 | `/hgd diag`：flavor = `Mists`，TOC = `HuaGuDuo_Mists.toc`，数据池 `APL\mop`（34 专精，含武僧） |
| 5 | 若玩治疗专精，另验 `/hgd dispel`（MoP 另有 `MONK:MISTWEAVER`） |

### 3.3 燃烧的远征 2.5.6（Interface 20506）

| 步骤 | 操作 |
| --- | --- |
| 1 | 拷贝到 `_anniversary_\Interface\AddOns\HuaGuDuo\` |
| 2 | 落地校验：`HuaGuDuo_TBC.toc` 与 `HuaGuDuo.toc` 同目录 |
| 3 | 插件列表只出现一个 `HuaGuDuo` |
| 4 | `/hgd diag`：flavor = `TBC`，TOC = `HuaGuDuo_TBC.toc`，数据池 `APL\tbc`（27 专精） |
| 5 | 重点确认：无 DK/武僧职业的专精被错误注册（池内本就没有，Loader 应跳过） |

### 3.4 经典旧世 1.15.9（Interface 11509）

| 步骤 | 操作 |
| --- | --- |
| 1 | 拷贝到 `_classic_era_\Interface\AddOns\HuaGuDuo\` |
| 2 | 落地校验：`HuaGuDuo_Vanilla.toc` 与 `HuaGuDuo.toc` 同目录 |
| 3 | 插件列表只出现一个 `HuaGuDuo` |
| 4 | `/hgd diag`：flavor = `Vanilla`，TOC = `HuaGuDuo_Vanilla.toc`，数据池 `APL\vanilla`（20 专精） |
| 5 | **旧存档迁移验证**：若曾用 LianYun 版插件，进游戏后确认配置被继承（TOC 已恢复 `LianYunDB` 声明，迁移才可能触发） |
| 6 | 注意：Vanilla 池无治疗专精 APL，一键驱散在本端不激活属预期 |

### 3.5 三端/四端识别失败的兜底口径

若某端未能识别 flavor TOC（老客户端只认带连字符的写法等），客户端会回落到 `HuaGuDuo.toc`（四端全量 134 个文件），由 `APL\APL_Loader.lua` 按 flavor 只挂载本端那一池。此时 `/hgd diag` 会显示兜底 TOC，**功能不丢**，属可接受结果。

---

## 四、回滚步骤

### 4.1 按严重度分四级（从轻到重）

| 级别 | 动作 | 适用 | 代价 |
| --- | --- | --- | --- |
| L1 | 只关多 TOC：删掉 4 个 `HuaGuDuo_*.toc`，保留 `HuaGuDuo.toc` | 怀疑 flavor TOC 选错/未识别 | 行为等价 M4，功能不丢 |
| L2 | 冻结新功能：关「非战斗渐隐」等 HUD 开关，或 `/hgd` 内关闭朗读/驱散 | 表现层疑虑 | 无需重装 |
| L3 | 整体退回 4.9.0 回滚包 | 泰坦端出现阻塞性问题 | 见 4.2，可逆 |
| L4 | 卸载插件：删除 `Interface\AddOns\HuaGuDuo\` | 任意端想彻底回退到装之前 | 存档保留在 WTF，可再装回 |

### 4.2 用户侧：5.0.0 → 4.9.0（仅泰坦端有对应旧版）

1. 关闭游戏；
2. **删除整个** `_classic_titan_\Interface\AddOns\HuaGuDuo\` 目录——不要覆盖安装，5.0.0 多了 4 个 flavor TOC 与 `APL\` 分池目录，混装会留下只增不减的残留文件；
3. 校验回滚包：`sha256sum HuaGuDuo-4.9.0-rollback.zip` 应为 `93bf2f49047cb11126f6ee0640e67ee0bb3cdba8df54a71c4981262b530aee26`；
4. 解压，把里面唯一的 `HuaGuDuo\` 目录放进 `_classic_titan_\Interface\AddOns\`；
5. 进入该目录执行 `sha256sum -c HuaGuDuo-4.9.0-rollback-SHA256SUMS.txt`，应无任何 FAILED；
6. 启动游戏 `/reload`，`/hgd diag` 确认专精识别与循环挂载正常；
7. **存档不用动**：4.9.0 与 5.0.0 的 `CONFIG_VERSION` 同为 30，回退不触发存档降级，也不需要清 `WTF`。

### 4.3 另外三端（Vanilla / TBC / Mists）的回退口径

**这三端没有 4.9.0 可退**——4.9.0 是泰坦单端包（单 TOC、Interface 38002），本就不支持它们。因此这三端的回滚只有 L1（保留兜底 TOC）与 L4（卸载）两种。发布说明里必须写清这一点，避免用户按「回滚包」去装一个跑不起来的版本。

### 4.4 维护者侧：仓库回退

```bash
git switch -c rollback/v5 pre-m5     # fe67e78，不要在 detached HEAD 上改
# 或在主线上逐个撤 M5 提交
git revert --no-commit a6547ed 8231de8 61567c5 8ed2d60 7ee0b15 3063893
```

回滚可逆性已被演练验证：从 `pre-m5` 复位后重打 5.0.0，sha256 与发布包相同（本次评审同样复现了该确定性）。

---

## 五、发布前检查清单

### A. 交付物完整性（本次已全部核对通过，发布前再点一遍）

- [ ] `sha256sum HuaGuDuo-5.0.0.zip` = `f780d779b26a66c735adebc3ecb39c755ab5d7c757fd53ab1bbe581e0d888e24`
- [ ] 包内文件数 = 5003，解压原始字节 = 11 532 053，顶层唯一 `HuaGuDuo/`
- [ ] 解压后在 `HuaGuDuo/` 内 `sha256sum -c HuaGuDuo-5.0.0-SHA256SUMS.txt` 无 FAILED
- [ ] 5 个 TOC 全在，`## Version` 全为 5.0.0，Interface 为 11509 / 20506 / 38002 / 50504 + 兜底逗号列表
- [ ] 装载条目 43 / 50 / 53 / 57 / 134，无缺失、无重复、无孤儿 `.lua`
- [ ] `Media/Voice` 为 4851 个 mp3，无其它扩展名，合计 ≈ 7.31 MB（红线 8 MB）
- [ ] 包内无 `docs/ tools/ contracts/ .github/ __pycache__/ *.md *.ps1 *.json`
- [ ] `python3 tools/package.py --verify <zip>` 通过
- [ ] `python3 tools/check_toc.py --root <解压目录>` 通过
- [ ] `python3 tools/check_voice.py <解压目录>` 通过

### B. 门禁与可复现性

- [ ] `bash runner/gates.sh <out> <仓库根>` 总体 rc=0（本次复跑已通过）
- [ ] 从 `ca6e745` 重打包，sha256 与发布包逐字节相同（可复现性，本次已验证）
- [ ] 门禁 #8（Node 静态 API）判定为「跳过」而非「通过」，且该结论写进发布说明（缺 `api_facts.json`）
- [ ] 确认 HEAD 非 detached、工作区干净

### C. 合规与文档

- [ ] **包内或分发页附带 `LICENSE`（GPL-3.0）** ← 当前缺失
- [ ] **包内保留 `Libs/LibCustomGlow-1.0/LICENSE`**（MIT，声明要求不得删除）← 已在包内
- [ ] **`THIRD_PARTY_NOTICES.md` 的第三方声明随分发可见** ← 当前缺失
- [ ] 兼容矩阵 `docs/release/compatibility-matrix.md` 数据更新到 5.0.0 实际值 ← 当前不一致
- [ ] 回滚演练记录中引用的包哈希更新为 `f780d779…` ← 当前为旧值
- [ ] 发布说明注明：Vanilla 无治疗 APL / 无施放前视线与距离 API / 朗读为 espeak 机械音

### D. 发布动作（评审通过后才执行）

- [ ] 拿到质检签字（四端实机验收单）
- [ ] 推送分支与 tag：当前远端 `refactor/unified` 仍停在 `ea7c7ce`，`v5.0.0` 只存在于 bundle 内
- [ ] 打/确认 annotated tag `v5.0.0` → `ca6e745`，并与包同批发布
- [ ] 发布后公示：包哈希、5003 文件、7.31 MB 音频余量、三端无回滚包的口径
- [ ] 准备回滚值班：一旦出现问题，按第四节 L1→L4 逐级执行并记录

---

## 六、当前阻塞项

> 下表是**第一轮**评审时的状态。第二轮整改已完成 P1/P2 大部分项，**逐项状态以 §九 为准**，
> 本节保留原始记录以便追溯。

| 级别 | 阻塞项 | 现状与依据 | 责任方 | 关闭条件 |
| --- | --- | --- | --- | --- |
| **P0** | **质检未签字，四端实机零验证** | `docs/release/compatibility-matrix.md` §3 四端六列全部为「未验证（M6）」；按发布规则「仅在质检签字后执行发布」，当前不具备发布授权 | 质检 | 四端实机验收单签字（加载无错、TOC 选取、切专精、木桩推荐、旧档迁移、HUD） |
| **P1** | **兼容矩阵与实物不符** | §1「TOC 内 .lua」列写 38/45/48/52/129，实测 43/50/53/57/134（差 5：`Dispel`、`HudData`、`HudManager`、`Voice`、`VoiceIndex`）；§2 UI 冒烟仍写 15/0，实测 362/363 | 架构师/文档维护 | 矩阵更新到 5.0.0 实际读数并复核 |
| **P1** | **GPL-3.0 合规缺口** | 白名单把 `*.md` 一刀切排除，导致 `LICENSE` 与 `THIRD_PARTY_NOTICES.md` 都不在包内；`Libs/LibCustomGlow-1.0/LICENSE` 虽已随包（满足 MIT「不得删除」），但 GPL-3.0 要求随分发提供许可证副本，第三方渠道通常也强制要求 | 发布运维 + 架构师 | 在包内或分发页附 `LICENSE`，并让第三方声明随分发可见 |
| **P1** | **回滚演练文档哈希过期** | `docs/release/m5-rollback-drill.md` §2.4 写「当前发布包 `5d670ee4…8117f4`」，实际发布包为 `f780d779…888e24`（`ca6e745` 之后又有 UI 变更） | 发布运维 | 文档同步为最终包哈希 |
| **P1** | **三端无回滚包** | `rollback/` 内只有 4.9.0（单 TOC、Interface 38002），仅覆盖泰坦端；Vanilla/TBC/Mists 端无旧版可退 | 发布运维 | 发布说明明确三端只能 L1/L4 回退，并在验收单中确认已告知 |
| P2 | `Core/Executor.lua` 带 UTF-8 BOM | 门禁是「剥 BOM 后」用真 Lua 5.1 编译（`bom=1`）；4.9.0 只在泰坦端实机跑过，Vanilla 1.15.9 / TBC 2.5.6 对 BOM 的容忍度未实机确认 | 质检 | 四端 `/reload` 无 Lua 错误即为关闭；若报错则需架构师去 BOM |
| P2 | `tools/__pycache__/*.pyc` 入库 | `ca6e745` 提交了 2 个 `.pyc`；已确认不进包，属仓库卫生问题 | 架构师 | 加 `.gitignore` 并清理 |
| P2 | 远端未推送 | 远端 `refactor/unified` 仍为 `ea7c7ce`，`v5.0.0` 仅在 bundle 内；一旦本机丢失，发布物无法从远端重建 | 发布运维 | 推送分支 + tag 并核对远端指向 `ca6e745` |
| P2 | 评审环境工作区是 4.9.0 树 | 本任务工作区 `/workspace/HuaGuDuo-43n3epau` 为 `56086c3`（单提交、`## Version: 4.9.0`、只有 1 个 TOC），**不是** 5.0.0 树 | 发布运维 | 发布只允许从 bundle 导入的 `ca6e745` 打；禁止在该工作区直接打包 |
| P2 | 门禁 #8 跳过 | 缺 `docs/qa/api_factbase/api_facts.json`，静态 API 校验未执行；直调 API 把关仅靠纪律脚本白名单 | 架构师 | 在发布说明中如实标注为「跳过」，不得表述为「通过」 |

---

## 七、评审方法与复现命令

本次评审在独立沙箱执行，全部结论可由以下命令复现（不改任何业务代码）：

```bash
# 1. 导入版本库
git clone /home/trae/huaguduo-m5-handoff/huaguduo-m5.bundle /tmp/hgd-rel
cd /tmp/hgd-rel && git rev-parse HEAD HEAD^{tree} && git rev-list --count HEAD && git tag

# 2. 校验安装包
sha256sum HuaGuDuo-5.0.0.zip
unzip -Z1 HuaGuDuo-5.0.0.zip | grep -v '/$' | wc -l
unzip -q HuaGuDuo-5.0.0.zip -d /tmp/zx
cd /tmp/zx/HuaGuDuo && sha256sum -c /path/to/HuaGuDuo-5.0.0-SHA256SUMS.txt

# 3. 结构 / TOC / 音频
python3 tools/package.py --verify /path/to/HuaGuDuo-5.0.0.zip
python3 tools/check_toc.py --root /tmp/zx/HuaGuDuo
python3 tools/check_voice.py /tmp/zx/HuaGuDuo

# 4. 12 组门禁
bash runner/gates.sh /tmp/gate-out /tmp/hgd-rel   # 末行应为 总体 rc=0
```

> 第二轮整改后，仓库根应切到 `release/5.0.0-readiness`（`f86bbe9`），重打包读数为
> 5005 文件 / 11 568 920 字节 / zip 8 702 888 字节 / `a976ab37…7cc8476b`；
> 若打出 5003 或别的哈希，说明树不对（多半在 4.9.0 工作区或漏了整改提交）。

---

## 八、评审意见

技术交付物这一层我没有找到任何必须打回的问题：文件数、五套 TOC、版本号、音频索引、SHA256 五项全部对得上，而且包能从 `ca6e745` 逐字节重现，回滚点与回滚包也都还站得住。

**建议按 No-Go 处理，等 P0（质检签字）关闭、P1 三项（矩阵更新、许可证补齐、回滚文档哈希）处理完再动发布**。其中 P1 里真正影响用户的是 GPL 合规与三端无回滚包这两条——前者是法律面，后者是用户真出问题时会被误导向一个跑不起来的包。P2 的 BOM 问题不需要在发布前阻塞，但要写进四端实机验收单的第一项，让质检在 `/reload` 时专门盯一眼 Lua 报错。

> 第二轮整改后：P1 三项已全部关闭，P2 已按指示记录并转交，**唯一剩下的发布阻塞仍是 P0**。整改明细见下节。

---

## 九、第二轮整改复查（2026-12-30）

整改落在一个独立分支 `release/5.0.0-readiness`（基于 `ca6e745`），只有一个提交
`f86bbe9 chore(release): 发布评审整改 —— 许可文件随包 + 兼容矩阵/回滚文档校正 + 发布说明`，
改动 5 个文件 **全部是分发层与文档**：`tools/package.py`、`docs/release/compatibility-matrix.md`、
`docs/release/m5-rollback-drill.md`、`docs/release/release-notes-5.0.0.md`、
`docs/release/mainline-merge-note-5.0.0.md`（后两者为新增）。
`Core/ APL/ UI/ Data/ Media/ Libs/` **零改动**——包内这 5003 个文件与 `ca6e745` 逐字节相同。
整改补丁：[0001-release-5.0.0-readiness.patch](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/0001-release-5.0.0-readiness.patch)。

### 9.1 逐项状态

| # | 要求 | 状态 | 证据 |
| --- | --- | --- | --- |
| 1 | 兼容矩阵更新为实测 43/50/53/57/134、UI 362/363，四端六列补实际状态 | **已修** | §1 最后一列改为 43/50/53/57/134 并注明构成与旧值来源；§2 表现层冒烟 15/0 → 362/363，另补「预置存档回归 365/366」「随包音频 4851/7.31 MB」两行；§3 四端六列改为 `未验证／离线✔` 分列标注，并声明"只能由质检签字"；§4 新增「Vanilla/TBC/Mists 无对应回滚包」一行 |
| 2 | 白名单纳入 `LICENSE`、`THIRD_PARTY_NOTICES.md` 及必要许可文件，重打包给新数字 | **已修** | `package.py` 新增 `EXTRA_FILES`，`collect`/`verify`/MANIFEST 头三处同步，缺文件即判打包失败。新包：**5005 文件 / 11 568 920 字节原始 / 8 702 888 字节 zip / sha256 `a976ab37a0b40cc1ceb6773527fead4e03c19c8fbd9b0f0d637d452b7cc8476b`**；包内已含 `LICENSE`（GPL-3.0 全文）、`THIRD_PARTY_NOTICES.md`、`Libs/LibCustomGlow-1.0/LICENSE`（MIT，原本就在）；`package.py --verify`、`check_toc`、`check_voice` 全通过；`gates.sh` 12 组 `总体 rc=0` 且重打同哈希 |
| 3 | 回滚文档哈希更新到实际包；补三端回滚方案与风险 | **已修** | §2.5 新增「包哈希沿革」：`64ed5cf5…`→`5d670ee4…`→`f780d779…888e24`（评审对象，因合规缺口作废）→`a976ab37…7cc8476b`（当前）；§3.3 新增三端回滚表（L1 删四个 flavor TOC 回落兜底 / L2 关开关 / L4 卸载 / "回滚到 4.9.0"不可行）并给出对外口径原文；§4 结论补一行 |
| 4 | 发布说明写清必须从 `ca6e745` 打包、tag 只在 bundle 内、门禁 #8 是跳过 | **已修** | 新增 [release-notes-5.0.0.md](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/docs/release/release-notes-5.0.0.md)：§2 构建纪律（含"禁止从 4.9.0 工作区打包"与哈希自检命令）、§3 tag/远端现状表、§4 门禁口径（明写 #8 未执行、四端实机零验证）、§6 分端回滚、§8 发布前清单 |
| 5 | `Executor.lua` BOM 与 `tools/__pycache__` 只记录、交开发/主线 | **已记录（按指示未改）** | 写入 `release-notes-5.0.0.md` §7 已知问题表 + 矩阵 §3 Vanilla/TBC 两格备注；本轮提交**未触碰** `Core/Executor.lua`，也**未删改** `tools/__pycache__/*.pyc`（提交时已把误入的 `.pyc` 从改动中剔除，`git diff --name-only ca6e745..HEAD` 仅 4 个文件） |

### 9.2 仍阻塞 / 未关闭

| 级别 | 项 | 状态 | 说明 |
| --- | --- | --- | --- |
| **P0** | 质检未签字、四端实机零验证 | **仍阻塞** | 与第一轮相同。没有任何实机证据可以替代，发布运维不能代签 |
| P2 | 门禁 #8（Node 静态 API）跳过 | **仍跳过** | 事实库 `docs/qa/api_factbase/api_facts.json` 不入库，本轮不伪造；已在发布说明里定性为"未执行" |
| P2 | 远端未推送、tag 仅在 bundle 内 | **仍未做** | 属发布动作且本机无远端凭据，需在质检签字后的发布流程里执行 |
| P2 | `Executor.lua` BOM / `__pycache__` 入库 | **已转交** | 按本轮指示不动业务文件，交由开发/主线清理 |
| 观察 | 包体积从 8.29 MB 升到 8.30 MB | 正常 | 红线 12 MB；音频仍 7.31/8 MB，余量 0.69 MB |

### 9.3 决定（2026-12-30 已拍板）

改白名单必然改包哈希，此前的分叉已由用户裁决：

- **保留 5005 文件的新包 `a976ab37…7cc8476b`**，作为唯一有效发布物；
- **5003 文件的 `f780d779…888e24` 作废**：不得分发、不得作为回滚源、不得再被任何文档或脚本引用；
- **`LICENSE` 必须在包内**，不接受"许可证放到分发页"的外置方案——合规风险不外置。
  因此 `tools/package.py` 的 `EXTRA_FILES` 白名单改动不可回退。

### 9.5 登记与主线交接

| 事项 | 落点 | 内容 |
| --- | --- | --- |
| 发布清单登记 | `docs/release/release-notes-5.0.0.md` **§9 发布登记** | 现行包（5005 / 11 568 920 / 8 702 888 / `a976ab37…7cc8476b`）、作废包三行、补丁登记、挂起原因与放行条件 |
| 主线合并说明 | `docs/release/mainline-merge-note-5.0.0.md` | **补丁路径**：`release-5.0.0/0001-release-5.0.0-readiness.patch`；**适用基线**：`ca6e745f8267f20dc52777cfa2fecdf6e4ace91c`（tree `7d1512e1…20434e`）；应用命令、冲突预期、合并后复验读数、tag 归属待决、两项待清理项 |
| 挂起状态 | 两份文档顶部 + 本报告 | **继续挂起**：不发布、不打 tag、不推远端，等 M6 质检签字 |

合并口径（供主线直接执行）：

```bash
git switch -c merge/5.0.0-readiness ca6e745f8267f20dc52777cfa2fecdf6e4ace91c
git am release-5.0.0/0001-release-5.0.0-readiness.patch
python3 tools/package.py --out /tmp/post-merge
# 期望 5005 文件 / 11 568 920 字节 / zip 8 702 888 字节 / sha256 a976ab37…7cc8476b
```

该流程已在干净克隆上实测：`git am` 无冲突，重打包哈希与登记值一致。

### 9.4 交付物

| 文件 | 说明 |
| --- | --- |
| [HuaGuDuo-5.0.0.zip](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/HuaGuDuo-5.0.0.zip) | 整改后安装包，5005 文件 / 8 702 888 字节 / `a976ab37…` |
| [HuaGuDuo-5.0.0.zip.sha256](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/HuaGuDuo-5.0.0.zip.sha256) | 包自身哈希 |
| [SHA256SUMS](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/HuaGuDuo-5.0.0-SHA256SUMS.txt) / [MD5SUMS](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/HuaGuDuo-5.0.0-MD5SUMS.txt) / [MANIFEST](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/HuaGuDuo-5.0.0-MANIFEST.txt) | 5005 行逐文件清单，`sha256sum -c` 可直接校验 |
| [整改补丁](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/0001-release-5.0.0-readiness.patch) | `git am` 可应用到 `ca6e745` |
| [矩阵](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/docs/release/compatibility-matrix.md) / [回滚演练](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/docs/release/m5-rollback-drill.md) / [发布说明（含 §9 发布登记）](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/docs/release/release-notes-5.0.0.md) / [主线合并说明](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/docs/release/mainline-merge-note-5.0.0.md) | 整改后文档的独立副本（便于直接阅读与转交） |

> `release-5.0.0/` 内的 `.zip` 被仓库 `.gitignore` 的 `*.zip` 规则排除，不会进版本库；
> 三份 `.txt` 清单与补丁是构建产物，未提交（补丁本身已在 `release/5.0.0-readiness` 分支的提交 `f86bbe9` 内）。

---

## 十、正式包定版复查（2026-12-30 第三轮）

### 10.1 正式包核对

| 核对项 | 声称 | 实测 | 结论 |
| --- | --- | --- | --- |
| 包路径 | `<工作区>/dist/HuaGuDuo-5.0.0.zip` | 本沙箱无该工作区；同源副本在交接目录 `huaguduo-hud-minimal-handoff/dist/`，且与其 `HuaGuDuo-5.0.0.zip.sha256` 一致 | 同一产物 |
| 文件数 | 5005 | 5005 | 一致 |
| zip 字节 | 8 717 112 | 8 717 112 | 一致 |
| SHA256 | `e417c5de…bf39509c` | **`e417c5de4681661c5354c27076b046a0fcdfbe0cf9700009fde3e170bf39509c`**（`sha256sum -c` OK） | 一致 |
| 解压原始字节 | — | 11 602 326 | — |
| 逐文件清单 | 5005 行 | `SHA256SUMS` 逐条 `-c` 全通过 | 通过 |
| 包内许可 | 必须有 | `LICENSE`、`THIRD_PARTY_NOTICES.md`、`Libs/LibCustomGlow-1.0/LICENSE` 均在 | 通过 |
| 五套 TOC | 5.0.0 | 5 个 TOC 全 `## Version: 5.0.0`，Interface `11509/20506/38002/50504`+兜底 | 通过 |
| 音频 | 4851 | 4851 个 mp3 | 通过 |
| **可复现性** | 由 `ff58b02` 产出 | 从 `ff58b02` 重打包，得到**同尺寸同 sha256** | **通过（包确由该提交产出）** |

### 10.2 代码与 tag（已按 refs-only bundle 复核，登记已更正）

前一轮用的是**定版前的旧 bundle**，据此写下的两处"不一致"已作废，现按新 refs bundle 登记：

| ref | 指向 | 核对方式 |
| --- | --- | --- |
| `refs/heads/main` | `ff58b02` | `git bundle list-heads` |
| `refs/heads/refactor/unified` | `ff58b02` | 同上，与 `main` 同点 |
| `refs/tags/v5.0.0` | annotated **`c857f2b`** ➜ `ff58b02` | `cat-file -t` = `tag`；`v5.0.0^{}` = `ff58b02` |
| 提交数 | 91 | `git rev-list --count ff58b02` |
| 可复现性 | 从该树重打包 = `e417c5de…bf39509c` | 与正式包逐字节同哈希 |

refs bundle：**13 261 522 字节**，SHA256 `5087518003c5b0f068423fb333684514058c19fd9d89591d4565d5b880e17732`，`git bundle verify` 通过。

| 前一轮记录 | 更正 |
| --- | --- |
| `origin/main = 56086c3`，"main 不等于 ff58b02" | `56086c3` 是**未推送的远端跟踪引用**，非本地 `main`；现 `main` = `ff58b02` |
| `v5.0.0 = 6e82ed4 → 51eba78`，"c857f2b 不存在" | `6e82ed4 → 51eba78` 是**定版前旧 tag**；定版后已重打为 `c857f2b` ➜ `ff58b02` |

**结论：tag 已指向正式包基线，包与 tag 可互证，发布前不需要补建或移动 tag；发布动作只剩推送三个 ref。**

### 10.3 补丁状态变更

| 补丁 | 基线 | 状态 |
| --- | --- | --- |
| `0001-release-5.0.0-readiness.patch` | `ca6e745`（旧） | **不再应用**：`package.py` 的合规白名单已被主线等价实现（`ROOT_COMPLIANCE`），矩阵读数主线已更新；留档追溯 |
| `0002-release-register-5.0.0.patch` | **`ff58b02`** | **现行**：补 `m5-rollback-drill.md` 的 §2.5 哈希沿革 + §3.3 三端回滚 + §4 结论行，新增发布说明与主线合并说明 |

`0002` 只改 `docs/`，实测应用后重打包**仍是 `e417c5de…`**（文档不进包）。

### 10.4 作废登记（累积）

| 包 | 文件数 | SHA256 | 原因 |
| --- | --- | --- | --- |
| 评审整改包（`ca6e745`+0001） | 5005 | `a976ab37…7cc8476b` | 基线过期（缺 M6 HUD 修复），被正式包取代 |
| 评审前包（`ca6e745`） | 5003 | `f780d779…888e24` | 缺包内许可 + 基线过期 |
| `41ce196` 重建 | 5003 | `5d670ee4…8117f4` | 历史读数 |
| M5 演练包 | — | `64ed5cf5…33ee30a` | 历史读数 |

**以上四个包：不再分发、不作回滚源、文档与脚本不得再引用其哈希。**

### 10.5 当前状态：HOLD

| 项 | 内容 |
| --- | --- |
| 放行条件 | ① **候选包复验 + 四端真机签字**（§10.8，`gates` rc=1 属意图内、未实机）；② **数据审计 P0/P1 修复 + 质检复验**（§10.7）。正式包 `e417c5de…` 不变、不替换 |
| 待办（本任务无凭据） | 推送三个 ref：`main`、`refactor/unified`、`v5.0.0`（tag 已就位，不需重打）；已记入 HANDOFF 发布台账，未尝试推送 |
| 禁止动作 | 发布、打/移动 tag、分发任一作废包 |
| 门禁 | 离线 12 组 `rc=0`；门禁 #8（Node 静态 API）仍是**跳过不是通过** |

### 10.6 交付物（已切换）

| 文件 | 说明 |
| --- | --- |
| [HuaGuDuo-5.0.0.zip](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/HuaGuDuo-5.0.0.zip) | **正式包**，5005 文件 / 8 717 112 字节 / `e417c5de…`，与 QA 签字件同包 |
| [zip.sha256](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/HuaGuDuo-5.0.0.zip.sha256) / [SHA256SUMS](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/HuaGuDuo-5.0.0-SHA256SUMS.txt) / [MD5SUMS](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/HuaGuDuo-5.0.0-MD5SUMS.txt) / [MANIFEST](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/HuaGuDuo-5.0.0-MANIFEST.txt) | 官方随包清单 |
| [0002-register 补丁](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/0002-release-register-5.0.0.patch) | 基线 `ff58b02`，现行 |
| [0001-readiness 补丁](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/0001-release-5.0.0-readiness.patch) | 基线 `ca6e745`，**已作废不再应用**，留档 |
| [发布说明/登记](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/docs/release/release-notes-5.0.0.md) · [主线合并说明](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/docs/release/mainline-merge-note-5.0.0.md) · [回滚演练](computer:///workspace/HuaGuDuo-43n3epau/release-5.0.0/docs/release/m5-rollback-drill.md) | 均基于 `ff58b02` |

### 10.7 数据审计：已在 5.0.0 全树确认，修复中（2026-12-30 复核）

复核结论：**P0/P1 在 5.0.0 全树复现，不是旧安装目录造成的误判**。修复任务在分支
`fix/data-audit-5.0.0`，修完跑全量门禁再交质检复验；在此之前一律记「确认·修复中」。

| # | 级别 | 端 | 确认结论 | 状态 |
| --- | --- | --- | --- | --- |
| A1 | **P0** | 熊猫人 | 邪焰 `77779` 应为 `77799`（全树复现） | 确认·修复中 |
| A2 | **P0** | 熊猫人 | 骷髅旗 `114203` 应为 `114206`（全树复现，`114206` 0 命中） | 确认·修复中 |
| A3 | **P1** | 经典旧世（**仅 Vanilla**） | **语义错误**：Era 中 `12472`=急速冷却、`11958`=寒冰屏障，该端没有冰冷血脉；**不是全端互换** | 确认·修复中 |
| A4 | 疑点 | 熊猫人 | `85730` / `113860` 归属，本轮未定性 | 疑点保留 |
| A5 | **记录项** | 泰坦 | `UnitBuff`/`UnitDebuff` 已经过 `APLEnv` 门控 | 记录，**不阻塞** |
| A6 | **P1** | 全端 | `CombatLogGetCurrentEventInfo` 直调 **18 处 / 15 文件** | 确认·修复中 |
| A7 | **P1** | 全端 | `GetTalentInfo` 直调 **4 处** | 确认·修复中 |
| A8 | 待定 | 全端 | **神圣牧师重放确定性 110/111**（新发现不稳定） | 确认·修复中 |

**审计证据（不写通过）**：离线 12 组 `rc=0`、逐拍 1998 条 `diff=0`、UI 冒烟 392/393；
重放 110/111 **不得**引用为"确定性通过"；事实库缺失 → 门禁 #8 **跳过**。

**三端实机前提更正**：三端现有安装是旧构建，**必须重装 5.0.0 后**才能作为实机验证对象——
否则测的是旧包，不能作为 5.0.0 的验收证据。

数据修复归开发（`fix/data-audit-5.0.0`）；发布运维不改 `APL_*.lua` 与业务代码。**HOLD 继续。**

### 10.8 候选包登记（候选包 ≠ 正式包，2026-12-30）

| 项 | 登记值 | 核对 |
| --- | --- | --- |
| 分支 | `integration/5.0.0-fixes` = `1b82616`（代码面等同 `2e5ed1b`），基于 `ff58b02` | `git bundle list-heads` 实测 |
| 包 | **5004 文件 / 8 724 140 字节 / `2ecba45132db9b70d918f039ab8fcb234cb51161216ad09df4be6bf7e77044f5`** | `sha256sum` + `unzip -Z1` 实测 |
| 与正式包差异 | **仅少 1 个文件**：`UI/HudModules.lua` 被移除，其余文件集逐条一致 | 两份清单 `diff` 实测 |
| 冻结文件 | 四个冻结文件用户已批准，RFC 已落档 | 用户确认 |
| A8 迁移 | 神牧 270/276 行 ID 变化已写迁移说明 | 用户确认 |
| 门禁 | `gates` **rc=1**，唯一 diff = Vanilla 冰法 11 拍 `12472→10181`（意图内） | **不是通过**，是"已知意图内失败" |
| 四端真机 | 未跑 | — |
| Node 静态 API | 仍**跳过** | 未执行 |

**登记口径**：候选包可以入账，但只能写作"候选（`gates` rc=1，diff 意图内，未实机）"。
**不得**写成"门禁通过"，也**不得**替换 §10.1 的正式包 `e417c5de…` ——对外公示仍是旧包。

HOLD 条件更新为：**候选包复验 + 四端真机签字**（并叠加数据审计修复与 QA 复验）；
是否用候选包替代正式包，需在替代时重新登记哈希并作废旧包。
