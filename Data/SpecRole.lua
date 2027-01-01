--[[
Data/SpecRole.lua  专精职责声明表（Adaptive HUD P1）

定位（IMPLEMENTATION-BRIEF.md「P1」/ 方案 §3.2）：
  HUD 的四职责布局需要"这个专精是什么职责、有什么资源、要追踪哪些光环"这三件事。
  这些事实**不在 APL 里**（contracts/apl_schema.md 的顶层字段没有 role/resource/aura），
  也不允许从职业名或形态反推（设计 §2 明确"职责分类应由专精配置声明"）。
  因此这里放一张**纯数据**声明表，以 CLASS:SPEC 为键，只被 UI/HudLayout.lua 读取。

边界：
  - 纯数据 + 一个解析函数；不建 Frame、不注册事件、不读游戏状态、不调用任何客户端命名空间接口；
  - 不改 APL 文件/装载器/导入链路，不参与推荐与施法（四端逐拍 diff 因此恒为 0）；
  - 资源只写"能直接读到的量"，拿不到就声明为空字符串以外的保守值，不做推断；
  - trackedAuras 只登记"已确认要展示"的光环：P1 全部为空表；P2 起只补"仓库里已有可靠依据"的
    条目(依据 = Data/BurstPolicy.lua 的 SELF_PROC, 按专精声明的自身关键触发 Buff),
    没有依据的一律留空表(空表 = 不展示), 不填猜测（方案 §4.3/§4.4、设计 §7.4）。
  - 版本差异只落在 resource 表的 flavor 键上（TITAN/MOP/TBC/VANILLA 由 Core/Compat 识别），
    本文件不写任何客户端探测标识（层级纪律检查会扫这些标识，注释里也不留样例）。

对外（HuaGuDuo.SpecRole）：
  byKey["CLASS:SPEC"] = { role, resource, trackedAuras, confidence }
      role       healer / tank / ranged / melee
      resource   { default = "<默认端资源>", MOP = "<熊猫人覆盖>", ... }（按 flavor 取值）
      trackedAuras  数组，空表 = 不展示
      confidence    declared（声明表显式声明）/ inferred / unavailable（保留位）
  resolve(key) -> role, source, entry     解析优先级：玩家覆盖 > 声明表 > nil
  resourceFor(key, flavor) -> string      按端取资源名，缺端回落 default
  isRole(v) / get(key) / keys() / count()
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.SpecRole then return HuaGuDuo.SpecRole end

local SpecRole = {}
HuaGuDuo.SpecRole = SpecRole

SpecRole.ROLES = { healer = true, tank = true, ranged = true, melee = true }
SpecRole.ROLE_ORDER = { "healer", "tank", "ranged", "melee" }
SpecRole.CONFIDENCE = { declared = true, inferred = true, unavailable = true }
--[四端 APL 池规模（冻结口径）：熊猫人 34 为超集，泰坦 30 / TBC 27 / 经典旧世 20 均为其子集。
-- 本表 34 键必须覆盖四端并集，缺一个就会让某个专精悄悄落到通用布局（ui_smoke §16.1 断言）]
SpecRole.POOL_SIZE = { TITAN = 30, MOP = 34, TBC = 27, VANILLA = 20 }
SpecRole.DECLARED = "declared"
SpecRole.SOURCE_OVERRIDE = "override"
SpecRole.SOURCE_DECLARED = "declared"
SpecRole.SOURCE_NONE = "nil"

--[资源表按端覆盖: default 是所有端一致的资源, 其它键只在对应端生效。
-- 表内容只读, 共享同一张资源表不写存档、不参与序列化]
local function res(default, byFlavor)
	local t = { default = default }
	if type(byFlavor) == "table" then
		for k, v in pairs(byFlavor) do t[k] = v end
	end
	return t
end

local MANA = res("mana")
local RAGE = res("rage")
local ENERGY = res("energy")
local RUNIC = res("runicPower")
--[猎人: 泰坦/TBC/经典旧世是法力, 熊猫人改集中值(端差异必须落到声明表, 否则资源条恒空)]
local HUNTER_RES = res("mana", { MOP = "focus" })
--[圣骑士: 熊猫人起三系都有圣能(法力仍在), 前一版只有法力]
local PALADIN_RES = res("mana", { MOP = "mana+holyPower" })
--[术士: 熊猫人起另有灵魂碎片; 碎片数按专精/天赋变化, 这里只声明"存在", 不推断数值]
local WARLOCK_RES = res("mana", { MOP = "mana+soulShards" })
--[武僧: 真气是三系共用的次级资源, 与主资源一起声明]
local MONK_TANK_RES = res("energy+chi")
local MONK_HEAL_RES = res("mana+chi")
--[德鲁伊野性: 猫形态能量 / 熊形态怒气同一个 token(DRUID:FERAL), 默认按 melee 声明能量;
-- 熊德请用 db.hudRoleOverride 显式覆盖为 tank —— 本文件与 HUD 都不做形态自动判定]
local FERAL_RES = res("energy")

--[构建条目: trackedAuras 缺省为空表(未确认即不展示), confidence 固定 declared(本表即声明)]
local function entry(role, resource, trackedAuras)
	return {
		role = role,
		resource = resource or MANA,
		trackedAuras = trackedAuras or {},
		confidence = SpecRole.DECLARED,
	}
end

--[2027-01-02 P2 trackedAuras: 只登记仓库里已有可靠依据的条目, 没有依据就留空(空表 = 不展示)。
-- 依据来源唯一且可核对: Data/BurstPolicy.lua 的 SELF_PROC —— 仓库自己按专精声明的
-- "自身关键触发 Buff(短时 Proc, 触发即进入爆发窗口)", 属已有事实, 不是本文件新猜的结论。
-- 规则:
--   1) 只允许出现 SELF_PROC 里同专精已有的名字与层数门槛(ui_smoke §18.10b 逐条反查, 编造即红);
--   2) SELF_PROC 未登记的专精一律空表(未声明 → 扫描都不做, 更不显示);
--   3) 只用于 HUD 展示与 S2 "要不要突出光环行", 不参与推荐/施法判定。]
local TRACKED = {
	["MAGE:FIRE"] = { { name = "法术连击", minCount = 1 } },
	["MAGE:FROST"] = { { name = "寒冰指", minCount = 1 } },
	["MAGE:ARCANE"] = { { name = "飞弹速射", minCount = 1 } },
	["WARRIOR:ARMS"] = { { name = "猝死", minCount = 1 } },
	["WARRIOR:FURY"] = { { name = "血涌", minCount = 1 } },
	["DEATHKNIGHT:FROST"] = { { name = "杀戮机器", minCount = 1 } },
	["HUNTER:BEASTMASTERY"] = { { name = "荷枪实弹", minCount = 1 } },
	["HUNTER:MARKSMANSHIP"] = { { name = "荷枪实弹", minCount = 1 } },
	["HUNTER:SURVIVAL"] = { { name = "荷枪实弹", minCount = 1 } },
	["SHAMAN:ENHANCEMENT"] = { { name = "漩涡武器", minCount = 4 } },
	["WARLOCK:AFFLICTION"] = { { name = "夜幕", minCount = 1 } },
	["WARLOCK:DEMONOLOGY"] = { { name = "熔火之心", minCount = 1 } },
	["WARLOCK:DESTRUCTION"] = { { name = "反冲", minCount = 1 } },
	["PALADIN:RETRIBUTION"] = { { name = "战争艺术", minCount = 1 } },
	["DRUID:BALANCE"] = { { name = "月蚀", minCount = 1 } },
	["DRUID:FERAL"] = { { name = "清晰预兆", minCount = 1 } },
}

-- ============================================================
-- 34 键声明表（四端并集，顺序按职业字母序，便于人工核对）
-- ============================================================
local byKey = {}
SpecRole.byKey = byKey

-- 死亡骑士
byKey["DEATHKNIGHT:BLOOD"] = entry("tank", RUNIC)
byKey["DEATHKNIGHT:FROST"] = entry("melee", RUNIC)
byKey["DEATHKNIGHT:UNHOLY"] = entry("melee", RUNIC)
-- 德鲁伊
byKey["DRUID:BALANCE"] = entry("ranged", MANA)
byKey["DRUID:FERAL"] = entry("melee", FERAL_RES)
byKey["DRUID:GUARDIAN"] = entry("tank", RAGE)          -- 仅熊猫人
byKey["DRUID:RESTORATION"] = entry("healer", MANA)
-- 猎人
byKey["HUNTER:BEASTMASTERY"] = entry("ranged", HUNTER_RES)
byKey["HUNTER:MARKSMANSHIP"] = entry("ranged", HUNTER_RES)
byKey["HUNTER:SURVIVAL"] = entry("ranged", HUNTER_RES)
-- 法师
byKey["MAGE:ARCANE"] = entry("ranged", MANA)
byKey["MAGE:FIRE"] = entry("ranged", MANA)
byKey["MAGE:FROST"] = entry("ranged", MANA)
-- 武僧（仅熊猫人）
byKey["MONK:BREWMASTER"] = entry("tank", MONK_TANK_RES)
byKey["MONK:MISTWEAVER"] = entry("healer", MONK_HEAL_RES)
byKey["MONK:WINDWALKER"] = entry("melee", res("energy+chi"))
-- 圣骑士
byKey["PALADIN:HOLY"] = entry("healer", PALADIN_RES)
byKey["PALADIN:PROTECTION"] = entry("tank", PALADIN_RES)
byKey["PALADIN:RETRIBUTION"] = entry("melee", PALADIN_RES)
-- 牧师
byKey["PRIEST:DISCIPLINE"] = entry("healer", MANA)
byKey["PRIEST:HOLY"] = entry("healer", MANA)
byKey["PRIEST:SHADOW"] = entry("ranged", MANA)
-- 盗贼（连击点由 UI 既有渲染负责，这里只声明能量）
byKey["ROGUE:ASSASSINATION"] = entry("melee", ENERGY)
byKey["ROGUE:COMBAT"] = entry("melee", ENERGY)
byKey["ROGUE:SUBTLETY"] = entry("melee", ENERGY)
-- 萨满
byKey["SHAMAN:ELEMENTAL"] = entry("ranged", MANA)
byKey["SHAMAN:ENHANCEMENT"] = entry("melee", MANA)
byKey["SHAMAN:RESTORATION"] = entry("healer", MANA)
-- 术士
byKey["WARLOCK:AFFLICTION"] = entry("ranged", WARLOCK_RES)
byKey["WARLOCK:DEMONOLOGY"] = entry("ranged", WARLOCK_RES)
byKey["WARLOCK:DESTRUCTION"] = entry("ranged", WARLOCK_RES)
-- 战士
byKey["WARRIOR:ARMS"] = entry("melee", RAGE)
byKey["WARRIOR:FURY"] = entry("melee", RAGE)
byKey["WARRIOR:PROTECTION"] = entry("tank", RAGE)

--[把 TRACKED 合并进声明表(只在有依据的专精上写非空表, 其余保持空表 = 不展示)]
for key, list in pairs(TRACKED) do
	if byKey[key] then byKey[key].trackedAuras = list end
end

-- ============================================================
-- 读取口（只读，不写存档）
-- ============================================================
function SpecRole.isRole(v)
	return type(v) == "string" and SpecRole.ROLES[v] == true
end

function SpecRole.get(key)
	if type(key) ~= "string" then return nil end
	return byKey[key]
end

--[P2: 取该专精声明的追踪光环; 未声明/非法键返回 nil(调用方据此"不扫描也不显示").
-- 返回的是声明表本体(只读), 不复制、不写存档]
function SpecRole.trackedFor(key)
	local e = byKey[key]
	if type(e) ~= "table" then return nil end
	local list = e.trackedAuras
	if type(list) ~= "table" or #list == 0 then return nil end
	return list
end

--[审计口: 有非空 trackedAuras 的专精键集(冒烟据此逐条反查仓库依据)]
function SpecRole.trackedKeys()
	local out = {}
	for k, e in pairs(byKey) do
		if type(e) == "table" and type(e.trackedAuras) == "table" and #e.trackedAuras > 0 then
			out[#out + 1] = k
		end
	end
	table.sort(out)
	return out
end

--[当前端名: 与 Core/Compat 的口径一致(TITAN/MOP/TBC/VANILLA), 认不出就是 nil(不猜)]
function SpecRole.flavor()
	local C = HuaGuDuo.Compat
	return (C and C.Flavor) or nil
end

--[按端取资源名: 端键缺省回落 default; 键不存在返回 nil(不编造资源)]
function SpecRole.resourceFor(key, flavor)
	local e = byKey[key]
	if type(e) ~= "table" then return nil end
	local r = e.resource
	if type(r) ~= "table" then return nil end
	local f = flavor
	if f == nil then f = SpecRole.flavor() end
	local v = (f ~= nil) and r[f] or nil
	if type(v) ~= "string" or v == "" then v = r.default end
	if type(v) ~= "string" or v == "" then return nil end
	return v
end

--[职责解析（唯一入口）: 玩家覆盖 > 声明表 > nil(通用布局)。
-- 覆盖值非法(拼错/未知职责)一律当没写, 回落声明表 —— 不因为一个错字把布局变成通用。
-- 返回 role, source(override/declared/nil), entry; 不报错、不写存档]
function SpecRole.resolve(key)
	if type(key) ~= "string" or key == "" then return nil, SpecRole.SOURCE_NONE, nil end
	local d = _G.HuaGuDuoDB
	local ov = nil
	if type(d) == "table" and type(d.hudRoleOverride) == "table" then
		ov = d.hudRoleOverride[key]
	end
	if SpecRole.isRole(ov) then
		return ov, SpecRole.SOURCE_OVERRIDE, byKey[key]
	end
	local e = byKey[key]
	if type(e) == "table" and SpecRole.isRole(e.role) then
		return e.role, SpecRole.SOURCE_DECLARED, e
	end
	return nil, SpecRole.SOURCE_NONE, nil
end

function SpecRole.keys()
	local out = {}
	for k in pairs(byKey) do out[#out + 1] = k end
	table.sort(out)
	return out
end

function SpecRole.count()
	local n = 0
	for _ in pairs(byKey) do n = n + 1 end
	return n
end

return SpecRole
