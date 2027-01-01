--[[
tools/core_ticks.lua  核心层离线逐拍对拍（M2 验证门之一）

用途: 在没有游戏的机器上, 用同一套桩 API 把 Engine.lua / AuraQuery.lua 跑同一串"节拍",
      逐拍打印同一组查询结果; 统一版(refactor/unified)与 M0 基线(tag m0-baseline-main)
      在泰坦桩下逐拍 diff 必须为 0, 用来证明 M2 的 Compat 桥接没有改变任何业务读数。

为什么需要它: compat_smoke 只测兼容层本身; 桥接改的是调用点, 必须比对"改前/改后"的业务输出,
      单纯语法检查与冒烟覆盖不到"语义等价"。

用法:
  # 泰坦桩逐拍对拍(基线 vs 统一)
  HGD_BASE=/tmp/hgd-baseline ENGINE_IMPL=baseline COMPAT_PROFILE=titan \
    python3 /tmp/lua54.py --run tools/core_ticks.lua > /tmp/ticks-base.txt
  ENGINE_IMPL=unified COMPAT_PROFILE=titan \
    python3 /tmp/lua54.py --run tools/core_ticks.lua > /tmp/ticks-new.txt
  diff -u /tmp/ticks-base.txt /tmp/ticks-new.txt

  # 另三档只做"能加载 + 每拍无错误"冒烟(基线在这三档本就依赖旧全局, 无法加载)
  ENGINE_IMPL=unified COMPAT_PROFILE=mop python3 /tmp/lua54.py --run tools/core_ticks.lua

判定: 输出里出现 "ERR:" 即失败(退出码 1); 泰坦对拍看 diff 是否为空。

HGD_BASE 指向基线两个文件的目录(Engine.lua / AuraQuery.lua), 缺省用仓库根。
仅用 Lua 5.1 语法子集, 便于 5.1/5.4 任意解释器跑。
]]

local profile = os.getenv("COMPAT_PROFILE") or "titan"
local impl = os.getenv("ENGINE_IMPL") or "unified"
local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\]core_ticks%.lua$") or "."
local baseDir = os.getenv("HGD_BASE") or here

-- ---------------------------------------------------------------- 桩数据
-- 法术表: cast=读条毫秒(0=瞬发), known=该ID本身是否已学(重编号场景另由别名表桥接)
local SPELL = {
	[133] = { name = "火球术", icon = "Interface\\Icons\\Spell_Fire_FlameBolt", cast = 3500, known = true },
	[116] = { name = "寒冰箭", icon = "Interface\\Icons\\Spell_Frost_FrostBolt02", cast = 2500, known = true },
	[6603] = { name = "攻击", icon = "Interface\\Icons\\Ability_Melee01", cast = 0, known = true },
	[49001] = { name = "毒蛇钉刺", icon = "Interface\\Icons\\Ability_Hunter_Quickshot", cast = 0, known = false },
	[56832] = { name = "毒蛇钉刺", icon = "Interface\\Icons\\Ability_Hunter_Quickshot", cast = 0, known = true },
	[48463] = { name = "月火术", icon = "Interface\\Icons\\Spell_Nature_StarFall", cast = 0, known = false },
	[8921] = { name = "月火术", icon = "Interface\\Icons\\Spell_Nature_StarFall", cast = 0, known = true },
	[20599] = { name = "奥术洪流", icon = "Interface\\Icons\\Spell_Magic_LesserInvisibilty", cast = 0, known = true },
	[20594] = { name = "石像形态", icon = "Interface\\Icons\\Spell_Shadow_GatherShadows", cast = 0, known = false },
}

-- 光环: exp 用"相对当前时刻的剩余秒"描述, 装载时换算成绝对时间
local AURA_DEF = {
	buffs = {
		{ name = "奥术智慧", icon = "Interface\\Icons\\Spell_Holy_MagicalSentry", count = 1, dtype = nil, remain = 1800, src = "player", sid = 1459 },
		{ name = "Seal of Vengeance", icon = "Interface\\Icons\\Spell_Holy_SealOfVengeance", count = 1, dtype = nil, remain = 0, src = "player", sid = 31801 },
		{ name = "月火术", icon = "Interface\\Icons\\Spell_Nature_StarFall", count = 1, dtype = "Magic", remain = 12, src = "player", sid = 8921 },
	},
	debuffs = {
		{ name = "深冬之寒", icon = "Interface\\Icons\\Spell_Frost_ChillingBlast", count = 5, dtype = "Magic", remain = 15, src = "player", sid = 12579 },
		{ name = "毒蛇钉刺", icon = "Interface\\Icons\\Ability_Hunter_Quickshot", count = 1, dtype = "Poison", remain = 10, src = "player", sid = 56832 },
	},
}

-- 可变状态(每拍由 tick 表改写)
local S = {
	now = 1000,
	cd = {},          -- [id] = { start, duration, enabled }
	casting = nil,    -- nil | { name, id, startMS, endMS }
	channel = nil,
	auras = { buffs = {}, debuffs = {} },
	power = 300,
	hp = 100,
	hpMax = 100,
	nameplates = 0,
	known = {},
}

local function auraEntries(kind)
	local out = {}
	for i, e in ipairs(AURA_DEF[kind]) do
		local c = {}
		for k, v in pairs(e) do c[k] = v end
		c.exp = S.now + e.remain
		out[i] = c
	end
	return out
end

-- ---------------------------------------------------------------- 桩 API
local noop = function() end
local function newFrame()
	local f = {}
	setmetatable(f, { __index = function() return noop end })
	return f
end

local function flatInfo(q)
	local s = SPELL[tonumber(q) or 0]
	if not s then return nil end
	return s.name, s.icon, s.cast, 0, 30, tonumber(q)
end
local function rankInfo(q)
	local s = SPELL[tonumber(q) or 0]
	if not s then return nil end
	return s.name, "Rank 3", s.icon, s.cast, 0, 30, tonumber(q)
end
local function flatAura(list, unit, i)
	local e = list[tonumber(i) or 0]
	if not e then return nil end
	return e.name, e.icon, e.count, e.dtype, e.remain, e.exp, e.src, false, false, e.sid
end
local function rankAura(list, unit, i)
	local e = list[tonumber(i) or 0]
	if not e then return nil end
	return e.name, "Rank 3", e.icon, e.count, e.dtype, e.remain, e.exp, e.src, false, false, e.sid
end

local function baseEnv()
	GetTime = function() return S.now end
	UnitExists = function(u)
		if u == "pet" then return false end
		if u and u:match("^nameplate") then
			return tonumber(u:match("%d+")) <= S.nameplates
		end
		return true
	end
	UnitCanAttack = function() return true end
	UnitIsDead = function() return false end
	UnitGUID = function(u) return "GUID-" .. tostring(u) end
	UnitIsUnit = function(a, b) return a == b end
	UnitHealth = function() return S.hp end
	UnitHealthMax = function() return S.hpMax end
	UnitPower = function() return S.power end
	UnitPowerMax = function() return 1000 end
	UnitClass = function() return "Mage", "MAGE" end
	UnitClassBase = function() return "MAGE" end
	UnitAffectingCombat = function() return true end
	GetHaste = function() return 0 end
	GetCritChance = function() return 20 end
	GetSpellBonusDamage = function() return 2000 end
	GetSpellPower = function() return 2000 end
	GetAttackPower = function() return 3000 end
	GetRangedAttackPower = function() return 2000 end
	GetCVar = function(k)
		if k == "SpellQueueWindow" then return "400" end
		return "0"
	end
	InCombatLockdown = function() return false end
	IsEncounterInProgress = function() return false end
	GetNumGroupMembers = function() return 0 end
	IsInRaid = function() return false end
	GetNumSubgroupMembers = function() return 0 end
	CreateFrame = function() return newFrame() end
	UIParent = newFrame()
	wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
	strlen = string.len
	bit = { band = function(a, b) return 0 end, bor = function(a, b) return 0 end }
	GetInventoryItemID = function() return nil end
	GetInventoryItemCooldown = function() return 0, 0, 1 end
	GetItemSpell = function() return nil end
	GetItemCooldown = function() return 0, 0, 1 end
	GetItemCount = function() return 0 end
	GetItemInfo = function() return nil end
	GetSpellTexture = function() return "Interface\\Icons\\Spell_Frost_FrostBolt02" end
	GetSpellCooldown = function(q)
		local c = S.cd[tonumber(q) or q]
		if not c then return 0, 0, 1 end
		return c[1], c[2], c[3]
	end
	IsSpellKnown = function(id) return SPELL[tonumber(id) or 0] and SPELL[tonumber(id)].known or false end
	IsPlayerSpell = function(id) return IsSpellKnown(id) end
	IsUsableSpell = function(id) return tonumber(id) ~= 133, false end
	IsSpellInRange = function(spell)
		local id = tonumber(spell)
		if id == 116 then return 1 end
		if id == 133 then return 0 end
		return nil
	end
	GetSpellPowerCost = function(id)
		if tonumber(id) == 133 then return { { type = 0, cost = 100 } } end
		if tonumber(id) == 116 then return { { type = 0, cost = 50 } } end
		return {}
	end
	GetSpellCharges = function() return nil end
	GetNumTalentTabs = function() return 1 end
	GetTalentTabInfo = function(tab) return 100 + tab, "冰霜", "desc", "icon", 56 end
	GetActiveTalentGroup = function() return 1 end
	GetNumTalentGroups = function() return 1 end
	-- 法术书: 用于名称桥(49001 未学 → 56832 已学)
	GetNumSpellTabs = function() return 1 end
	GetSpellTabInfo = function() return "冰霜", "icon", 0, 2 end
	GetSpellBookItemName = function(slot)
		if slot == 1 then return "毒蛇钉刺", "Rank 1", 56832 end
		if slot == 2 then return "寒冰箭", "Rank 1", 116 end
		return nil
	end
	GetSpellBookItemInfo = function() return nil end
	BOOKTYPE_SPELL = "spell"
end

-- 各端差异(与 compat_smoke 的档位定义保持一致)
local PROFILES = {}
function PROFILES.titan()
	baseEnv()
	GetBuildInfo = function() return "3.80.2", "38002", "Nov 2025", 38002 end
	WOW_PROJECT_ID = 11
	--[泰坦(巫妖王怀旧 3.8.0.2)的 GetSpellInfo 仍带 rank 位: 名/rank/图标/读条/近/远/spellID;
	-- 基线 Engine.getCastTime 取第 4 位即读条, 桩必须与真实布局一致, 否则对拍结论无意义]
	GetSpellInfo = rankInfo
	UnitBuff = function(u, i) return flatAura(S.auras.buffs, u, i) end
	UnitDebuff = function(u, i) return flatAura(S.auras.debuffs, u, i) end
	UnitAura = function(u, i, filter)
		local l = (type(filter) == "string" and filter:find("HARMFUL", 1, true)) and S.auras.debuffs or S.auras.buffs
		return flatAura(l, u, i)
	end
	UnitCastingInfo = function()
		if not S.casting then return nil end
		return S.casting.name, "", "Interface\\Icons\\x", S.casting.startMS, S.casting.endMS, false, "cast-1", false, S.casting.id
	end
	UnitChannelInfo = function()
		if not S.channel then return nil end
		return S.channel.name, "", "Interface\\Icons\\x", S.channel.startMS, S.channel.endMS, false, false, S.channel.id, false
	end
	CheckInteractDistance = function(u, dist)
		if u == "target" then
			-- 目标 11 码: 档 3(9.9) 不过, 档 2(11.1) 过
			return dist == 2
		end
		return S.nameplates >= (tonumber(u:match("%d+")) or 0)
	end
	C_Spell = {
		GetSpellInfo = function(q)
			local s = SPELL[tonumber(q) or 0]
			if not s then return nil end
			return { name = s.name, iconID = s.icon, castTime = s.cast, minRange = 0, maxRange = 30, spellID = tonumber(q) }
		end,
		GetSpellCooldown = function(q)
			if type(q) ~= "number" then return nil end
			local c = S.cd[q]
			if not c then return { startTime = 0, duration = 0, isEnabled = 1 } end
			return { startTime = c[1], duration = c[2], isEnabled = c[3] }
		end,
		GetSpellTexture = function() return 136071 end,
	}
	CombatLogGetCurrentEventInfo = function() return "SPELL_DAMAGE" end
end

function PROFILES.mop()
	baseEnv()
	GetBuildInfo = function() return "5.5.4", "50504", "Mar 2025", 50504 end
	WOW_PROJECT_ID = 19
	GetSpellInfo = nil
	IsSpellKnown = nil
	IsPlayerSpell = nil
	GetSpellCooldown = nil
	C_UnitAuras = {
		GetAuraDataByIndex = function(u, i, filter)
			local l = (type(filter) == "string" and filter:find("HARMFUL", 1, true)) and S.auras.debuffs or S.auras.buffs
			local e = l[tonumber(i) or 0]
			if not e then return nil end
			return {
				name = e.name, icon = e.icon, applications = e.count, dispelName = e.dtype,
				duration = e.remain, expirationTime = e.exp, sourceUnit = e.src,
				isStealable = false, nameplateShowPersonal = false, spellId = e.sid,
			}
		end,
	}
	AuraUtil = {
		UnpackAuraData = function(a)
			return a.name, a.icon, a.applications, a.dispelName, a.duration, a.expirationTime,
				a.sourceUnit, a.isStealable, a.nameplateShowPersonal, a.spellId
		end,
	}
	C_Spell = {
		GetSpellInfo = function(q)
			local s = SPELL[tonumber(q) or 0]
			if not s then return nil end
			return { name = s.name, iconID = s.icon, castTime = s.cast, minRange = 0, maxRange = 30, spellID = tonumber(q) }
		end,
		GetSpellCooldown = function(q)
			if type(q) ~= "number" then return nil end
			local c = S.cd[q]
			if not c then return { startTime = 0, duration = 0, isEnabled = 1 } end
			return { startTime = c[1], duration = c[2], isEnabled = c[3] }
		end,
		GetSpellTexture = function() return 136071 end,
	}
	C_SpellBook = { IsSpellKnown = function(id) return SPELL[tonumber(id) or 0] and SPELL[tonumber(id)].known or false end }
	CheckInteractDistance = function(u, dist)
		if u == "target" then return dist == 2 end
		return S.nameplates >= (tonumber(u:match("%d+")) or 0)
	end
	UnitCastingInfo = function()
		if not S.casting then return nil end
		return S.casting.name, "", "Interface\\Icons\\x", S.casting.startMS, S.casting.endMS, false, "cast-1", false, S.casting.id
	end
	UnitChannelInfo = function()
		if not S.channel then return nil end
		return S.channel.name, "", "Interface\\Icons\\x", S.channel.startMS, S.channel.endMS, false, false, S.channel.id, false
	end
	CombatLogGetCurrentEventInfo = function() return "SWING_DAMAGE" end
end

function PROFILES.tbc()
	baseEnv()
	GetBuildInfo = function() return "2.5.6", "20506", "Jan 2026", 20506 end
	WOW_PROJECT_ID = 5
	GetSpellInfo = rankInfo
	UnitBuff = function(u, i) return rankAura(S.auras.buffs, u, i) end
	UnitDebuff = function(u, i) return rankAura(S.auras.debuffs, u, i) end
	UnitCastingInfo = function()
		if not S.casting then return nil end
		return S.casting.name, "", "Interface\\Icons\\x", S.casting.startMS, S.casting.endMS, false, "cast-1", false, S.casting.id
	end
	UnitChannelInfo = function()
		if not S.channel then return nil end
		return S.channel.name, "", "Interface\\Icons\\x", S.channel.startMS, S.channel.endMS, false, false, S.channel.id, false
	end
	CheckInteractDistance = function(u, dist)
		if u == "target" then return dist == 2 end
		return S.nameplates >= (tonumber(u:match("%d+")) or 0)
	end
	C_Spell = nil
	C_UnitAuras = nil
	CombatLogGetCurrentEventInfo = nil
end

function PROFILES.vanilla()
	baseEnv()
	GetBuildInfo = function() return "1.15.9", "11509", "Dec 2025", 11509 end
	WOW_PROJECT_ID = 2
	GetSpellInfo = flatInfo
	UnitBuff = function(u, i) return flatAura(S.auras.buffs, u, i) end
	UnitDebuff = function(u, i) return flatAura(S.auras.debuffs, u, i) end
	UnitCastingInfo = nil
	UnitChannelInfo = nil
	CheckInteractDistance = nil
	IsSpellInRange = nil
	IsUsableSpell = nil
	GetSpellPowerCost = nil
	GetInventoryItemCooldown = nil
	GetNumTalentTabs = nil
	GetTalentTabInfo = nil
	C_Spell = nil
	C_UnitAuras = nil
	CombatLogGetCurrentEventInfo = nil
end

if not PROFILES[profile] then
	print("未知档位: " .. tostring(profile))
	os.exit(2)
end
PROFILES[profile]()

-- ---------------------------------------------------------------- 装载被测文件
local function loadFile(p)
	local chunk, err = loadfile(p)
	if not chunk then
		print("加载失败 " .. p .. ": " .. tostring(err))
		os.exit(2)
	end
	chunk()
end

local root = here
if impl == "unified" then
	--[2026-12-29 M4 目录归位: 统一版核心层在 Core/; 基线(HGD_BASE)仍是 m0 的根目录平铺布局]
	loadFile(root .. "/Core/Compat.lua")
	loadFile(root .. "/Core/Engine.lua")
	loadFile(root .. "/Core/AuraQuery.lua")
else
	loadFile(baseDir .. "/Engine.lua")
	loadFile(baseDir .. "/AuraQuery.lua")
end

local Engine = HuaGuDuo and HuaGuDuo.Engine
if type(Engine) ~= "table" then
	print("Engine 未导出")
	os.exit(2)
end

-- ---------------------------------------------------------------- 节拍
S.auras.buffs = auraEntries("buffs")
S.auras.debuffs = auraEntries("debuffs")
Engine.rebuildAliasIndex()

local APL_STUB = {
	ActionList = {
		{ 133, "spell" }, { 116, "spell" }, { 49001, "spell" }, { 6603, "spell" },
		{ -13, "item", 13 }, { 8000001, "macro", "/cast 寒冰箭" },
	},
}

-- 每拍: 改状态 → beginFrame → 采同样一组读数。数值格式化固定小数位, 便于逐字节 diff。
local TICKS = {
	function()
		S.cd = {}
		S.casting, S.channel = nil, nil
		S.nameplates = 0
		S.power, S.hp = 300, 100
	end,
	function()
		S.cd = { [116] = { S.now - 1, 6, 1 }, [61304] = { 0, 0, 1 } }
		S.casting = { name = "火球术", id = 133, startMS = 0, endMS = 3500 }
		S.power = 80
		S.hp = 82
	end,
	function()
		S.cd = { [116] = { S.now - 0.5, 6, 1 }, [133] = { S.now - 2, 2.5, 1 } }
		S.casting = nil
		S.channel = { name = "奥术飞弹", id = 5143, startMS = 0, endMS = 4000 }
		S.power = 120
		S.hp = 55
	end,
	function()
		S.cd = { [133] = { S.now + 1000, 0, 0 } }   -- disabled + 极端 start 值
		S.channel = nil
		S.nameplates = 3
		S.power = 1000
		S.hp = 31
	end,
	function()
		S.cd = { [116] = { S.now - 100, 1, 1 }, [61304] = { S.now - 0.2, 0.8, 1 } }
		S.nameplates = 1
		S.hp = 100
	end,
	function()
		S.auras.buffs = {}
		S.auras.debuffs = {}
		S.hp = 5
	end,
}

local function fmt(v)
	if v == nil then return "nil" end
	if type(v) == "boolean" then return v and "T" or "F" end
	if type(v) == "number" then return string.format("%.4f", v) end
	return tostring(v)
end

local failures = 0
local function line(tag, ...)
	local n = select("#", ...)
	local parts = {}
	for i = 1, n do parts[i] = fmt((select(i, ...))) end
	return tag .. "=" .. table.concat(parts, ",")
end

--[impl 只写 stderr: 对拍要求两端 stdout 逐字节一致, 输出里不能带实现名]
io.stderr:write(string.format("# profile=%s impl=%s\n", profile, impl))
print(string.format("# profile=%s ticks=%d", profile, #TICKS))
for ti = 1, #TICKS do
	S.now = 1000 + ti * 0.25
	TICKS[ti]()
	Engine.beginFrame()
	local out = {}
	local function add(tag, fn, ...)
		local ok, a, b, c = pcall(fn, ...)
		if not ok then
			failures = failures + 1
			out[#out + 1] = tag .. "=ERR"
			print("ERR: tick=" .. ti .. " " .. tag .. " " .. tostring(a))
		else
			out[#out + 1] = line(tag, a, b, c)
		end
	end
	add("cd116", Engine.getSpellCD, 116)
	add("cd133", Engine.getSpellCD, 133)
	add("cd6603", Engine.getSpellCD, 6603)
	add("cdUnknown", Engine.getSpellCD, 424242)
	add("hgdCD", HGD_getSpellCD, 61304)
	add("cdOf", HGD_cdOf, 116, 0.4)
	add("cdOfName", HGD_cdOfName, "寒冰箭", 0.4)
	add("castTime", Engine.getCastTime, 133)
	add("instant6603", HGD_isInstantCast, 6603)
	add("instant133", HGD_isInstantCast, 133)
	add("instant49001", HGD_isInstantCast, 49001)
	add("buff1459", Engine.getBuff, "player", 1459)
	add("buff48463", Engine.getBuff, "player", 48463)
	add("buffPlayer", Engine.getBuff, "player", 1459, "PLAYER")
	add("debuff12579", Engine.getDebuff, "target", 12579)
	add("debuff49001", Engine.getDebuff, "target", 49001)
	add("hgdBuff", HGD_getBuff, "player", 1459)
	add("hgdUnitBuff", HGD_GetUnitBuff, "player", 1459)
	add("hgdUnitDebuff", HGD_GetUnitDebuff, "target", 12579)
	add("hasSeal", Engine.hasSeal, "player")
	add("dispellable", Engine.hasDispellableDebuff, "target", { "Magic" })
	add("canUse133", Engine.canUse, 133, APL_STUB)
	add("canUse49001", Engine.canUse, 49001, APL_STUB)
	add("canUseItem", Engine.canUse, -13, APL_STUB)
	add("isUsable133", Engine.isUsable, 133)
	add("isUsable116", Engine.isUsable, 116)
	add("afford133", HGD_canAfford, 133)
	add("afford116", HGD_canAfford, 116)
	add("afford49001", HGD_canAfford, 49001)
	add("range", Engine.getRange, "target")
	add("aoe10", Engine.getAOECount, 10)
	add("aoe30", Engine.getAOECount, 30)
	add("resolve49001", Engine.resolveID, 49001)
	add("known56832", Engine.isKnownSpell, 56832)
	add("racial", Engine.getRacialBurstPart)
	add("sqw", Engine.getSpellQueueWindow)
	add("ttd", Engine.getTargetDeadTime)
	add("gcd", Engine.getGCD)
	print(string.format("t%d|%s", ti, table.concat(out, "|")))
end

if failures > 0 then
	print(string.format("结果: %d 处调用报错", failures))
	os.exit(1)
end
print("结果: 全部节拍无报错")
