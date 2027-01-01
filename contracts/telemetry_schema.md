# 真机采集事件字段契约（telemetry_schema）

| 项目 | 内容 |
| --- | --- |
| 契约版本 | t1.2 |
| 状态 | 生效 |
| 适用版本 | HuaGuDuo 4.9.0+，Interface 38002 |
| Owner | 系统架构师（@architect） |
| 实现方 | 数据采集工程师（@telemetry） |
| 消费方 | 数据分析师（@analyst）、QA、引擎/UI 工程师（只读） |
| 最后更新 | 2027-01-02 |

## 0. 目标与边界

- 目标：在真实客户端闭环采集「推荐 → 点击 → 施放」链路，支撑 CPS、失败归因、推荐命中率分析。
- 边界：只采集本插件自身行为；不采集聊天、队友、公会、坐标、账号标识。
- 存储：仅本地 SavedVariables，无自动上传、无网络请求。
- 现状映射：仓库尚无 `telemetry/` 目录。采集实现暂落在 `HuaGuDuoDB` 采集段与 [UI/UI.lua](../UI/UI.lua) 既有调试采集（`/hgd env`、`HuaGuDuoDB.envReport`）。新建 `telemetry/` 目录需 RFC。

## 1. 事件类型

| event | 触发点 | 说明 |
| --- | --- | --- |
| `session_start` | 登录 / reload | 会话元信息 |
| `recommend_shown` | 推荐快照变化 | 当前推荐与来源 |
| `click` | 玩家点击安全按钮 | 点击尝试，先记账后判定 |
| `cast_success` | CLEU `SPELL_CAST_SUCCESS` | 与最近 click 配对 |
| `cast_fail` | 点击后超时无成功 | 失败归因 |
| `invalid_click` | 载荷为空/不可施放/未显示 | 无效点击 |
| `apl_error` | APL 回调或条件表达式抛错 | 决策层异常 |
| `session_end` | 登出 / reload 前 | 汇总计数 |

## 2. 字段表

### 2.1 公共字段（所有事件）

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `schemaVersion` | number | 是 | 事件 schema 版本，当前 `1` |
| `event` | string | 是 | §1 枚举 |
| `ts` | number | 是 | UTC 毫秒时间戳 |
| `t` | number | 是 | 会话内 `GetTime()`，用于帧级对齐 |
| `sessionId` | string | 是 | 每次登录随机 12 位十六进制 |
| `charKey` | string | 是 | 角色标识的加盐哈希，前 12 位 |
| `addonVersion` | string | 是 | 如 `4.9.0` |
| `interfaceVersion` | number | 是 | 如 `38002` |
| `spec` | string | 是 | `CLASS:SPEC`，如 `MAGE:FROST` |
| `specConfidence` | string | 否 | `spell`（特征技能命中）/ `talent`（天赋页回退）/ `default` |
| `gearScoreBucket` | number | 否 | 装备分桶（每 25 分一档） |

### 2.2 推荐 / 点击字段

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `spellId` | number | 是 | 归一后的法术 ID；宏为负 ID |
| `spellName` | string | 否 | 技能名，宏行取首个 `/cast` |
| `rowIndex` | number | 否 | 在 ActionList 中的优先级位置 |
| `source` | string | 否 | `apl` / `fallback` / `burst` / `manual` |
| `targetExists` | boolean | 是 | 是否有目标 |
| `targetClass` | string | 否 | `boss` / `elite` / `npc` / `player` / `none` |
| `targetHpBucket` | number | 否 | 目标血量百分比分桶（0/10/…/100） |
| `distanceBucket` | number | 否 | `0`=近战、`1`=10 码、`2`=28 码、`3`=30 码、`9`=超距 |
| `gcdRemainMs` | number | 否 | 点击时 GCD 剩余毫秒 |
| `castable` | boolean | 否 | 引擎 `canUse` 结果 |
| `cps1s` | number | 否 | 最近 1 秒点击次数（两位小数） |
| `cps5s` | number | 否 | 最近 5 秒点击次数（两位小数） |
| `latencyMs` | number | 否 | 点击到 CLEU 成功的毫秒差 |

### 2.3 结果字段

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `result` | string | 是 | `success` / `fail` / `invalid` |
| `reasonCode` | number | 是 | §4 错误码，成功为 `0` |
| `reasonText` | string | 否 | 本地化简述，不参与统计 |
| `matchedSpellId` | number | 否 | CLEU 实际成功技能，用于识别「显示 A 放 B」 |

### 2.4 战斗上下文

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `inCombat` | boolean | 是 | 是否战斗中 |
| `inEncounter` | boolean | 是 | 是否首领战 |
| `encounterId` | number | 否 | `ENCOUNTER_START` 的 encounterID |
| `hudActive` | boolean | 否 | HUD 是否可见 |
| `hudModulesOff` | string | 否 | 关闭的模块 id，逗号分隔，最多 8 个 |

## 3. 结果判定（强制口径）

| 结果 | 判定 |
| --- | --- |
| `success` | 点击后 500ms 内收到 `SPELL_CAST_SUCCESS`，且技能与载荷匹配或属于同一宏 |
| `fail` | 点击后 500ms 无成功，且技能 CD/资源未变化 |
| `invalid` | 点击时无载荷、载荷未显示、`canUse == false`、或受保护调用被拒 |

补充规则：

- 100ms 内的连点合并为一次 `click`，`cps1s/5s` 仍按物理按下次数统计。
- 引导/读条技能以 `SPELL_CAST_START` 起算，但结果仍以 `SUCCESS` 为准；中断记 `fail` + `reasonCode 90`。
- 平砍（6603）不计入 CPS 分母，但可记 `source=manual`。

## 4. 错误码

| code | 含义 | 归因方 |
| --- | --- | --- |
| 0 | 成功 | — |
| 10 | 无目标 | 引擎/玩家 |
| 20 | 技能未学习 / 等级不匹配 | APL |
| 30 | 冷却中 | 引擎 |
| 40 | 超出距离 | 引擎 |
| 50 | 受保护调用被拒 | 释放层（禁区） |
| 60 | 载荷为空 / 未显示 | UI/Executor |
| 70 | 资源不足 | APL/引擎 |
| 80 | APL 回调或条件表达式报错 | APL |
| 90 | 读条/引导被打断 | 玩家/环境 |
| 99 | 未知 | 待定 |

## 5. 脱敏规则

1. **角色标识**：安装时生成 16 字节随机盐存 `HuaGuDuoDB.telemetry.salt`；`charKey = hash(salt .. unitGUID)` 取前 12 位十六进制。禁止存原始 GUID、姓名、服务器。
2. **目标标识**：不采集目标 GUID；只保留 `targetClass` 与分桶。
3. **位置**：不采集坐标、朝向、地图坐标。
4. **社交**：不采集聊天、公会、队友、好友、频道。
5. **配置**：只采集 `hudModulesOff` 这类枚举；不采集完整存档、键位、宏文本。
6. **导出**：导出前再次过滤，字符串字段长度上限 64，非白名单字段丢弃。

### 5.1 反馈文本包（`HGD-FB`）的脱敏口径

`Core/Feedback.lua` 产出的反馈文本**不使用** `charKey`，走"零标识"口径，比本节更严：

1. 只写 token `player`/`target`，不写姓名、服务器、公会、队友、频道、坐标、GUID。
2. 录制开始时取一次 `UnitName("player")`/`UnitName("target")`/`GetRealmName()`，**仅用于剔除**：
   文本里出现的字面值在序列化时替换为 `<me>`/`<target>`/`<realm>`，原始值不入缓冲。
3. 服务器名按**形态对齐**剔除：`UnitName` 第二返回值、`GetRealmName()`、`GetNormalizedRealmName()`
   的原始值与去空格值都进剔除集（长串优先），覆盖"客户端给 `Area52`、导入方案名写 `Area 52`"的错配。
4. 头部 `specname=` 取自 `HuaGuDuo.APL.Name`，同样过上述剔除后截断 60 字符；空值写 `-`。

## 6. 本地存储与导出

```text
HuaGuDuoDB.telemetry = {
  schemaVersion = 1,
  salt = "<32 hex>",
  sessionSeq = 12,
  events = { <event>, ... },      -- 环形缓冲，最多 2000 条
  dropped = 0,                    -- 溢出丢弃计数
}
HuaGuDuoDB.telemetryExport = "<NDJSON 字符串>"  -- 仅在用户显式导出时写入
```

- 环形缓冲：超过 2000 条覆盖最旧事件并 `dropped + 1`。
- 落盘：脱战且距上次落盘 ≥ 5s；战斗中只进内存队列，禁止写盘。
- 导出：`/hgd telemetry export` 生成 NDJSON 到 `HuaGuDuoDB.telemetryExport`，沿用 `envReport` 的「退出游戏后取文件」方式。
- 清理：`/hgd telemetry clear` 清空 `events` 与 `dropped`，保留 `salt`。
- 性能：序列化单次 ≤ 2ms；事件对象复用池，避免每点击建表。

### 6.1 反馈文本包导出（`HuaGuDuoDB.feedbackExport`）

| 项 | 口径 |
| --- | --- |
| 格式 | 首行 `HGD-FB v=1` 头 + 单行一条 `k=v` 事件 + 末行 `X` 汇总（字段见 `Core/Feedback.lua` 头注释与 DESIGN §2） |
| 预算 | 全文 ≤ **48000** 字符（120 s 真实强度实测 32943）；超预算时整行丢头、只保留**最近**窗口 |
| 窗口标记 | 头部 `truncated=0/1` + `kept_from=<窗口起点秒>`（未截断为 `0.0`）；`X` 行同口径 `truncated=` |
| 分段 | 按 **4000** 字符在 `\n` 边界切段，拼回等于原文（预览"上一段/下一段"不丢内容）；48000 字符按行边界实际切出 13 段 |
| 截断方式 | **只按整行**丢头：整行放不下就丢该行，再补 `X` 汇总；任何情况下不出现半行/半个字段（不得用字节 `sub`） |
| 计数源 | 头部 `n`/`drop` 与预览面板、`/hgd fb status` 同源（`result.n`/`result.drop`），面板与文本头必须相等 |
| 内部字段 | `result/status` 额外暴露 `keptFrom`（窗口起点秒）与 `keptSecs`（= `dur - keptFrom`，**1 位小数**），供面板提示"仅保留最近 X 秒" |
| 落盘 | 常规零写盘；仅当预览窗不可用时写 `HuaGuDuoDB.feedbackExport`（单一字符串，头部 `clip=file`），沿用本契约 §6 的"退出游戏后取文件"口径 |
| 清理 | `/hgd fb clear` 清空内存结果与 `db.feedbackExport` |

## 7. 调用时序

```text
点击安全按钮
  → 采集 click(candidate, cps, gcdRemain, castable)
  → 释放链路
      ├─ 成功: CLEU → cast_success(matchedSpellId, latencyMs, result=success)
      ├─ 失败: 500ms 定时器 → cast_fail(reasonCode)
      └─ 未载荷: invalid_click(reasonCode=60)
  → 脱战 5s 批量写 HuaGuDuoDB.telemetry.events
  → 用户导出 → telemetryExport(NDJSON)
```

## 8. 版本与兼容

- `schemaVersion` 主版本变化表示字段语义不兼容；旧事件不迁移，直接丢弃并记 `dropped`。
- 新增字段只增不改，消费方必须容忍缺失字段。
- 事件名枚举只增；废弃事件保留一个版本并标记 `deprecated`。
- 一次发布周期内不得同时存在两个 `schemaVersion` 写入器。

## 9. 隐私与合规声明

- 数据仅存于玩家本机，插件不发起任何上传。
- 玩家可随时 `/hgd telemetry clear` 删除全部采集数据。
- 采集默认开启「本地记录」，但导出必须由玩家显式命令触发。
- 若未来引入上传，必须单独 RFC，并提供默认关闭的显式授权开关。

## 10. 变更记录

| 版本 | 日期 | 变更 | 作者 |
| --- | --- | --- | --- |
| t1.0 | 2026-12-07 | 首版，冻结事件、字段、结果判定与脱敏口径 | 系统架构师 |
| t1.1 | 2027-01-02 | 增补 §5.1「反馈文本包（HGD-FB）零标识脱敏」与 §6.1「反馈文本包导出」：预算 48000 字符、尾部窗口 `truncated`/`kept_from`、4000 字符分段、服务器名原始+去空格双形态剔除 | 开发工程师 |
| t1.2 | 2027-01-02 | §6.1 补登记 `keptFrom`/`keptSecs`（1 位小数）内部字段、"只按整行截断"约束、`n`/`drop` 单一计数源、48000 满文本按行边界切 13 段 | 开发工程师 |
