# APL 数据格式契约（apl_schema）

| 项目 | 内容 |
| --- | --- |
| 契约版本 | a1.1 |
| 状态 | 生效 |
| 适用版本 | HuaGuDuo 4.9.0+，Interface 38002 |
| Owner | 系统架构师（@architect） |
| 实现方 | 引擎工程师（@engine）、专精开发 |
| 消费方 | 专精开发、QA、数据采集（只读） |
| 最后更新 | 2026-12-29 |

## 0. 范围与文件形态

| 形态 | 路径 | 说明 |
| --- | --- | --- |
| 内置 APL | `APL/<titan|mop|tbc|vanilla>/APL_<Class><Spec>.lua` | 加载期注册到本 flavor 的池 `HuaGuDuo.APLPool[SET][CLASS][SPEC]`，由装载器挂到 `HuaGuDuo.APLs` |
| 导入 APL | `HuaGuDuoDB.importedAPLs[key]` | 文本/序列化体，经沙箱解码 |
| 运行时唯一形态 | `{ ActionList, Callback, key, ... }` | 引擎只消费该形态 |

- 内置 APL 为 Lua 文件，**文件头 2 行**固定为注释 + `setfenv(1, HuaGuDuo.APLEnv.<SET>)`，
  文件尾部写入 `HuaGuDuo.APLs`（环境里的 `HuaGuDuo` 是门面，写入落到本端池），
  见 [APL_FrostMage.lua](../APL/titan/APL_FrostMage.lua) 首尾。
- 文件头注入是**契约**：缺这一行的 APL 在缺旧全局的客户端（熊猫人）会在加载期报错；
  新增专精时复制同目录任一文件改内容即可，不要手写注册代码。
- 导入 APL 由 [APL_ImportDecode.lua](../APL/APL_ImportDecode.lua) 解码、[APL_Importer.lua](../APL/APL_Importer.lua) 沙箱执行，禁止直接访问真实 `_G`。
- 声明式节点（§2.3）是导入/导出中间格式，加载器负责编译为 `Callback` 或位置数组。

## 1. 顶层对象

```lua
HuaGuDuo.APL_FrostMage = {
  enabled = true,
  ActionList = ActionList,
  Callback = APLCallback_FrostMageRotation,
  Name = "冰霜法师",
  config = config,
  Specials = {},
  key = "MAGE:FROST",
  debug = function() return "冰霜法师" end,
}
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `key` | string | 是 | `CLASS:SPEC` 大写 token，必须与所在表键一致 |
| `Name` | string | 是 | 中文专精名，用于 UI 显示 |
| `enabled` | boolean | 是 | 是否参与装载 |
| `ActionList` | table | 是 | 技能节点数组，顺序即优先级 |
| `Callback` | function | 二选一 | 命令式求值，返回 spellID 或 0/nil |
| `Nodes` | table | 二选一 | 声明式节点，加载器编译为 Callback |
| `config` | table | 否 | 专精决策开关，供 UI 生成勾选项 |
| `Specials` | table | 否 | 特殊规则表（预留） |
| `debug` | function | 否 | 返回调试字符串 |
| `schemaVersion` | number | 否 | 缺省视为 `1` |
| `aplVersion` | string | 否 | 作者版本号，如 `"1.4.2"` |
| `gameVersion` | number | 否 | 目标 Interface，如 `38002` |
| `minAddonVersion` | string | 否 | 最低插件版本，低于则拒绝装载 |

## 2. 技能节点

### 2.1 位置数组（现行运行时格式）

```lua
{ 116, "spell", "寒冰箭", GetSpellTexture("寒冰箭") }
```

| 下标 | 字段 | 类型 | 说明 |
| --- | --- | --- | --- |
| 1 | `id` | number | 法术/物品 ID；宏行用负 ID 或虚拟 ID |
| 2 | `kind` | string | `spell` / `macro` / `item` |
| 3 | `name` | string | 技能名；宏行为宏体文本 |
| 4 | `icon` | string \| nil | 图标路径，缺失时按名称/ID 解析 |

### 2.2 命名表（v1 等价格式）

```lua
{
  id = 116,
  kind = "spell",
  name = "寒冰箭",
  icon = "Interface\\Icons\\Spell_Frost_FrostBolt02",
  condition = "targetHpPct > 20 and not hasBuff(57761)",
  tags = { "filler", "fof" },
  enabled = true,
}
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `id` | number | 是 | 见 §2.1 |
| `kind` | string | 否 | 缺省 `spell`；未知值整行拒绝 |
| `name` | string | 是 | 非空，长度 ≤ 64 |
| `icon` | string | 否 | 缺失时回退解析 |
| `condition` | string | 否 | §3 条件表达式；nil 表示恒真 |
| `tags` | table | 否 | 仅用于检索/审计，不参与求值 |
| `enabled` | boolean | 否 | 缺省 `true` |
| `note` | string | 否 | 备注，≤ 128 字符 |

### 2.3 节点约束

- 单专精 `ActionList` ≤ 64 行；条件表达式单条 ≤ 2 KB，编译后求值 ≤ 0.05 ms/节点。
- 平砍兜底 `6603` 必须是最后一行（`Engine.pickFallback` 依赖）。
- 重复 `id`：后出现的行被忽略并记 `APL_WARN_DUP_ID`；`tags` 不同也不豁免。
- 节点不得包含函数值以外的副作用代码。

## 3. 条件表达式

### 3.1 语法

- Lua 表达式子集：字面量、算术、比较、`and/or/not`、括号、字符串拼接。
- 禁止：赋值、循环、`goto`、函数定义、`require`、`loadstring`、`setfenv`、`io`、`os`、`ffi`。
- 禁止写全局、禁止调用非白名单函数。

### 3.2 白名单（只读）

| 类别 | 允许 |
| --- | --- |
| 引擎查询 | `Engine.getSpellCD`、`getBuff`、`getDebuff`、`targetHpPct`、`manaPct`、`powerRegen`、`getRange`、`isMoving`、`inEncounter`、`inBossFight`、`getHastePercent`、`getGearScore`、`isKnownSpell` |
| 本地包装 | `hasBuff(id)`、`hasDebuff(id)`、`buffRemain(id)`、`debuffRemain(id)`、`cd(id)`、`stacks(id)` |
| 常量 | `MAX_COMBO_POINTS`、`UnitPowerType` 返回值等只读常量 |

白名单外的标识符在编译期报 `APL_ERR_UNKNOWN_SYMBOL`，整份 APL 拒绝装载。

### 3.3 求值

- 结果按 Lua 真值判定；`true`/非 nil 非 false 即命中。
- 首个命中节点即推荐，后续不再求值（短路）。
- 求值抛错：跳过该节点，记 `APL_ERR_EVAL`，继续下一节点；累计错误 > 3 次则本拍回退 `pickFallback`。

## 4. 优先级

| 规则 | 说明 |
| --- | --- |
| 顺序即优先级 | 数组下标 1 最高，命中即停 |
| 插入方式 | 只能整行插入/删除，禁止运行时排序 |
| 同 ID | 见 §2.3，后者忽略 |
| 爆发/饰品行 | 允许插在循环前段，但必须有 `condition` 门控 |
| 兜底 | 最后一行必须是可恒真的填充技能或平砍 |
| 跨专精 | 不共享 ActionList，专精之间不得引用彼此节点 |

声明式模式下，`priority` 字段仅作导出提示；加载器按数组顺序落位，不读该字段排序。

## 5. 专精标识

- 格式：`CLASS:SPEC`，大写英文 token，如 `PALADIN:RETRIBUTION`、`DRUID:BALANCE`。
- 识别顺序（见 [APL_Loader.lua](../APL/APL_Loader.lua)）：
  1. 专精独占特征技能命中 → `specConfidence = spell`；
  2. 天赋页名称回退 → `specConfidence = talent`；
  3. 职业默认专精 → `specConfidence = default`。
- 文件命名：`APL/<flavor>/APL_<Class><Spec>.lua`，文件内 `key` 必须与注册位置一致，否则拒绝装载。
- 专精是否存在按客户端能力矩阵裁剪（`APL_Loader.SpecAvail`）：无 DK/武僧的端不注册对应专精，不报错。
- 导入 APL：`spec` 必填；未知 `CLASS:SPEC` 直接拒绝，不猜测。

## 6. 版本字段与向后兼容

| 字段 | 缺失时 | 处理 |
| --- | --- | --- |
| `schemaVersion` | 视为 `1` | 主版本不同 → 拒绝装载 |
| `aplVersion` | 视为 `"0"` | 仅展示，不参与判定 |
| `gameVersion` | 视为当前 Interface | 不匹配仅警告，不拒绝 |
| `minAddonVersion` | 不校验 | 低于当前版本 → 拒绝并提示升级 |
| 节点 `icon` | 无 | `GetSpellTexture(name)` → `GetSpellTexture(id)` → 默认问号 |
| 节点 `kind` | 无 | 视为 `spell` |
| 节点 `condition` | 无 | 恒真 |
| 未知节点字段 | — | 忽略并警告，不阻断 |
| 未知 `kind` | — | 整行拒绝，记 `APL_ERR_KIND` |
| 未知条件符号 | — | 整份拒绝，记 `APL_ERR_UNKNOWN_SYMBOL` |

ID 兼容：

- ≥ 1,000,000 的 ID 视为泰坦重编号，装载时经 `Engine.resolveID` 归一。
- 归一失败不阻断：保留原 ID，该节点求值恒 false，记 `APL_WARN_ID`。
- 同一技能多 rank：以 `resolveID` 结果去重。

破坏性变更：

- `schemaVersion` 主版本升级必须提供迁移器；无迁移器时旧 APL 只读展示、不可启用。
- 删除字段至少保留 2 个小版本并标记 deprecated。

## 7. 装载时序

```text
TOC 按序加载 APL/<flavor>/APL_<Spec>.lua（文件头 setfenv 到 HuaGuDuo.APLEnv.<SET>）
  → 文件尾部注册 HuaGuDuo.APL_<Spec> 与本端池 HuaGuDuo.APLPool[SET][CLASS][SPEC]
  → APL_Loader 按 Compat.Flavor 选池 + 能力矩阵裁剪, 挂到 HuaGuDuo.APLs
  → APL_Loader 校验 key/Name/Callback|Nodes/ActionList
  → 当前专精匹配 → HuaGuDuo.APL = 目标对象
  → Executor 非战斗注入 ActionList（安全池帧）
  → ACTIVE_TALENT_GROUP_CHANGED / PLAYER_LOGIN 重新选择
```

校验失败处理：

- 单体 APL 失败不影响其他专精；该专精回退职业默认或禁用推荐。
- 错误写 `HuaGuDuo.APLLoader._lastError` 并在设置页展示一行摘要。

## 8. 错误码

| code | 含义 |
| --- | --- |
| `APL_OK` | 装载成功 |
| `APL_ERR_SHAPE` | 顶层不是表或缺必填字段 |
| `APL_ERR_KEY` | key 与注册位置不一致 |
| `APL_ERR_KIND` | 未知节点 kind |
| `APL_ERR_DUP_ID` | 重复节点 ID（warning） |
| `APL_ERR_COND_SYNTAX` | 条件表达式语法错误 |
| `APL_ERR_UNKNOWN_SYMBOL` | 条件引用白名单外符号 |
| `APL_ERR_EVAL` | 求值抛错 |
| `APL_ERR_VERSION` | 版本不兼容 |
| `APL_WARN_ID` | ID 归一失败（warning） |

## 9. 红线

1. 四专精冻结：`APL_FrostMage.lua`、`APL_BalanceDruid.lua`、`APL_RetPaladin.lua`、`APL_BMHunter.lua` 的 ActionList 与 Callback 不得改动，只能经 RFC 双签。
2. 禁区注释：APL 不得写受保护帧、不得调用释放层函数。
3. 性能预算：单专精节点 ≤ 64，条件求值 ≤ 0.05 ms/节点，无视图遍历。
4. 只推荐不代打：APL 只返回技能 ID，不得调用施法 API。

## 10. 变更记录

| 版本 | 日期 | 变更 | 作者 |
| --- | --- | --- | --- |
| a1.0 | 2026-12-07 | 首版，冻结节点、条件白名单、版本与兼容规则 | 系统架构师 |
| a1.1 | 2026-12-29 | M3：内置 APL 归入 `APL/<flavor>/`、文件头强制 `setfenv` 到 `APLEnv`、注册改为按 flavor 分池、装载器按能力矩阵裁剪 | 开发工程师 |
