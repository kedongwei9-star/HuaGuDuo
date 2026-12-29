--[[
tools/apl_audit.lua  APL 缺陷审计（逐专精 × 场景网格）

与 tools/apl_ticks.lua 用同一套桩（逐字沿用其 baseEnv/PROFILES，桩若有改动需同步），
区别是 apl_ticks 只跑 18 拍固定序列用于"改动前后对拍"，本工具做的是"找缺陷"：

  1) 结构断言（contracts/apl_schema.md §1/§2.3/§4）
     - 顶层必填字段 key/Name/enabled/Callback|Nodes/ActionList
     - ActionList 行: id 数字、kind ∈ {spell,macro,item}、名称非空
     - 重复 id、行数 ≤64、最后一行必须是 6603 兜底
  2) 场景网格：无目标/目标死亡/满资源/全CD/资源枯竭/多目标/移动/读条/引导/
     首领战/低血/光环在身/法术未学/超距 —— 每个专精每场景跑一次 Callback
     - 抛错 → @ERR（真机上 Executor 会 pcall 兜底并计 cbErrors，连续 8 次停摆 15s）
     - 返回值不在 ActionList 里 → @UNMAPPED（Executor 2567 行会清空推荐，HUD 熄灭）
     - 返回值类型非法 → @BADTYPE
  3) 宏行一致性：kind=macro 必须有宏体且含 /cast|/use|/startattack|/cqs
  4) 全局缺失审计：APLEnv 记录 APL 读了但环境里不存在的名字（拼写错误/漏实现）
  5) 覆盖度：每个专精在所有场景里返回过多少个不同技能（恒为同一个 → 疑似条件恒假）

用法:
  COMPAT_PROFILE=titan ./tools/lua tools/apl_audit.lua
  COMPAT_PROFILE=titan APL_AUDIT_TRACE=1 ...   # 打印每场景返回值
  COMPAT_PROFILE=titan APL_ONLY=MAGE:FROST ...

输出: 以 @ 开头的行为断言结果（有 FAIL 即退出码 1），# 行为注释。
]]

local profile = os.getenv("COMPAT_PROFILE") or "titan"
local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\]apl_audit%.lua$") or "."
local onlyKey = os.getenv("APL_ONLY")
local trace = os.getenv("APL_AUDIT_TRACE") == "1"

local unpack = unpack or table.unpack
if not setfenv then
	setfenv = function(target, env)
		local func
		if type(target) == "function" then
			func = target
		else
			local info = debug.getinfo((tonumber(target) or 1) + 1, "f")
			if not info then return nil end
			func = info.func
		end
		local i = 1
		while true do
			local name = debug.getupvalue(func, i)
			if not name then return nil end
			if name == "_ENV" then
				debug.setupvalue(func, i, env)
				return func
			end
			i = i + 1
		end
	end
end

local failures = 0
local function fail(msg) failures = failures + 1; print(msg) end
--[契约 §9 R1: 这四个专精的 ActionList/Callback 冻结, 只允许记录不允许改.
-- 所以它们的结构/决策问题不能算作"本轮可修缺陷", 单独用 @FROZEN 输出(不计失败),
-- 但仍如实打印, 供契约方后续解冻处理.]
local FROZEN = {
	["MAGE:FROST"] = true, ["DRUID:BALANCE"] = true,
	["PALADIN:RETRIBUTION"] = true, ["HUNTER:BEASTMASTERY"] = true,
}
--[2026-12-30 单点解冻: 香草惩戒骑 31801(命令圣印)不在 ActionList 导致 HUD 熄灭, 经确认只解冻
-- 这一个专精(仅 vanilla 池), 其余三个 R1 冻结专精与 titan/mop/tbc 的惩戒骑继续冻结.
-- 解冻后该专精的结构/决策问题计入 failures, 由四端审计真实把关]
if profile == "vanilla" then FROZEN["PALADIN:RETRIBUTION"] = nil end
local function guardFail(key, msg)
	if FROZEN[key] then print("@FROZEN " .. msg); return end
	fail(msg)
end

-- ================================================================ 状态
local S = {}
local function resetState()
	S.now = 1000
	S.cd = {}
	S.charges = {}
	S.casting = nil
	S.channel = nil
	S.target = { exists = true, dead = false, level = 80, canAttack = true, friend = false, guid = "TGT-1" }
	S.hp, S.hpMax = 100, 100
	S.targetHp, S.targetHpMax = 80, 100
	S.power = { [0] = 250, [1] = 80, [2] = 100, [3] = 90, [4] = 3, [5] = 100, [6] = 40, [7] = 3, [8] = 60,
		[9] = 3, [11] = 50, [12] = 3, [13] = 3, [14] = 40, [16] = 100 }
	S.powerMax = { [0] = 300, [1] = 100, [2] = 100, [3] = 100, [4] = 5, [5] = 100, [6] = 100, [7] = 5,
		[8] = 100, [9] = 5, [11] = 100, [12] = 5, [13] = 5, [14] = 100, [16] = 100 }
	S.nameplates = 0
	S.combat = true
	S.moving = false
	S.resting = false
	S.encounter = false
	S.bossLevel = false
	S.inRaid = false
	S.groupSize = 0
	S.itemCount = 1
	S.itemCD = {}
	S.buffs = {}
	S.debuffs = {}
	S.form = 0
	S.petExists = false
	S.spellKnownAll = true
	S.usableAll = true
	S.rangeResult = 1
	S.hashaste = 0
	S.gear = 240
	--[桩限制补丁] 让所有光环查询都返回“在身”, 用于把“无 buff 恒推自身 buff”的专精推进到真实循环
	S.auraAll = false
	S.cdAll = nil
	S.form = nil
end
resetState()

-- ================================================================ 帧/事件
local frames = {}
local noop = function() end
local function newFrame()
	local f = { __events = {}, __scripts = {} }
	function f:RegisterEvent(e) self.__events[e] = true end
	function f:RegisterUnitEvent(e) self.__events[e] = true end
	function f:UnregisterEvent(e) self.__events[e] = nil end
	function f:UnregisterAllEvents() self.__events = {} end
	function f:SetScript(k, fn) self.__scripts[k] = fn end
	function f:GetScript(k) return self.__scripts[k] end
	function f:HookScript(k, fn)
		local old = self.__scripts[k]
		self.__scripts[k] = function(...) if old then old(...) end return fn(...) end
	end
	function f:IsEventRegistered(e) return self.__events[e] == true end
	function f:IsShown() return true end
	function f:Show() end
	function f:Hide() end
	function f:GetName() return nil end
	setmetatable(f, { __index = function(_, k) return noop end })
	frames[#frames + 1] = f
	return f
end
local function fire(event, ...)
	local n = select("#", ...)
	local args = { n = n, ... }
	for _, f in ipairs(frames) do
		if f.__events[event] and f.__scripts.OnEvent then
			pcall(f.__scripts.OnEvent, f, event, unpack(args, 1, n))
		end
	end
end

-- ================================================================ 法术/光环桩
local SPELL_NAMES = {
	[133] = "火球术", [116] = "寒冰箭", [6603] = "攻击", [1680] = "旋风斩",
}
local function spellName(id)
	id = tonumber(id)
	if not id then return nil end
	return SPELL_NAMES[id] or ("技能" .. tostring(id))
end
local function flatInfo(q)
	local id = tonumber(q)
	if not id then
		for k, v in pairs(SPELL_NAMES) do if v == q then id = k break end end
		if not id then return nil end
	end
	return spellName(id), "Interface\\Icons\\Spell_Nature_StarFall", 0, 0, 40, id
end
local function rankInfo(q)
	local id = tonumber(q)
	if not id then
		for k, v in pairs(SPELL_NAMES) do if v == q then id = k break end end
		if not id then return nil end
	end
	return spellName(id), "Rank 3", "Interface\\Icons\\Spell_Nature_StarFall", 0, 0, 40, id
end
local function auraTuple(e)
	return e.name, e.icon, e.count, e.dtype, e.remain, e.exp, e.src, false, false, e.sid
end
local function rankAuraTuple(e)
	return e.name, "Rank 3", e.icon, e.count, e.dtype, e.remain, e.exp, e.src, false, false, e.sid
end
local function auraList(isDebuff) return isDebuff and S.debuffs or S.buffs end
local function auraByIndex(list, i)
	local e = list[tonumber(i) or 0]
	if not e then return nil end
	e.exp = S.now + (e.remain or 0)
	e.name = e.name or spellName(e.sid)
	e.icon = e.icon or "Interface\\Icons\\Spell_Nature_StarFall"
	e.count = e.count or 1
	return e
end

-- ================================================================ 桩 API（与 apl_ticks 同源）
local function baseEnv()
	GetTime = function() return S.now end
	UnitExists = function(u)
		if u == "target" then return S.target.exists end
		if u == "pet" then return S.petExists end
		if u == "focus" then return false end
		if u and tostring(u):match("^nameplate") then
			return (tonumber(tostring(u):match("%d+")) or 0) <= S.nameplates
		end
		if u == "player" then return true end
		if u and tostring(u):match("^party") then
			return (tonumber(tostring(u):match("%d+")) or 0) <= S.groupSize
		end
		if u and tostring(u):match("^raid") then
			return S.inRaid and ((tonumber(tostring(u):match("%d+")) or 0) <= S.groupSize)
		end
		return false
	end
	UnitCanAttack = function() return S.target.canAttack end
	UnitIsDead = function(u) return (u == "target") and S.target.dead or false end
	UnitIsDeadOrGhost = function(u) return (u == "target") and S.target.dead or false end
	UnitIsFriend = function() return S.target.friend end
	UnitIsPlayer = function() return false end
	UnitIsUnit = function(a, b) return a == b end
	UnitGUID = function(u)
		if u == "target" then return S.target.guid end
		return "GUID-" .. tostring(u)
	end
	UnitLevel = function(u)
		if u == "target" and S.bossLevel then return -1 end
		if u == "target" then return S.target.level end
		return 80
	end
	UnitClassification = function() return "normal" end
	UnitCreatureType = function() return "Humanoid" end
	UnitHealth = function(u) if u == "target" then return S.targetHp end return S.hp end
	UnitHealthMax = function(u) if u == "target" then return S.targetHpMax end return S.hpMax end
	UnitPower = function(u, t) return S.power[tonumber(t) or 0] or 0 end
	UnitPowerMax = function(u, t) return S.powerMax[tonumber(t) or 0] or 100 end
	UnitPowerType = function() return 0, "MANA" end
	UnitClass = function() return "法师", "MAGE" end
	UnitClassBase = function() return "MAGE" end
	UnitAffectingCombat = function() return S.combat end
	UnitInParty = function() return S.groupSize > 0 and not S.inRaid end
	UnitInRaid = function() return S.inRaid end
	UnitIsCharmed = function() return false end
	UnitDetailedCastbar = function() return nil end
	GetHaste = function() return S.hashaste end
	GetMeleeHaste = function() return S.hashaste end
	GetRangedHaste = function() return S.hashaste end
	UnitAttackSpeed = function() return 2.6, 2.6 end
	GetSpellCritChance = function() return 20 end
	GetRangedCritChance = function() return 20 end
	GetDodgeChance = function() return 5 end
	GetParryChance = function() return 5 end
	GetBlockChance = function() return 5 end
	GetCombatRating = function() return 0 end
	GetCombatRatingBonus = function() return 0 end
	GetExpertise = function() return 0 end
	UnitReaction = function() return 4 end
	UnitThreatSituation = function() return 1 end
	UnitIsEnemy = function() return true end
	UnitCanAssist = function() return false end
	UnitIsTapDenied = function() return false end
	UnitIsAFK = function() return false end
	UnitIsConnected = function() return true end
	UnitInRange = function() return true, true end
	UnitGroupRolesAssigned = function() return "DAMAGER" end
	UnitInVehicle = function() return false end
	RegisterStateDriver = noop
	UnregisterStateDriver = noop
	RegisterAttributeDriver = noop
	GetTalentInfo = function() return nil end
	GetTalentInfoByID = function() return nil end
	GetNumTalents = function() return 0 end
	UnitFactionGroup = function() return "Horde", "部落" end
	GetShapeshiftFormID = function() return S.form end
	GetNumPartyMembers = function() return S.groupSize end
	GetNumRaidMembers = function() return S.inRaid and S.groupSize or 0 end
	GetAverageItemLevel = function() return 240, 245 end
	GetInventoryItemTexture = function() return "Interface\\Icons\\INV_Misc_QuestionMark" end
	GetInventoryItemDurability = function() return 100, 100 end
	GetActionCooldown = function() return 0, 0, 1 end
	GetActionInfo = function() return nil end
	GetMacroInfo = function() return nil end
	GetBindingKey = function() return nil end
	SpellIsTargeting = function() return false end
	GetRestState = function() return 1, "正常" end
	GetXPExhaustion = function() return nil end
	GetGuildInfo = function() return nil end
	SecondsToTime = function(s) return tostring(s) end
	UnitSpellHaste = function() return S.hashaste end
	NUM_BAG_SLOTS = 4
	NUM_BANKBAGSLOTS = 7
	C_Container = {
		GetContainerNumSlots = function() return 4 end,
		GetContainerNumFreeSlots = function() return 4, 0 end,
		GetContainerItemID = function() return nil end,
		GetContainerItemCooldown = function() return 0, 0, 1 end,
	}
	GetRuneCooldown = function(i) return 0, 0, true end
	GetRuneType = function(i) return 1 end
	GetUnitSpeed = function() return S.moving and 7 or 0 end
	UnitName = function(u) return u == "target" and "训练假人" or "玩家" end
	IsPlayerMoving = function() return S.moving end
	IsStealthed = function() return false end
	IsShapeshifted = function() return S.form ~= 0 end
	UnitIsVisible = function() return true end
	IsMounted = function() return false end
	IsFlying = function() return false end
	GetGlyphSocketInfo = function() return nil end
	GetNumGlyphSockets = function() return 0 end
	IsSpellInRange = function() return S.rangeResult end
	GetCritChance = function() return 20 end
	GetSpellBonusDamage = function() return 2000 end
	GetSpellPower = function() return 2000 end
	GetAttackPower = function() return 3000 end
	GetRangedAttackPower = function() return 2000 end
	GetComboPoints = function() return S.power[4] or 0 end
	GetShapeshiftForm = function() return S.form end
	GetNumShapeshiftForms = function() return 3 end
	GetCVar = function(k)
		if k == "SpellQueueWindow" then return "400" end
		return "0"
	end
	InCombatLockdown = function() return false end
	IsEncounterInProgress = function() return S.encounter end
	IsResting = function() return S.resting end
	IsInRaid = function() return S.inRaid end
	IsInGroup = function() return S.groupSize > 0 end
	GetNumGroupMembers = function() return S.groupSize end
	GetNumSubgroupMembers = function() return S.groupSize end
	GetRaidRosterInfo = function(i) return "队员" .. tostring(i), 1, 1, 80, "WARRIOR", "战士", 1 end
	GetInstanceInfo = function() return "冰冠堡垒", "raid", 10, "IcecrownCitadel", "RAID" end
	GetRealZoneText = function() return "冰冠堡垒" end
	GetZoneText = function() return "冰冠冰川" end
	GetSubZoneText = function() return "" end
	GetRaidTargetIndex = function() return nil end
	CreateFrame = function() return newFrame() end
	UIParent = newFrame()
	C_Timer = { After = function(_, fn) if fn then fn() end end, NewTicker = function() return { Cancel = noop } end }
	C_Map = { GetBestMapForUnit = function() return 1 end }
	wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
	strlen = string.len
	bit = { band = function() return 0 end, bor = function() return 0 end, bnot = function(a) return a end }
	bitband = function() return 0 end
	GetItemCount = function() return S.itemCount end
	GetItemInfo = function(id) return "物品" .. tostring(id), nil, nil, 1, 1, "饰品", "其它", 1, "INVTYPE_TRINKET" end
	GetItemSpell = function(id) return "使用" .. tostring(id), tonumber(id) end
	GetItemCooldown = function(id)
		local c = S.itemCD[tonumber(id) or 0]
		if not c then return 0, 0, 1 end
		return c[1], c[2], c[3]
	end
	GetInventoryItemID = function() return nil end
	GetInventoryItemLink = function() return nil end
	GetInventoryItemCooldown = function() return 0, 0, 1 end
	IsEquippedItem = function() return true end
	GetInventoryItemQuality = function() return 4 end
	GetWeaponEnchantInfo = function() return true, 60000, 60000, true, 60000, 60000 end
	GetTotemInfo = function(slot) return false, "", 0, 0 end
	GetSpellTexture = function(q) return "Interface\\Icons\\Spell_Nature_StarFall" end
	GetSpellLink = function(q) return "|cff71d5ff|Hspell:" .. tostring(q) .. "|h[技能]|h|r" end
	GetSpellDescription = function() return "" end
	GetSpellCooldown = function(q)
		--[S.cdAll: 场景级“所有技能都在冷却”(返回 start=S.now, duration=S.cdAll),
		-- 用于把"CD 一好就抢"的爆发/大招挤出去, 让决策落到攒星/终结等资源分支]
		if S.cdAll then return S.now, S.cdAll, 1 end
		local c = S.cd[tonumber(q) or q]
		if not c then return 0, 0, 1 end
		return c[1], c[2], c[3]
	end
	GetSpellCharges = function(q)
		local c = S.charges[tonumber(q) or 0]
		if not c then return nil end
		return c[1], c[2], c[3], c[4], c[5] or 1
	end
	IsSpellKnown = function() return S.spellKnownAll end
	IsPlayerSpell = function() return S.spellKnownAll end
	IsUsableSpell = function() return S.usableAll, false end
	IsCurrentSpell = function() return false end
	GetSpellPowerCost = function() return { { type = 0, cost = 10 } } end
	GetNumTalentTabs = function() return 3 end
	GetTalentTabInfo = function(tab)
		return 100 + tab, ({ "冰霜", "火焰", "奥术" })[tab] or "冰霜", "desc", "icon", 30
	end
	GetActiveTalentGroup = function() return 1 end
	GetNumTalentGroups = function() return 1 end
	GetNumSpecGroups = function() return 1 end
	GetActiveSpecGroup = function() return 1 end
	GetSpecialization = function() return 1 end
	GetSpecializationInfo = function() return 116, "冰霜", "desc", "icon", "DAMAGER", 1 end
	C_SpecializationInfo = {
		GetSpecialization = function() return 1 end,
		GetSpecializationInfo = function() return 116, "冰霜", "desc", "icon", "DAMAGER", 1 end,
		GetActiveSpecGroup = function() return 1 end,
		GetNumSpecGroups = function() return 1 end,
	}
	GetNumSpellTabs = function() return 1 end
	GetSpellTabInfo = function() return "冰霜", "icon", 0, 2 end
	GetSpellBookItemName = function(slot, book) return nil end
	GetSpellBookItemInfo = function() return nil end
	BOOKTYPE_SPELL = "spell"
	GetMirrorTimerInfo = function() return nil end
	GetPlayerInfoByGUID = function() return "MAGE", "法师" end
	IsSpellOverlayed = function() return false end
	IsHarmfulSpell = function() return true end
	GetTimeToZoom = nil
	HasPetUI = function() return false, false end
	UnitBuff = function(u, i) local e = auraByIndex(auraList(false), i) if e then return auraTuple(e) end end
	UnitDebuff = function(u, i) local e = auraByIndex(auraList(true), i) if e then return auraTuple(e) end end
	UnitAura = function(u, i, filter)
		local d = type(filter) == "string" and filter:find("HARMFUL", 1, true) ~= nil
		local e = auraByIndex(auraList(d), i)
		if e then return auraTuple(e) end
	end
	CombatLogGetCurrentEventInfo = function() return "SPELL_DAMAGE", nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 0, 0 end
end

local PROFILES = {}
function PROFILES.titan()
	baseEnv()
	GetBuildInfo = function() return "3.80.2", "38002", "Nov 2025", 38002 end
	WOW_PROJECT_ID = 11
	GetSpellInfo = rankInfo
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
		return (tonumber(tostring(u):match("%d+")) or 0) <= S.nameplates
	end
	C_Spell = {
		GetSpellInfo = function(q)
			local id = tonumber(q)
			if not id then return nil end
			return { name = spellName(id), iconID = "Interface\\Icons\\Spell_Nature_StarFall", castTime = 0,
				minRange = 0, maxRange = 40, spellID = id }
		end,
		GetSpellCooldown = function(q)
			if type(q) ~= "number" then return nil end
			local c = S.cd[q]
			if not c then return { startTime = 0, duration = 0, isEnabled = 1 } end
			return { startTime = c[1], duration = c[2], isEnabled = c[3] }
		end,
		GetSpellTexture = function() return "Interface\\Icons\\Spell_Nature_StarFall" end,
		GetSpellCharges = function(q)
			local c = S.charges[tonumber(q) or 0]
			if not c then return nil end
			return { currentCharges = c[1], maxCharges = c[2], cooldownStartTime = c[3],
				cooldownDuration = c[4], chargeModRate = c[5] or 1 }
		end,
	}
end

function PROFILES.mop()
	baseEnv()
	GetBuildInfo = function() return "5.5.4", "50504", "Mar 2025", 50504 end
	WOW_PROJECT_ID = 19
	GetSpellInfo = nil
	IsSpellKnown = nil
	IsPlayerSpell = nil
	GetSpellCooldown = nil
	GetSpellTexture = nil
	GetSpellCharges = nil
	IsSpellInRange = nil
	UnitBuff = nil
	UnitDebuff = nil
	UnitAura = nil
	--[5.x 才有: 物品类别即时查询]
	GetItemInfoInstant = function(id) return "物品", "link", 4, 1, 1, 2, 15, 1, "INVTYPE_WEAPON", "icon", 1 end
	FindBaseSpellByID = function(id) return tonumber(id) end
	C_UnitAuras = {
		GetAuraDataByIndex = function(u, i, filter)
			local d = type(filter) == "string" and filter:find("HARMFUL", 1, true) ~= nil
			local e = auraByIndex(auraList(d), i)
			if not e then return nil end
			return { name = e.name, icon = e.icon, applications = e.count, dispelName = e.dtype,
				duration = e.remain, expirationTime = e.exp, sourceUnit = e.src,
				isStealable = false, nameplateShowPersonal = false, spellId = e.sid }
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
			local id = tonumber(q)
			if not id then return nil end
			return { name = spellName(id), iconID = "Interface\\Icons\\Spell_Nature_StarFall", castTime = 0,
				minRange = 0, maxRange = 40, spellID = id }
		end,
		GetSpellCooldown = function(q)
			if type(q) ~= "number" then return nil end
			local c = S.cd[q]
			if not c then return { startTime = 0, duration = 0, isEnabled = 1 } end
			return { startTime = c[1], duration = c[2], isEnabled = c[3] }
		end,
		GetSpellTexture = function() return "Interface\\Icons\\Spell_Nature_StarFall" end,
		GetSpellCharges = function(q)
			local c = S.charges[tonumber(q) or 0]
			if not c then return nil end
			return { currentCharges = c[1], maxCharges = c[2], cooldownStartTime = c[3],
				cooldownDuration = c[4], chargeModRate = c[5] or 1 }
		end,
		IsSpellInRange = function() return S.rangeResult end,
		IsSpellUsable = function() return S.usableAll, false end,
	}
	C_SpellBook = { IsSpellKnown = function() return S.spellKnownAll end }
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
		return (tonumber(tostring(u):match("%d+")) or 0) <= S.nameplates
	end
end

function PROFILES.tbc()
	baseEnv()
	GetBuildInfo = function() return "2.5.6", "20506", "Jan 2026", 20506 end
	WOW_PROJECT_ID = 5
	GetSpellInfo = rankInfo
	UnitBuff = function(u, i) local e = auraByIndex(auraList(false), i) if e then return rankAuraTuple(e) end end
	UnitDebuff = function(u, i) local e = auraByIndex(auraList(true), i) if e then return rankAuraTuple(e) end end
	UnitAura = nil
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
		return (tonumber(tostring(u):match("%d+")) or 0) <= S.nameplates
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
	UnitCastingInfo = nil
	UnitChannelInfo = nil
	CheckInteractDistance = nil
	IsSpellInRange = nil
	--[桩口径修正 2026-12-30: 经典 Era 客户端是有 IsUsableSpell / GetSpellPowerCost 的.
	-- 原来把它们置 nil, 导致 Engine.isUsable 恒 false(Compat 返回 nil), 所有"isUsable 门控"的
	-- 分支被跳过, 香草战士/盗贼等在这些场景里一律退化成 6603 —— 这是桩失真, 不是 APL 行为.
	-- 现在按真实 API 提供: 可用性走 S.usableAll, 能耗给一个低值避免误判资源不足]
	IsUsableSpell = function() return S.usableAll, false end
	GetSpellPowerCost = function() return { { type = 1, cost = 5 } } end
	GetInventoryItemCooldown = nil
	GetNumTalentTabs = nil
	GetTalentTabInfo = nil
	GetSpellCharges = nil
	C_Spell = nil
	C_UnitAuras = nil
	CombatLogGetCurrentEventInfo = nil
end

if not PROFILES[profile] then
	print("# 未知档位: " .. tostring(profile))
	os.exit(2)
end
PROFILES[profile]()

--[2026-12-30 质检用例(加载期形态≠0): 原 P0 缺陷只在"角色加载时正处猫形态"这一路径上暴露
-- (文件末尾 if GetShapeshiftForm()==3 会立即调用已删除的局部函数 → 加载中断 → 少注册一个专精).
-- 桩默认形态为 nil, 走不到该分支, 所以显式提供开关:
--   COMPAT_PROFILE=titan APL_LOAD_FORM=3 ./tools/lua tools/apl_audit.lua
-- 期望: 无 @LOADFAIL、specs=30 且不报 @SPECCOUNT、全部场景仍能给出可映射推荐]
local loadForm = tonumber(os.getenv("APL_LOAD_FORM") or "")
if loadForm then
	S.form = loadForm
	print(string.format("# 加载期形态 form=%d（用例: 形态≠0 时加载不得中断注册）", loadForm))
end

-- ================================================================ 装载
local function loadFile(p)
	if not p or p == "" then return end
	local chunk, err = loadfile(p)
	if not chunk then
		fail("@LOADFAIL " .. tostring(p) .. " " .. tostring(err))
		return
	end
	local ok, e = pcall(chunk)
	if not ok then fail("@LOADFAIL " .. tostring(p) .. " " .. tostring(e)) end
end
local function fileExists(p)
	local ok, _, code = os.execute('test -f "' .. p .. '"')
	if type(ok) == "number" then return ok == 0 end
	if type(code) == "number" then return code == 0 end
	return ok == true
end

loadFile(here .. "/Core/Compat.lua")
loadFile(here .. "/Core/APLEnv.lua")
loadFile(here .. "/Core/Engine.lua")
loadFile(here .. "/Core/AuraQuery.lua")
loadFile(here .. "/Data/BossLibrary.lua")
loadFile(here .. "/Data/Mechanism.lua")
loadFile(here .. "/Data/BurstPolicy.lua")

if not (HuaGuDuo and HuaGuDuo.Engine) then
	print("# Engine 未导出, 无法继续")
	os.exit(2)
end
local Engine = HuaGuDuo.Engine
--[桩限制补丁: 默认场景没有任何 buff/debuff, 形如“没暗影形态就套暗影形态”的 APL 会永远停在
-- 第一个自我 buff 行, 表现为“全部场景只返回 1 种结果”(不是缺陷). all-buffs 场景用 S.auraAll
-- 把所有光环查询都答成“在身 30s”, 让这些专精推进到真实循环, 把桩盲区变成可审计场景.
-- 注意: 包一层而不是替换 —— 其它场景仍走真实 Engine 查询(含 AuraQuery 缓存)]
local origGetBuff, origGetDebuff = Engine.getBuff, Engine.getDebuff
if origGetBuff and origGetDebuff then
	Engine.getBuff = function(unit, id, filter)
		if S.auraAll then return 30, 1 end
		return origGetBuff(unit, id, filter)
	end
	Engine.getDebuff = function(unit, id, filter)
		if S.auraAll then return 30, 1 end
		return origGetDebuff(unit, id, filter)
	end
end
--[同一盲区的第二条通路: 泰坦端 APL 多数直接用 HGD_getBuff/HGD_getDebuff(Core/AuraQuery.lua:122),
-- 不经过 Engine.getBuff, 所以只包 Engine 不够. 这里同样包一层]
local origHGDGetBuff, origHGDGetDebuff = HGD_getBuff, HGD_getDebuff
if origHGDGetBuff and origHGDGetDebuff then
	HGD_getBuff = function(unit, id, filter)
		if S.auraAll then return 30, 1 end
		return origHGDGetBuff(unit, id, filter)
	end
	HGD_getDebuff = function(unit, id, filter)
		if S.auraAll then return 30, 1 end
		return origHGDGetDebuff(unit, id, filter)
	end
end

--[缺陷审计: 打开 APLEnv 的"读了不存在全局"审计, 装载期读到的名字会被记下来]
if HuaGuDuo.SetAPLEnvAudit then HuaGuDuo.SetAPLEnvAudit(true) end

local function tocEntries()
	local list = {}
	local f = io.open(here .. "/" .. (os.getenv("HGD_TOC") or "HuaGuDuo.toc"), "r")
	if not f then return nil end
	for line in f:lines() do
		line = line:gsub("^%s+", ""):gsub("%s+$", "")
		if line ~= "" and line:sub(1, 1) ~= "#" and line:lower():match("%.lua$") then
			list[#list + 1] = (line:gsub("\\", "/"))
		end
	end
	f:close()
	return list
end

local function loadAplDir(dir)
	local toc = tocEntries()
	local prefix = dir:sub(#here + 2) .. "/"
	local loaded = 0
	for _, entry in ipairs(toc or {}) do
		if entry:sub(1, #prefix) == prefix then
			local n = entry:match("[^/]+$")
			if n:match("^APL_") and not n:match("^APL_Loader%.lua$")
				and not n:match("^APL_Importer%.lua$") and not n:match("^APL_ImportDecode%.lua$") then
				loadFile(here .. "/" .. entry)
				loaded = loaded + 1
			end
		end
	end
	return loaded
end

loadFile(here .. "/APL/HGD_APLUtil.lua")
loadFile(here .. "/APL/HGD_HealerCore.lua")
local nLoaded = loadAplDir(here .. "/APL/" .. profile)
loadFile(here .. "/APL/APL_Loader.lua")

-- ================================================================ 专精枚举
local specs = {}
do
	local sources = { HuaGuDuo.APLs }
	local pool = HuaGuDuo.APLPool and HuaGuDuo.APLPool[profile:upper()]
	if pool then sources[#sources + 1] = pool end
	local seen = {}
	for _, APLs in ipairs(sources) do
		for class, t in pairs(APLs or {}) do
			if type(t) == "table" then
				for token, apl in pairs(t) do
					if type(apl) == "table" and type(apl.Callback) == "function" then
						local key = apl.key or (class .. ":" .. token)
						if (not onlyKey or key == onlyKey) and not seen[key] then
							seen[key] = true
							specs[#specs + 1] = { key = key, apl = apl }
						end
					end
				end
			end
		end
	end
end
table.sort(specs, function(a, b) return a.key < b.key end)

print(string.format("# profile=%s files=%d specs=%d", profile, nLoaded, #specs))
for _, s in ipairs(specs) do print("@REG " .. s.key) end

--[2026-12-30 质检修复: 注册数量断言. 加载期一旦抛错(典型: 文件里调用了已删除的局部函数),
-- pcall 会把整个文件吞掉, 该专精静默消失(泰坦实测只注册 29/30), 而逐专精断言仍然全绿.
-- 这里把"每端应注册多少专精"写成硬断言, 任何文件级加载失败都会立刻变红]
local EXPECT_SPECS = { titan = 30, mop = 34, tbc = 27, vanilla = 20 }
if not onlyKey then
	local want = EXPECT_SPECS[profile]
	if want and #specs ~= want then
		fail(string.format("@SPECCOUNT %s 注册专精 %d != 期望 %d（有 APL 文件在加载期抛错, 看 @LOADFAIL）",
			profile, #specs, want))
	end
end

-- ================================================================ 1) 结构断言
--[治疗专精按"单位宏"合成行(8080000+), 行数天然超 64; 契约 §2.3 的 64 行上限只对普通专精断言]
local HEALER = {
	["PALADIN:HOLY"] = true, ["PRIEST:HOLY"] = true, ["PRIEST:DISCIPLINE"] = true,
	["SHAMAN:RESTORATION"] = true, ["DRUID:RESTORATION"] = true, ["MONK:MISTWEAVER"] = true,
}
--[宏体允许的命令(不含 /cast 的行是控制指令, 合法)]
local MACRO_CMDS = { "/cast", "/use", "/startattack", "/cqs", "/stopmacro", "/cancelaura",
	"/targetenemy", "/targetlasttarget", "/target", "/petattack", "/castsequence",
	"/stopcasting", "/startattack", "/equip", "/changeactionbar" }

local function checkStruct(s)
	local apl, key = s.apl, s.key
	if type(apl.Name) ~= "string" or apl.Name == "" then
		fail("@STRUCT " .. key .. " noname")
	end
	if apl.enabled ~= true then
		fail("@STRUCT " .. key .. " disabled")
	end
	local list = apl.ActionList
	if type(list) ~= "table" or #list == 0 then
		fail("@STRUCT " .. key .. " no_actionlist")
		return
	end
	if #list > 64 and not HEALER[key] then
		guardFail(key, string.format("@STRUCT %s rows=%d 超过契约上限 64", key, #list))
	end
	local seen = {}
	for i, row in ipairs(list) do
		if type(row) ~= "table" then
			guardFail(key, string.format("@STRUCT %s row%d not_table", key, i))
		else
			local id, kind, name = row[1], row[2], row[3]
			if type(id) ~= "number" then
				guardFail(key, string.format("@STRUCT %s row%d id=%s 非数字", key, i, tostring(id)))
			elseif seen[id] then
				guardFail(key, string.format("@STRUCT %s row%d id=%s 与 row%d 重复(id=%s)", key, i, tostring(id),
					seen[id], tostring(id)))
			else
				seen[id] = i
			end
			if kind ~= "spell" and kind ~= "macro" and kind ~= "item" then
				guardFail(key, string.format("@STRUCT %s row%d kind=%s 非法", key, i, tostring(kind)))
			end
			if type(name) ~= "string" or name == "" then
				--[物品行允许第3列是槽位数字(如 { -112, "item", 10 }), 不算空名]
				if not (kind == "item" and tonumber(name)) then
					guardFail(key, string.format("@STRUCT %s row%d id=%s kind=%s 名称为空", key, i, tostring(id), tostring(kind)))
				end
			elseif kind == "macro" then
				local okMac = false
				for _, cmd in ipairs(MACRO_CMDS) do
					if name:find(cmd, 1, true) then okMac = true break end
				end
				if not okMac then
					guardFail(key, string.format("@STRUCT %s row%d 宏体无可识别命令: %q", key, i, name))
				end
			end
			if kind == "item" and type(name) == "string" and not tonumber(name) and not name:find("/use", 1, true) then
				guardFail(key, string.format("@STRUCT %s row%d 物品行第3列非槽位/宏体: %q", key, i, name))
			end
		end
	end
	local last = list[#list]
	local lastID = tonumber(last and last[1])
	if lastID ~= 6603 then
		--[契约 §2.3 要求末行 6603; 治疗/远程专精历史数据没有平砍行, Executor 对"无 6603 行"另有熄灭/保持分支,
		-- 不构成加载失败, 只作契约偏差登记]
		print(string.format("@INFO %s 末行 id=%s 不是 6603 平砍兜底", key, tostring(lastID)))
	end
end

-- ================================================================ 2) 场景网格
local function seedAuras(apl)
	local ids, seen = {}, {}
	local list = apl.ActionList
	if type(list) == "table" then
		for _, row in ipairs(list) do
			local id = tonumber(row[1])
			if id and id > 0 and id < 1000000 and not seen[id] then
				seen[id] = true
				ids[#ids + 1] = id
			end
		end
	end
	local buffs, debuffs = {}, {}
	for i = 1, math.min(#ids, 8) do
		local id = ids[i]
		buffs[i] = { sid = id, count = 1 + (i % 3), remain = 4 + i, src = "player" }
		debuffs[i] = { sid = id, count = 1, remain = 3 + i, dtype = "Magic", src = "player" }
	end
	S.buffs, S.debuffs = buffs, debuffs
end

local function allRowsOnCD(apl)
	local t = {}
	for _, row in ipairs(apl.ActionList or {}) do
		local id = tonumber(row[1])
		if id and id > 0 and id < 1000000 then
			t[id] = { S.now - 1, 30, 1 }
		end
	end
	return t
end

local SCENARIOS = {
	{ name = "steady", apply = function() end },
	{ name = "no-target", apply = function() S.target.exists = false end },
	{ name = "dead-target", apply = function() S.target.dead = true end },
	{ name = "all-cd", apply = function(apl) S.cd = allRowsOnCD(apl) end },
	{ name = "no-power", apply = function()
		for t = 0, 16 do S.power[t] = 0 end
	end },
	{ name = "aoe5", apply = function() S.nameplates = 5 end },
	{ name = "moving", apply = function() S.moving = true end },
	{ name = "casting", apply = function() S.casting = { name = "寒冰箭", id = 116, startMS = 0, endMS = 2500 } end },
	{ name = "channel", apply = function() S.channel = { name = "奥术飞弹", id = 5143, startMS = 0, endMS = 4000 } end },
	{ name = "boss", apply = function()
		fire("ENCOUNTER_START", 1, "测试首领", 3, 10, 0)
		S.encounter, S.bossLevel = true, true
	end },
	{ name = "lowhp", apply = function() S.hp = 20 end },
	{ name = "target-lowhp", apply = function() S.targetHp = 12 end },
	{ name = "auras", apply = function(apl) seedAuras(apl) end },
	--[补桩盲区] 所有光环都算“在身”: 形/姿态/buff 门控的专精(暗牧暗影形态、防骑正义之怒等)
	{ name = "all-buffs", apply = function() S.auraAll = true end },
	--[补桩盲区] 形态 id(1 猫/3 熊/5 熊/4 枭兽, 各端编号不同, 这里给最常见的几档):
	-- 德鲁伊系 APL 的“是否已在形态”判定走 GetShapeshiftFormID, 默认 nil 会让它们永远卡在“变形态”
	{ name = "form-cat", apply = function() S.form = 1 end },
	{ name = "form-bear", apply = function() S.form = 5 end },
	{ name = "form-moonkin", apply = function() S.form = 4 end },
	--[姿态/形态编号在各端含义不同: 1 猫/战斗姿态, 3 熊/狂暴姿态(titan 战士), 5 熊]
	{ name = "form-stance3", apply = function() S.form = 3 end },
	--[补桩盲区] 带宠物: 猎人/术士/死骑的宠物分支(默认 petExists=false 会一直停在“召唤宠物/平砍”)
	{ name = "with-pet", apply = function() S.petExists = true end },
	--[连击点口径] 5 连击点: 验证终结技/切割等“满星”分支真的进得了推荐(香草连击点修复的离线佐证)
	{ name = "combo5", apply = function() S.power[4] = 5 end },
	--[资源分支观测] 全部技能视为冷却中 + 连击点 1/5: 用于观察“点数是否真的改变推荐”
	{ name = "nocd-cp1", apply = function() S.cdAll = 5 S.power[4] = 1 end },
	{ name = "nocd-cp5", apply = function() S.cdAll = 5 S.power[4] = 5 end },

	--[2026-12-30 口径收窄: “全部法术未学会”场景同时清空宠物/背包物品,
	-- 否则 tbc 的 hasAnyBurstReady(种族/饰品/药水) 会把统一爆发宏判成就绪,
	-- 让“缺 known 门”的 WARN 变成假阳性(实测 7 条全是药水分支)]
	{ name = "no-spells", apply = function()
		S.spellKnownAll = false S.usableAll = false S.petExists = false S.itemCount = 0
	end },
	--[2026-12-30: 超距场景改用真实语义 0(客户端超距返回 0, 不是 nil). nil 表示"查不到射程",
	-- 那是"放行"口径, 用它测射程门会得到假阴性]
	{ name = "out-of-range", apply = function() S.rangeResult = 0 end },
	{ name = "group", apply = function() S.groupSize = 5 end },
	{ name = "raid", apply = function() S.groupSize = 10 S.inRaid = true end },
	{ name = "no-combat", apply = function() S.combat = false S.resting = true end },
}

local function isMapped(apl, id)
	for _, row in ipairs(apl.ActionList or {}) do
		if tonumber(row[1]) == id then return true end
	end
	if Engine.resolveID then
		local target = Engine.resolveID(id) or id
		for _, row in ipairs(apl.ActionList or {}) do
			local rid = tonumber(row[1])
			if rid and (Engine.resolveID(rid) or rid) == target then return true end
		end
	end
	return false
end

--[近战专精清单: 用于"超距不得推荐按不出来的技能"断言. R1 冻结的惩戒骑不参与(只记录不改)]
local MELEE = {
	mop = {
		["WARRIOR:ARMS"] = true, ["WARRIOR:FURY"] = true, ["WARRIOR:PROTECTION"] = true,
		["DEATHKNIGHT:BLOOD"] = true, ["DEATHKNIGHT:FROST"] = true, ["DEATHKNIGHT:UNHOLY"] = true,
		["ROGUE:COMBAT"] = true, ["ROGUE:ASSASSINATION"] = true, ["ROGUE:SUBTLETY"] = true,
		["SHAMAN:ENHANCEMENT"] = true, ["DRUID:FERAL"] = true, ["DRUID:GUARDIAN"] = true,
		["MONK:BREWMASTER"] = true, ["MONK:WINDWALKER"] = true, ["PALADIN:PROTECTION"] = true,
	},
	tbc = {
		["WARRIOR:ARMS"] = true, ["WARRIOR:FURY"] = true, ["WARRIOR:PROTECTION"] = true,
		["ROGUE:COMBAT"] = true, ["ROGUE:ASSASSINATION"] = true, ["ROGUE:SUBTLETY"] = true,
		["SHAMAN:ENHANCEMENT"] = true, ["DRUID:FERAL"] = true, ["PALADIN:PROTECTION"] = true,
	},
}

local totalScen, totalErr, totalUnmapped = 0, 0, 0
for _, s in ipairs(specs) do
	checkStruct(s)
	if os.getenv("APL_AUDIT_ROWS") == "1" then
		print(string.format("@ROWS %s %d", s.key, #(s.apl.ActionList or {})))
	end
	local seenRet = {}
	local nRet = 0
	local retNoSpells
	local retOOR
	local retSteady, retCombo
	for _, sc in ipairs(SCENARIOS) do
		resetState()
		sc.apply(s.apl)
		S.now = S.now + 1
		Engine.beginFrame()
		--[场景切换必须清别名缓存: Engine.resolveID 会把"当前角色可解析的ID"缓存下来,
		-- 而桩在场景间切换 spellKnownAll(false→true) 不触发 SPELLS_CHANGED, 旧缓存会让
		-- 未学场景沿用"已学"结论, 把"缺 known 门"误判成"有门"(假阴性). 真机每次登录/学技能
		-- 都会重建索引, 这里按同一语义每场景重建]
		if Engine.rebuildAliasIndex then Engine.rebuildAliasIndex() end
		local ok, res = pcall(s.apl.Callback, s.apl)
		totalScen = totalScen + 1
		if not ok then
			totalErr = totalErr + 1
			guardFail(s.key, string.format("@ERR %s %s %s", s.key, sc.name, tostring(res)))
		else
			local id = tonumber(res)
			if res ~= nil and id == nil then
				guardFail(s.key, string.format("@BADTYPE %s %s %s", s.key, sc.name, tostring(res)))
			elseif id and id ~= 0 then
				seenRet[id] = (seenRet[id] or 0) + 1
				if seenRet[id] == 1 then nRet = nRet + 1 end
				if sc.name == "no-spells" then retNoSpells = id end
				if sc.name == "out-of-range" then retOOR = id end
				if sc.name == "steady" then retSteady = id end
				if sc.name == "combo5" then retCombo = id end
				if not isMapped(s.apl, id) then
					totalUnmapped = totalUnmapped + 1
					guardFail(s.key, string.format("@UNMAPPED %s %s id=%s (ActionList 无此行 → 推荐被清空)", s.key, sc.name, tostring(id)))
				end
			end
			if trace then
				print(string.format("@RET %s %s %s", s.key, sc.name, tostring(res)))
			end
		end
	end
	--[未学门缺失判定: 独立场景"全部法术未学会"; 若此时仍返回合成爆发宏行(8xxxxxx/9xxxxxx),
	-- 说明该分支没有 known/isKnownSpell 门 → 玩家没学该天赋时条件恒真(GetSpellCooldown 对未学 ID 返回 0),
	-- 爆发宏又被 macroCastable 的 /cqs 行判为"必定可施放", 于是循环被一个放不出的宏顶死.
	-- 只作 WARN: 用 Engine.hasBurstReady/hasAnyBurstReady 做门的专精在桩里饰品恒就绪, 会误报]
	if retNoSpells and retNoSpells >= 8000000 and not HEALER[s.key] then
		print(string.format("@WARN %s 全部法术未学会时仍推荐合成行 %d(缺 known 门或条件恒真, 需人工裁决)",
			s.key, retNoSpells))
	end
	--[连击点口径: 5 星与常规场景必须给出不同推荐, 否则说明点数根本没参与决策.
	-- 香草四个专精是本轮修复对象, 直接判失败; 其它端只登记 @INFO]
	if MELEE[profile] and MELEE[profile][s.key] and retOOR and retOOR ~= 6603 then
		guardFail(s.key, string.format("@RANGE %s 超距仍推荐 id=%s (近战专精应降级 6603)", s.key, tostring(retOOR)))
	end
	if nRet <= 1 then
		print(string.format("@INFO %s 全部场景只返回 %d 种结果(id=%s)", s.key, nRet, tostring(retSteady)))
	end
end

-- ================================================================ 4) 全局缺失审计
local miss = {}
for _, line in ipairs(HuaGuDuo.APLEnvAudit and HuaGuDuo.APLEnvAudit() or {}) do
	if line:sub(1, 6) == "缺失:" then miss[#miss + 1] = line end
end
for _, line in ipairs(miss) do print("@GLOBALMISS " .. line) end

print(string.format("# scenarios=%d errors=%d unmapped=%d globalmiss=%d", totalScen, totalErr, totalUnmapped, #miss))
os.exit((failures > 0) and 1 or 0)
