--[[
tools/isolation_fix_test.lua  版本隔离修复(A01/A03/A04 数据面)离线用例

用途: 在没有游戏的机器上验证"按 flavor 分键的治疗技能表"与"未识别客户端兜底日志":
  A01  治疗登记: TBC 五个治疗专精的治疗技能够命中 isTargetBeingHealed;
                  Titan/MoP 的 24 条与迁移前完全一致(行为不变); Vanilla 空表不报错;
                  负向对照(HGD_NO_HEAL_REG=1 不加载 Data/HealSpells.lua)必须复现恒 false。
  A03  未知客户端: COMPAT_PROFILE=unknown 时 PoolName 回落 TITAN, 只打一条日志, 不崩。
  A04  设置门控的 flavor/caps 判定由 tools/ui_smoke.lua §13 覆盖(需要完整 UI 桩), 本文件不重复。

用法:
  COMPAT_PROFILE=titan|mop|tbc|vanilla|unknown lua tools/isolation_fix_test.lua
  COMPAT_PROFILE=tbc HGD_NO_HEAL_REG=1 lua tools/isolation_fix_test.lua   # A01 负向对照

退出码: 0 全部断言通过; 1 有失败; 2 环境/档位错误。
仅用 Lua 5.1/5.4 共同语法子集(与 compat_smoke/apl_ticks 同口径)。
]]

local profile = os.getenv("COMPAT_PROFILE") or "tbc"
local noReg = os.getenv("HGD_NO_HEAL_REG") == "1"
local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\]isolation_fix_test%.lua$") or "."

local pass, fail = 0, 0
local function ok(cond, msg)
	if cond then pass = pass + 1 else fail = fail + 1 print("  FAIL " .. msg) end
end
local function eq(got, want, msg)
	ok(got == want, string.format("%s (得到 %s, 期望 %s)", msg, tostring(got), tostring(want)))
end

-- ================================================================ 桩
local NOW = 1000
local frames = {}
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
	function f:CreateTexture() return self end
	function f:SetAllPoints() end
	function f:SetPoint() end
	function f:SetSize() end
	setmetatable(f, { __index = function() return function() end end })
	frames[#frames + 1] = f
	return f
end

local function installCommon()
	GetTime = function() return NOW end
	InCombatLockdown = function() return false end
	CreateFrame = function() return newFrame() end
	UIParent = newFrame()
	wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
	bit = { band = function() return 0 end, bor = function() return 0 end, bnot = function(a) return a end }
	BOOKTYPE_SPELL = "spell"
	COMBATLOG_OBJECT_AFFILIATION_MASK = 0xF
	COMBATLOG_OBJECT_AFFILIATION_PARTY = 0x1
	COMBATLOG_OBJECT_AFFILIATION_RAID = 0x2
	UISpecialFrames = {}

	UnitExists = function() return true end
	UnitHealth = function() return 60 end
	UnitHealthMax = function() return 100 end
	UnitGUID = function(u)
		if u == "player" then return "PLAYER-1" end
		if u == "party1" then return "PTY-1" end
		return "TGT-1"
	end
	UnitName = function(u) return tostring(u) end
	UnitClass = function() return "Priest", "PRIEST" end
	UnitClassBase = function() return "PRIEST" end
	UnitLevel = function() return 70 end
	UnitPower = function() return 100 end
	UnitPowerMax = function() return 100 end
	UnitIsDead = function() return false end
	UnitIsDeadOrGhost = function() return false end
	UnitIsConnected = function() return true end
	UnitIsFriend = function() return true end
	UnitIsUnit = function(a, b) return a == b end
	UnitIsPlayer = function() return true end
	UnitIsEnemy = function() return false end
	UnitCanAttack = function() return false end
	UnitAffectingCombat = function() return true end
	UnitInRange = function() return true end
	UnitCastingInfo = function() return nil end
	UnitChannelInfo = function() return nil end
	UnitBuff = function() return nil end
	UnitDebuff = function() return nil end
	UnitAura = nil

	IsSpellKnown = function() return true end
	GetSpellInfo = function(id)
		return "法术" .. tostring(id), "Interface\\Icons\\INV_Misc_QuestionMark", 2500, 0, 40, tonumber(id)
	end
	GetSpellTexture = function() return "Interface\\Icons\\INV_Misc_QuestionMark" end
	GetSpellCooldown = function() return 0, 0, 1 end
	GetSpellCharges = nil
	GetItemCount = function() return 0 end
	GetItemInfo = function() return nil end
	GetInventoryItemCooldown = function() return 0, 0, 1 end
	GetInventoryItemID = function() return nil end
	GetInventoryItemTexture = function() return nil end
	IsSpellInRange = function() return 1 end
	IsUsableSpell = function() return true end
	GetSpellPowerCost = function() return {} end
	GetCVar = function() return "400" end

	GetNumTalentTabs = function() return 3 end
	GetTalentTabInfo = function(tab)
		local names = { "戒律", "神圣", "暗影" }
		return 100 + tab, names[tab] or "", "desc", "icon", 10
	end
	GetNumTalents = function() return 0 end
	GetTalentInfo = function() return nil end
	GetActiveTalentGroup = function() return 1 end
	GetSpecialization = function() return 1 end
	GetSpecializationInfo = function() return 100, "戒律" end
	GetNumSpecGroups = function() return 1 end

	IsInRaid = function() return false end
	IsInGroup = function() return true end
	GetNumRaidMembers = function() return 0 end
	GetNumPartyMembers = function() return 1 end
	IsEncounterInProgress = function() return false end
	CombatLogGetCurrentEventInfo = nil

	C_Spell = nil
	C_UnitAuras = nil
	C_SpecializationInfo = nil
	C_Container = nil
	C_Item = nil
end

local PROFILES = {}
PROFILES.titan = function()
	installCommon()
	WOW_PROJECT_ID = 11
	GetBuildInfo = function() return "3.80.2", "38002", "Nov 2025", 38002 end
end
PROFILES.mop = function()
	installCommon()
	WOW_PROJECT_ID = 19
	GetBuildInfo = function() return "5.5.4", "50504", "Dec 2025", 50504 end
end
PROFILES.tbc = function()
	installCommon()
	WOW_PROJECT_ID = 5
	GetBuildInfo = function() return "2.5.6", "20506", "Jan 2026", 20506 end
end
PROFILES.vanilla = function()
	installCommon()
	WOW_PROJECT_ID = 2
	GetBuildInfo = function() return "1.15.9", "11509", "Dec 2025", 11509 end
	GetNumTalentTabs = nil
	GetTalentTabInfo = nil
	GetActiveTalentGroup = nil
end
PROFILES.unknown = function()
	installCommon()
	WOW_PROJECT_ID = nil
	-- 未知 Interface 号 + 无 PROJECT_ID: 兼容层必须落到 UNKNOWN, 不猜端
	GetBuildInfo = function() return "0.0.0", "0", "", 0 end
end

local setup = PROFILES[profile]
if not setup then
	print("未知档位: " .. tostring(profile) .. "（可选 titan/mop/tbc/vanilla/unknown）")
	os.exit(2)
end
setup()

-- ================================================================ 装载
local function loadFile(rel)
	local chunk, err = loadfile(here .. "/" .. rel)
	if not chunk then
		print("加载 " .. rel .. " 失败: " .. tostring(err))
		os.exit(2)
	end
	local okk, e = pcall(chunk)
	if not okk then
		print("执行 " .. rel .. " 失败: " .. tostring(e))
		os.exit(2)
	end
end

-- 未知档位: 先把 print 接管, 才能抓到 APL_Loader 加载期那条一次性日志
local logs = {}
local realPrint = print
if profile == "unknown" then
	print = function(...)
		local parts = {}
		for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
		logs[#logs + 1] = table.concat(parts, " ")
	end
end

loadFile("Core/Compat.lua")
loadFile("Core/APLEnv.lua")
loadFile("Core/Engine.lua")
if not noReg then loadFile("Data/HealSpells.lua") end

local Compat = HuaGuDuo and HuaGuDuo.Compat
local Engine = HuaGuDuo and HuaGuDuo.Engine
if not (Compat and Engine) then
	if profile == "unknown" then print = realPrint end
	print("Compat/Engine 未导出")
	os.exit(2)
end

if profile == "unknown" then
	loadFile("APL/APL_Loader.lua")
end
if profile == "unknown" then print = realPrint end

-- ================================================================ 断言
local HS = HuaGuDuo.HealSpells
local APLLoader = HuaGuDuo.APLLoader

-- 基线泰坦 24 条(迁移前 Core/Engine.lua 的 HEAL_SPELL_BASE, 只用于"行为不变"对拍)
local BASE24 = {
	48441, 53251, 18562, 50464, 48443, 48378, 48451,
	48782, 48785, 53563,
	55459, 49284, 61301, 16188,
	48066, 53007, 48071, 48113, 48174, 48078, 48069, 48073, 48072, 47788,
}

local function sameList(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then return false end
	if #a ~= #b then return false end
	for i = 1, #a do if a[i] ~= b[i] then return false end end
	return true
end

-- 触发一次"队伍成员开始施放治疗"的战斗日志; 返回 isTargetBeingHealed(PTY-1)
local function fireHealCast(spellId, destGuid)
	local f
	for i = 1, #frames do
		if frames[i].__events and frames[i].__events["COMBAT_LOG_EVENT_UNFILTERED"] then f = frames[i] end
	end
	if not f then return nil, "未注册 COMBAT_LOG_EVENT_UNFILTERED" end
	local h = f.__scripts and f.__scripts["OnEvent"]
	if not h then return nil, "OnEvent 未设置" end
	-- OnEvent(self, event, timestamp, subevent, hideCaster, sourceGUID, sourceName, sourceFlags,
	--         sourceRaidFlags, destGUID, destName, destFlags, destRaidFlags, spellId, ...)
	h(f, "COMBAT_LOG_EVENT_UNFILTERED", NOW, "SPELL_CAST_START", false,
		"HEALER-1", "队友", 0, 0, destGuid or "PTY-1", "目标", nil, nil, spellId)
	return Engine.isTargetBeingHealed(destGuid or "PTY-1")
end

if noReg then
	-- ============================================================ A01 负向对照
	ok(HS == nil, "负向: 未加载 Data/HealSpells.lua 时治疗表不存在")
	eq(Engine.isHealSpellRegistered(25222), false, "负向: TBC 恢复 未登记")
	Engine.healWatchActive = true
	Engine.enableHealWatch()
	local got, err = fireHealCast(25222)
	if got == nil then
		ok(false, "负向: 战斗日志监听不可用 " .. tostring(err))
	else
		eq(got, false, "负向: 去掉注册后 isTargetBeingHealed 复现恒 false")
	end
	print(string.format("@NEGCTRL profile=%s 未注册 结果=%s", profile, tostring(got)))
elseif profile == "tbc" then
	-- ============================================================ A01 TBC 命中
	ok(HS ~= nil, "TBC: Data/HealSpells 已导出")
	eq(HS.lastFlavor, "TBC", "TBC: 加载期按本端 flavor 登记")
	ok(HS.Count("TBC") >= 31, "TBC: 治疗表条数 ≥31(实际 " .. tostring(HS.Count("TBC")) .. ")")
	eq(HS.Count("tbc"), HS.Count("TBC"), "TBC: 小写 flavor 键与文档/TOC 写法同口径")
	-- 五个治疗专精各取代表技能(ID 见 Data/HealSpells.lua 的逐条来源注释)
	local reps = {
		{ "戒律牧", 25218 }, { "戒律牧", 25222 }, { "戒律牧", 25235 }, { "戒律牧", 25213 },
		{ "神圣牧", 34866 }, { "神圣牧", 33076 }, { "神圣牧", 25437 },
		{ "神圣骑", 27136 }, { "神圣骑", 27137 }, { "神圣骑", 33072 }, { "神圣骑", 27154 },
		{ "恢复德", 26979 }, { "恢复德", 26982 }, { "恢复德", 26980 }, { "恢复德", 33763 },
		{ "恢复德", 18562 }, { "恢复德", 26983 },
		{ "恢复萨", 25396 }, { "恢复萨", 25420 }, { "恢复萨", 25423 }, { "恢复萨", 25567 },
	}
	for _, it in ipairs(reps) do
		eq(Engine.isHealSpellRegistered(it[2]), true, "TBC: " .. it[1] .. " 技能 " .. it[2] .. " 已登记")
	end
	-- 降级 rank 也必须登记(低蓝时会实际施放, 不登记就漏判)
	for _, id in ipairs({ 10963, 2060, 25292, 19943, 10396, 10468 }) do
		eq(Engine.isHealSpellRegistered(id), true, "TBC: 降级 rank " .. id .. " 已登记")
	end
	-- 端到端: 队友开始读条"恢复" → 目标在 2.4s 内视为正在被治疗
	Engine.healWatchActive = true
	Engine.enableHealWatch()
	local got = fireHealCast(25222)
	eq(got, true, "TBC: 治疗读条命中 isTargetBeingHealed(恢复 25222)")
	NOW = NOW + 10
	eq(Engine.isTargetBeingHealed("PTY-1"), false, "TBC: watch 到期后回落 false")
elseif profile == "titan" or profile == "mop" then
	-- ============================================================ A01 Titan/MoP 行为不变
	local want = (profile == "titan") and "TITAN" or "MOP"
	ok(HS ~= nil, want .. ": Data/HealSpells 已导出")
	eq(HS.lastFlavor, want, want .. ": 加载期按本端 flavor 登记")
	ok(sameList(HS.BY_FLAVOR[want], BASE24), want .. ": 24 条与迁移前逐条一致(顺序/数值)")
	for i = 1, #BASE24 do
		eq(Engine.isHealSpellRegistered(BASE24[i]), true, want .. ": 基线技能 " .. BASE24[i] .. " 仍登记")
	end
	Engine.healWatchActive = true
	Engine.enableHealWatch()
	eq(fireHealCast(48071), true, want .. ": 快速治疗 48071 仍能命中")
elseif profile == "vanilla" then
	-- ============================================================ A01 Vanilla 空表不报错
	ok(HS ~= nil, "Vanilla: Data/HealSpells 已导出")
	eq(HS.lastFlavor, "VANILLA", "Vanilla: 按本端 flavor 登记")
	eq(HS.Count("VANILLA"), 0, "Vanilla: 治疗表为空(无治疗 APL)")
	eq(HS.lastCount, 0, "Vanilla: 登记条数 0")
	Engine.healWatchActive = true
	Engine.enableHealWatch()
	eq(fireHealCast(25222), false, "Vanilla: 未登记任何治疗 → isTargetBeingHealed false(不报错)")
elseif profile == "unknown" then
	-- ============================================================ A03 未知客户端
	eq(Compat.Flavor, "UNKNOWN", "未知端: Compat.Flavor = UNKNOWN")
	ok(Compat.FlavorLabel():find("未知客户端", 1, true) ~= nil, "未知端: 版本标签含「未知客户端」")
	ok(APLLoader ~= nil, "未知端: APL_Loader 已加载(不崩)")
	local pool = APLLoader.PoolName()
	eq(pool, "TITAN", "未知端: PoolName 回落 TITAN")
	eq(APLLoader.PoolName(), "TITAN", "未知端: 再次调用仍返回 TITAN")
	eq(APLLoader.UnknownFlavor(), "UNKNOWN", "未知端: UnknownFlavor() 记录原 flavor")
	local hit = 0
	for _, line in ipairs(logs) do
		if line:find("未识别客户端", 1, true) then hit = hit + 1 end
	end
	eq(hit, 1, "未知端: 一次性日志只打 1 条")
	print(string.format("@UNKNOWN 日志条数=%d 池=%s 标签=%s", hit, pool, Compat.FlavorLabel()))
end

print(string.format("结果: %d 通过, %d 失败", pass, fail))
if fail > 0 then os.exit(1) end
