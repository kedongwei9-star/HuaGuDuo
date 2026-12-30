--[[
tools/apl_ticks.lua  APL 离线逐专精逐拍对拍（M3 验证门之一）

用途: 在没有游戏的机器上, 用同一套桩 API 驱动"某个 flavor 的一整套 APL 数据",
      逐个专精按同一串节拍调用 APL.Callback, 打印每一拍的推荐结果。
      改动前/改动后两次输出逐字节 diff 即可证明 M3 的"环境注入 + 归类 + 按 flavor 裁剪"
      没有改变任何专精的推荐序列。

为什么需要它: compat_smoke 只测兼容层, core_ticks 只测 Engine/AuraQuery;
      APL 是数据 + 判定函数, 只有把它真正跑起来逐拍比对, 才能证明 446 处直调改成
      APLEnv 之后语义等价。

用法:
  # 基线(改动前的 APL 数据目录)
  COMPAT_PROFILE=titan APL_DIR=/tmp/apl-base/titan APL_LOADER=0 \
    python3 /tmp/lua54.py --run tools/apl_ticks.lua > /tmp/apl-base-titan.txt

  # 统一版(仓库内 APL/titan)
  COMPAT_PROFILE=titan APL_DIR=APL/titan \
    python3 /tmp/lua54.py --run tools/apl_ticks.lua > /tmp/apl-new-titan.txt

  node tools/apl_ticks_diff.js /tmp/apl-base-titan.txt /tmp/apl-new-titan.txt

环境变量:
  COMPAT_PROFILE  titan|mop|tbc|vanilla  (桩的客户端差异, 与 compat_smoke/core_ticks 同口径)
  APL_DIR         要加载的 APL 文件目录(默认 APL/<profile>, 再退仓库根)
  APL_LOADER      1=加载 APL_Loader.lua(默认 1; 基线目录没有装载器时设 0)
  APL_EXTRA       额外要加载的 lua 文件(逗号分隔, 相对仓库根或绝对路径), 如 mop 的 HGD_APLUtil.lua
  APL_ONLY        只跑某个 key(如 MAGE:FROST), 调试用

输出:
  @LOADFAIL <文件> <错误>        加载期报错(有则退出码 1)
  @REG <CLASS:SPEC>              注册成功的专精(排序后输出)
  @TICK <CLASS:SPEC> <拍号> <结果> 该专精该拍的推荐结果
  @ERR  <CLASS:SPEC> <拍号> <错误> 回调抛错(有则退出码 1, 并计入失败)
  # 行是注释, 不参与 diff
]]

local profile = os.getenv("COMPAT_PROFILE") or "titan"
local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\]apl_ticks%.lua$") or "."
local aplDir = os.getenv("APL_DIR")
local useLoader = (os.getenv("APL_LOADER") or "1") ~= "0"
local onlyKey = os.getenv("APL_ONLY")

if not aplDir or aplDir == "" then
	aplDir = here .. "/APL/" .. profile
end

local unpack = unpack or table.unpack

--[Lua 5.4 没有 setfenv: 用 debug 库把当前 chunk 的 _ENV 上值换成目标环境,
-- 等价于 5.1 的 setfenv(1, env)。游戏客户端本身是 5.1, 这里只为离线对拍服务]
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
local function fail(msg)
	failures = failures + 1
	print(msg)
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
end

resetState()

--[A4/A5 回归旋钮(2026-12-30): HGD_CD_ALL=1 时, 除 HGD_CD_READY 用逗号列出的 ID 外一律按长CD处理.
--用途: 把推荐逼到指定分支(如武器战的致命平静 85730)做正/负向对照; 默认关闭, 不影响常规对拍.]
local function forcedCooldown(id)
	if os.getenv("HGD_CD_ALL") ~= "1" then return false end
	local ready = os.getenv("HGD_CD_READY") or ""
	if ready:find(tostring(id), 1, true) then return false end
	return true
end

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
			local ok, err = pcall(f.__scripts.OnEvent, f, event, unpack(args, 1, n))
			if not ok then
				print("@EVENTFAIL " .. tostring(event) .. " " .. tostring(err))
			end
		end
	end
end

local function fireSpellcastSucceeded(id, name)
	fire("UNIT_SPELLCAST_SUCCEEDED", "player", name or ("spell" .. tostring(id)), nil, id, id)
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

-- 按 id 查法术(未登记的按 "技能<id>" 兜底, 保证任意 APL 都能取到确定值)
local function flatInfo(q)
	local id = tonumber(q)
	if not id then
		-- 按名称查询: 反查已知名
		for k, v in pairs(SPELL_NAMES) do
			if v == q then id = k break end
		end
		if not id then return nil end
	end
	return spellName(id), "Interface\\Icons\\Spell_Nature_StarFall", 0, 0, 40, id
end
local function rankInfo(q)
	local id = tonumber(q)
	if not id then
		for k, v in pairs(SPELL_NAMES) do
			if v == q then id = k break end
		end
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

local function auraList(isDebuff)
	return isDebuff and S.debuffs or S.buffs
end

local function auraByIndex(list, i)
	local e = list[tonumber(i) or 0]
	if not e then return nil end
	e.exp = S.now + (e.remain or 0)
	e.name = e.name or spellName(e.sid)
	e.icon = e.icon or "Interface\\Icons\\Spell_Nature_StarFall"
	e.count = e.count or 1
	return e
end

-- ================================================================ 桩 API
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
	GetShapeshiftFormID = function() return nil end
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
	GetUnitSpeed = function() return S.moving and 7 or 0 end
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
	GetItemInfo = function(id) return "物品" .. tostring(id), nil, nil, 1, 1, "INVTYPE_TRINKET" end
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
		local id = tonumber(q) or q
		if forcedCooldown(id) then return S.now, 3600, 1 end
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
	IsSpellInRange = function() return S.rangeResult end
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
	--[A7 回归(2026-12-30): HGD_NO_TALENT_API=1 模拟"泰坦客户端没有 GetTalentInfo"的加载期环境.
	--必须在 Core/Compat 与 APL 之前置 nil, 才能验证"加载期取值有守卫、冰法仍注册".]
	if os.getenv("HGD_NO_TALENT_API") == "1" then GetTalentInfo = nil end
	--[A6 回归: HGD_NO_CLEU=1 模拟"战斗日志 API 缺失 / CVar 关闭"——Compat 加载时就拿不到该全局,
	--Compat.CombatLog() 返回 nil, 用于验证 CLEU 回调不再直调 nil 报错.]
	if os.getenv("HGD_NO_CLEU") == "1" then CombatLogGetCurrentEventInfo = nil end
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
			if forcedCooldown(q) then return { startTime = S.now, duration = 3600, isEnabled = 1 } end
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
			if forcedCooldown(q) then return { startTime = S.now, duration = 3600, isEnabled = 1 } end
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
	IsUsableSpell = nil
	GetSpellPowerCost = nil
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

-- ================================================================ 装载
local function loadFile(p, tag)
	if not p or p == "" then return end
	local chunk, err = loadfile(p)
	if not chunk then
		fail("@LOADFAIL " .. tostring(p) .. " " .. tostring(err))
		return
	end
	--[基线目录里的 APL 文件没有 setfenv 头(改动前形态); APL_ENV=<SET> 时由桩代加,
	-- 让"分支原始数据"与"统一版数据"在同一个环境里对比, 差异只可能来自数据/注册]
	local forced = os.getenv("APL_ENV")
	if forced and forced ~= "" and p:match("APL_[A-Za-z]+%.lua$")
		and HuaGuDuo and HuaGuDuo.APLEnv and HuaGuDuo.APLEnv[forced] then
		setfenv(chunk, HuaGuDuo.APLEnv[forced])
	end
	local ok, e = pcall(chunk)
	if not ok then
		fail("@LOADFAIL " .. tostring(p) .. " " .. tostring(e))
	end
end

local function dirExists(p)
	local ok, _, code = os.execute('test -d "' .. p .. '"')
	if type(ok) == "number" then return ok == 0 end
	if type(code) == "number" then return code == 0 end
	return ok == true
end

local function fileExists(p)
	local ok, _, code = os.execute('test -f "' .. p .. '"')
	if type(ok) == "number" then return ok == 0 end
	if type(code) == "number" then return code == 0 end
	return ok == true
end

loadFile(here .. "/Core/Compat.lua")
loadFile(here .. "/Core/APLEnv.lua")
--[2026-12-29 M4 目录归位: 引擎三件套在 Core/, 纯数据在 Data/ (与 HuaGuDuo.toc 顺序一致)]
loadFile(here .. "/Core/Engine.lua")
loadFile(here .. "/Core/AuraQuery.lua")
-- 数据模块: APL 会用到 HuaGuDuo.IsBurstBlocked / BossLibrary 等只读查询
loadFile(here .. "/Data/BossLibrary.lua")
loadFile(here .. "/Data/Mechanism.lua")
loadFile(here .. "/Data/BurstPolicy.lua")

if not (HuaGuDuo and HuaGuDuo.Engine) then
	print("# Engine 未导出, 无法继续")
	os.exit(2)
end
local Engine = HuaGuDuo.Engine

--[A4 回归(2026-12-30): HGD_UNRESOLVED_IDS=85730 让这些 ID "IsSpellKnown 为真但解析不出来"
--(模拟不同 rank / 客户端无此 ID). 用于验证"known + resolveID 双门"的第二道门真的挡住推荐;
--只包一层 Engine.resolveID, 不改别名表本身.]
do
	local list = os.getenv("HGD_UNRESOLVED_IDS")
	if list and list ~= "" and Engine and Engine.resolveID then
		local bad = {}
		for one in list:gmatch("%d+") do bad[tonumber(one)] = true end
		local orig = Engine.resolveID
		Engine.resolveID = function(id)
			if bad[tonumber(id) or 0] then return nil end
			return orig(id)
		end
	end
	--[A4 回归另一半: HGD_UNKNOWN_IDS=85730 让这些 ID "未学"(IsSpellKnown=false),
	--用来分别验证 known 门与 resolveID 门都能独立挡住推荐]
	local unknown = os.getenv("HGD_UNKNOWN_IDS")
	if unknown and unknown ~= "" and Engine and Engine.isKnownSpell then
		local bad = {}
		for one in unknown:gmatch("%d+") do bad[tonumber(one)] = true end
		local orig = Engine.isKnownSpell
		Engine.isKnownSpell = function(id)
			if bad[tonumber(id) or 0] then return false end
			return orig(id)
		end
	end
end

-- APL 目录里的文件(按 TOC 顺序, 与游戏实际装载一致; 目录不在仓库内时退回 ls)
--[2026-12-29 M5 多 TOC] HGD_TOC 可指定 flavor TOC, 用于验证"按端 TOC 装载 == 单池装载"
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

local function listAplFiles(dir)
	local out = {}
	local rel = dir:sub(1, #here) == here and dir:sub(#here + 2) or nil
	local toc = tocEntries()
	if rel and toc then
		-- 用 TOC 列表: 既是游戏真实顺序, 也顺带检查 TOC 是否漏登记
		local prefix = rel .. "/"
		for _, entry in ipairs(toc) do
			if entry:sub(1, #prefix) == prefix then
				local n = entry:match("[^/]+$")
				if n and n:match("^APL_") and not n:match("^APL_Loader%.lua$")
					and not n:match("^APL_Importer%.lua$") and not n:match("^APL_ImportDecode%.lua$") then
					out[#out + 1] = here .. "/" .. entry
				end
			end
		end
		table.sort(out, function(a, b)
			local ah, bh = a:match("HGD_") ~= nil, b:match("HGD_") ~= nil
			if ah ~= bh then return ah end
			return a < b
		end)
		return out
	end
	local names = {}
	local p = io.popen('ls -1 "' .. dir .. '" 2>/dev/null')
	if not p then return names end
	for line in p:lines() do
		names[#names + 1] = line
	end
	p:close()
	-- HGD_APLUtil 这类公共判定层必须早于 APL 数据文件装载(数据文件在头部取它的引用)
	table.sort(names, function(a, b)
		local ah, bh = a:match("^HGD_") ~= nil, b:match("^HGD_") ~= nil
		if ah ~= bh then return ah end
		return a < b
	end)
	for _, n in ipairs(names) do
		if n:match("%.lua$") and (n:match("^APL_") or n:match("^HGD_APLUtil"))
			and not n:match("^APL_Loader%.lua$")
			and not n:match("^APL_Importer%.lua$") and not n:match("^APL_ImportDecode%.lua$")
			and not n:match("^APL_Env") then
			out[#out + 1] = dir .. "/" .. n
		end
	end
	return out
end

if not dirExists(aplDir) then
	if aplDir == here .. "/APL/" .. profile then
		-- 尚未归类的基线布局: APL 文件在仓库根
		aplDir = here
	else
		print("# APL 目录不存在: " .. tostring(aplDir))
		os.exit(2)
	end
end

local files = listAplFiles(aplDir)
-- 显式文件清单(Windows / 跨机对拍基线时用): APL_FILES=a.lua,b.lua
local explicit = os.getenv("APL_FILES")
if explicit and explicit ~= "" then
	files = {}
	for one in explicit:gmatch("[^,]+") do
		if one:sub(1, 1) ~= "/" then one = here .. "/" .. one end
		files[#files + 1] = one
	end
end
-- 单包装载现实: 一个 TOC 会把四端 APL 全部读进来, 只有当前 flavor 的池会被挂载。
-- APL_ALL=1 时按 TOC 顺序加载四套, 用来验证"别的端的 APL 在客户端上加载也不会报错"。
if os.getenv("APL_ALL") == "1" then
	files = {}
	for _, set in ipairs({ "titan", "mop", "tbc", "vanilla" }) do
		local one = listAplFiles(here .. "/APL/" .. set)
		for _, f in ipairs(one) do files[#files + 1] = f end
	end
end
--[A5 回归(2026-12-30): HGD_BURST_OFF=1 预置 HuaGuDuoDB.autoBurst=false(等价用户关掉爆发总开关),
--用于验证"爆发宏关闭时 Callback 返回真实技能(如痛苦术 113860)仍能映射到 ActionList 行".]
if os.getenv("HGD_BURST_OFF") == "1" then _G.HuaGuDuoDB = { autoBurst = false } end

-- 公共判定层(APLUtil/HealerCore)先于数据文件; 它们定义在 APL/ 根, 数据在 APL/<flavor>/
loadFile(here .. "/APL/HGD_APLUtil.lua")
loadFile(here .. "/APL/HGD_HealerCore.lua")
local extra = os.getenv("APL_EXTRA")
if extra and extra ~= "" then
	for one in extra:gmatch("[^,]+") do
		if one:sub(1, 1) ~= "/" then one = here .. "/" .. one end
		loadFile(one)
	end
end
for _, f in ipairs(files) do
	loadFile(f)
end

if useLoader then
	local loaderPath = aplDir .. "/APL_Loader.lua"
	if not fileExists(loaderPath) then loaderPath = here .. "/APL/APL_Loader.lua" end
	if not fileExists(loaderPath) then loaderPath = here .. "/APL_Loader.lua" end
	loadFile(loaderPath)
end

--[A6 回归(2026-12-30): HGD_FIRE_CLEU=1 在装载完成后把 COMBAT_LOG_EVENT_UNFILTERED 真的
--派发给所有注册了该事件的帧, 验证"CLEU 取参走 Compat.CombatLog()"之后, 即使该端没有这个
--全局(配合 HGD_NO_CLEU=1)回调也不抛错. 有错即 @CLEUFAIL 并退出码 1.]
if os.getenv("HGD_FIRE_CLEU") == "1" then
	local fired, failed = 0, 0
	for _, f in ipairs(frames) do
		if f.__events and f.__events["COMBAT_LOG_EVENT_UNFILTERED"] and f.__scripts.OnEvent then
			fired = fired + 1
			local ok, err = pcall(f.__scripts.OnEvent, f, "COMBAT_LOG_EVENT_UNFILTERED")
			if not ok then
				failed = failed + 1
				print("@CLEUFAIL " .. tostring(err))
			end
		end
	end
	print("# cleu-frames=" .. fired .. " failed=" .. failed)
	if failed > 0 then os.exit(1) end
end

-- ================================================================ 专精枚举
local specs = {}
do
	-- 注册来源二选一: 基线直接写 HuaGuDuo.APLs; 统一版按 flavor 写进 HuaGuDuo.APLPool[flavor],
	-- 由 Loader 在装载末尾挂到 HuaGuDuo.APLs(L2 兜底再读一次池, 保证两个形态都能枚举)
	local sources = { HuaGuDuo.APLs }
	local poolName = (HuaGuDuo.flavor or profile):upper()
	local pool = HuaGuDuo.APLPool and HuaGuDuo.APLPool[poolName]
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

for _, s in ipairs(specs) do
	print("@REG " .. s.key)
	--[A8 回归(2026-12-30): HGD_DUMP_IDS=1 打印该专精 ActionList 的"行ID=行内容"清单.
	--行 ID 是自增的, 只有把"ID→哪个单位/哪个技能"一起打出来才能看出分配顺序;
	--两个独立进程各跑一次再 diff, 就能证明"行 ID 固定顺序"(旧写法 pairs(S) 每次进程都不同)]
	if os.getenv("HGD_DUMP_IDS") == "1" then
		local ids = {}
		for _, row in ipairs(type(s.apl.ActionList) == "table" and s.apl.ActionList or {}) do
			ids[#ids + 1] = tostring(row[1]) .. "=" .. tostring(row[3])
		end
		print("@IDS " .. s.key .. " " .. table.concat(ids, "|"))
	end
end

if os.getenv("APL_DEBUG") then
	for _, s in ipairs(specs) do
		local n = type(s.apl.ActionList) == "table" and #s.apl.ActionList or -1
		local first = n > 0 and tostring(s.apl.ActionList[1][1]) or "-"
		local last = n > 0 and tostring(s.apl.ActionList[n][1]) or "-"
		print(string.format("@ACTIONS %s n=%d first=%s last=%s", s.key, n, first, last))
	end
end

-- ================================================================ 节拍
-- 每个专精都从同一份基础状态出发; 节拍里改状态 + 发事件, 覆盖:
--   稳态 / 冷却中 / 资源低 / 多目标 / 斩杀 / 光环到期 / 移动 / 读条 / 引导 /
--   首领开怪与结束 / 法术命中 / 换目标 / 进战斗 / 出战斗 / 冷却转好(切换时机) / 目标死亡
local TICKS = {
	function()
		S.cd = {}
	end,
	function()
		S.cd = { [S.focusID or 133] = { S.now - 1, 6, 1 } }
		S.hashaste = 15
	end,
	function()
		S.power[0], S.power[1], S.power[3] = 20, 15, 20
		S.targetHp = 25
	end,
	function()
		S.nameplates = 3
		S.targetHp = 60
		S.power[0] = 150
	end,
	function()
		S.nameplates = 6
	end,
	function()
		S.targetHp = 5
		S.nameplates = 0
	end,
	function()
		S.buffs = {}
		S.debuffs = {}
	end,
	function()
		S.moving = true
	end,
	function()
		S.moving = false
		S.casting = { name = "寒冰箭", id = 116, startMS = 0, endMS = 2500 }
	end,
	function()
		S.casting = nil
		S.channel = { name = "奥术飞弹", id = 5143, startMS = 0, endMS = 4000 }
	end,
	function()
		S.channel = nil
		fire("ENCOUNTER_START", 1, "测试首领", 3, 10, 0)
		S.encounter, S.bossLevel = true, true
	end,
	function()
		fireSpellcastSucceeded(116, "寒冰箭")
		S.targetHp = 45
	end,
	function()
		fire("PLAYER_TARGET_CHANGED")
		S.target.guid = "TGT-2"
	end,
	function()
		fire("ENCOUNTER_END", 1, "测试首领", 3, 10, 1)
		S.encounter, S.bossLevel = false, false
		S.cd = {}
	end,
	function()
		fire("PLAYER_REGEN_DISABLED")
		S.combat = true
	end,
	function()
		fire("PLAYER_REGEN_ENABLED")
		S.combat = false
	end,
	function()
		-- 跨战斗后冷却全部转好: 检验"推荐切换时机"
		S.cd = {}
		S.charges = {}
		S.combat = true
		S.target.exists, S.target.dead = true, false
		S.targetHp = 80
		fire("PLAYER_TARGET_CHANGED")
		fireSpellcastSucceeded(133, "火球术")
	end,
	function()
		S.target.dead = true
		S.target.exists = true
	end,
}

local ERR = 0
local function seedAuras(apl)
	local ids = {}
	local seen = {}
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
	-- 只取前 6 个技能 ID 作为"玩家身上 buff + 目标身上 debuff"的样本,
	-- 目的不是还原真实战斗, 而是让每一拍都能走遍 hasBuff/debuffRemain 分支
	local buffs, debuffs = {}, {}
	for i = 1, math.min(#ids, 6) do
		local id = ids[i]
		buffs[i] = { sid = id, count = 1 + (i % 3), remain = 4 + i, src = "player" }
		debuffs[i] = { sid = id, count = 1, remain = 3 + i, dtype = "Magic", src = "player" }
	end
	S.buffs = buffs
	S.debuffs = debuffs
end

--[稳定性回归(2026-12-30): HGD_TICKS=N 让每个专精跑满 N 拍(循环使用上面的 18 个节拍,
--状态跨轮延续). 默认不设 = 只跑一轮 18 拍, 输出与旧版逐字节一致.
--用途: 3000 拍稳定性(泰坦 30 专精 × 100 拍 = 3000)与"同输入两进程重放一致".
local beatsPerSpec = tonumber(os.getenv("HGD_TICKS") or "") or #TICKS

for _, s in ipairs(specs) do
	resetState()
	S.focusID = 133
	seedAuras(s.apl)
	local keyTag = s.key:gsub(":", "_")
	for ti = 1, beatsPerSpec do
		S.now = 1000 + ti * 0.25
		TICKS[((ti - 1) % #TICKS) + 1]()
		Engine.beginFrame()
		local ok, res = pcall(s.apl.Callback, s.apl)
		if not ok then
			ERR = ERR + 1
			print("@ERR " .. s.key .. " " .. string.format("%02d", ti) .. " " .. tostring(res))
		else
			local out
			if type(res) == "number" then
				out = string.format("%.0f", res)
			elseif res == nil then
				out = "nil"
			else
				out = tostring(res)
			end
			print("@TICK " .. s.key .. " " .. string.format("%02d", ti) .. " " .. out)
		end
	end
end

print("# specs=" .. #specs .. " ticks=" .. #TICKS .. " errors=" .. ERR)
if ERR > 0 or failures > 0 then
	os.exit(1)
end
