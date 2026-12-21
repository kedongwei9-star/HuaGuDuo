-- ============================================================
-- HGD_Expansion.lua  —— 版本适配层（燃烧的远征周年服 2.5.x）
-- TOC 最早期加载；职责：
--   1) 版本/接口号探测（GetBuildInfo 第4位 = TOC Interface）
--   2) 缺失全局 API 的优雅降级（只在原 API 为 nil 时补，绝不覆盖客户端实现）
--   3) 光环 / 法术信息 / 冷却 / 遭遇战 / 天赋树 的统一读取口
--   4) TBC 与 3.3.5 内核的差异集中处理（CLEU 无 payload、连击点在目标身上、
--      BOSS 判定阈值、急速来源、昏迷/仇恨等）
-- 设计原则：任何 API 调用前先判存在；适配层自身不得因缺 API 而报错。
-- ============================================================
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.Expansion then return HuaGuDuo.Expansion end

local HGD = {}
HuaGuDuo.Expansion = HGD

-- ------------------------------------------------------------------
-- 1. 版本探测
-- ------------------------------------------------------------------
local ver, build, buildDate, tocVersion = GetBuildInfo()
HGD.version = ver or "?"
HGD.build = build or 0
HGD.buildDate = buildDate or ""
HGD.interface = tonumber(tocVersion) or 20506
-- 燃烧的远征客户端接口号区间 2xxxx；时光服/巫妖王为 3xxxx
HGD.isTBC = (HGD.interface >= 20000 and HGD.interface < 30000)
HGD.isWrath = (HGD.interface >= 30000 and HGD.interface < 40000)
-- 现代引擎（2.5.x 周年服是"现代框架 + TBC 数据"，并非 2007 年旧客户端）
HGD.isModern = (HGD.interface >= 20000)
HGD.EXPANSION_NAME = HGD.isTBC and "燃烧的远征周年服 2.5.x" or ("客户端 " .. tostring(ver))

HGD.Events = HGD.Events or {}
function HGD.Fire(name, ...)
	local fns = HGD.Events[name]
	if not fns then return end
	for i = 1, #fns do
		local ok, err = pcall(fns[i], ...)
		if not ok then
			-- 适配层回调报错不冒泡到游戏事件链
			if HuaGuDuo.DebugPrint then HuaGuDuo.DebugPrint("HGD_Expansion callback error: " .. tostring(err)) end
		end
	end
end
function HGD.On(name, fn)
	if type(fn) ~= "function" then return end
	HGD.Events[name] = HGD.Events[name] or {}
	table.insert(HGD.Events[name], fn)
end

-- ------------------------------------------------------------------
-- 2. 全局 API 兜底（仅当客户端未提供该全局时安装）
-- ------------------------------------------------------------------
local function hasGlobal(name)
	return type(rawget(_G, name)) == "function"
end

-- 2.1 法术信息：C_Spell.GetSpellInfo -> 经典多返回值布局
-- 布局与旧客户端一致：#1 名称 #2 副标题(现代无) #3 图标 #4 施法时间(ms)
-- #5 最小距离 #6 最大距离 #7 spellID
if not hasGlobal("GetSpellInfo") and C_Spell and C_Spell.GetSpellInfo then
	GetSpellInfo = function(spellIdentifier)
		local info = C_Spell.GetSpellInfo(spellIdentifier)
		if not info then return nil end
		return info.name, nil, info.iconID, info.castTime, info.minRange, info.maxRange, info.spellID
	end
end

if not hasGlobal("GetSpellTexture") and C_Spell and C_Spell.GetSpellTexture then
	GetSpellTexture = function(spellIdentifier)
		local icon = C_Spell.GetSpellTexture(spellIdentifier)
		return icon
	end
end

if not hasGlobal("GetSpellLink") and C_Spell and C_Spell.GetSpellLink then
	GetSpellLink = function(spellIdentifier)
		return C_Spell.GetSpellLink(spellIdentifier)
	end
end

-- 2.2 冷却：#1 start #2 duration #3 enabled(1/0)，与 Engine.getSpellCD 的旧路径口径一致
if not hasGlobal("GetSpellCooldown") and C_Spell and C_Spell.GetSpellCooldown then
	GetSpellCooldown = function(spellIdentifier)
		local cd = C_Spell.GetSpellCooldown(spellIdentifier)
		if not cd then return 0, 0, 0 end
		return cd.startTime or 0, cd.duration or 0, (cd.isEnabled and 1 or 0)
	end
end

-- 2.3 充能（TBC 绝大多数技能无充能，缺失即视为无充能）
if not hasGlobal("GetSpellCharges") and C_Spell and C_Spell.GetSpellCharges then
	GetSpellCharges = function(spellIdentifier)
		local info = C_Spell.GetSpellCharges(spellIdentifier)
		if not info then return nil end
		return info.currentCharges, info.maxCharges, info.cooldownStartTime, info.cooldownDuration
	end
end

-- 2.4 战斗日志：现代客户端 COMBAT_LOG_EVENT_UNFILTERED 无 payload
-- 权威实现是 C_CombatLog.GetCurrentEventInfo（Blizzard_CombatLog 自用）
if not hasGlobal("CombatLogGetCurrentEventInfo") and C_CombatLog and C_CombatLog.GetCurrentEventInfo then
	CombatLogGetCurrentEventInfo = function()
		return C_CombatLog.GetCurrentEventInfo()
	end
end

-- 2.5 光环：Deprecated_2_5_5.lua 只有在 CVar loadDeprecationFallbacks 开启时才定义
-- UnitAura/UnitBuff/UnitDebuff；未开启时补现代实现（布局与旧布局关键位一致）
local function auraUnpack(data)
	if not data then return nil end
	if AuraUtil and AuraUtil.UnpackAuraData then
		return AuraUtil.UnpackAuraData(data)
	end
	return data.name, data.icon, data.applications, data.dispelName, data.duration,
		data.expirationTime, data.sourceUnit, data.isStealable, data.nameplateShowPersonal,
		data.spellId, data.canApplyAura, data.isBossAura, data.isFromPlayerOrPlayerPet,
		data.nameplateShowAll, data.timeMod
end

local function auraByIndex(unit, index, filter, isDebuff)
	if not C_UnitAuras then return nil end
	local getter
	if isDebuff then
		getter = C_UnitAuras.GetDebuffDataByIndex or C_UnitAuras.GetAuraDataByIndex
	else
		getter = C_UnitAuras.GetBuffDataByIndex or C_UnitAuras.GetAuraDataByIndex
	end
	if not getter then return nil end
	local ok, data = pcall(getter, unit, index, filter)
	if not ok or not data then return nil end
	return auraUnpack(data)
end

if not hasGlobal("UnitBuff") then
	UnitBuff = function(unit, index, filter)
		return auraByIndex(unit, index, filter, false)
	end
end
if not hasGlobal("UnitDebuff") then
	UnitDebuff = function(unit, index, filter)
		return auraByIndex(unit, index, filter, true)
	end
end
if not hasGlobal("UnitAura") then
	UnitAura = function(unit, index, filter)
		local isDebuff = false
		if type(filter) == "string" and filter:find("HARMFUL", 1, true) then isDebuff = true end
		return auraByIndex(unit, index, filter, isDebuff)
	end
end

-- 原始光环数据（含 dispelName 等完整字段），供驱散判定使用
function HGD.GetAuraData(unit, index, filter, isDebuff)
	return auraByIndex(unit, index, filter, isDebuff)
end

-- 2.6 急速：TBC 无 GetHaste 全局；用近战/远程/法术急速百分比取最大
if not hasGlobal("GetHaste") then
	GetHaste = function()
		if hasGlobal("GetMeleeHaste") then
			local ok, v = pcall(GetMeleeHaste)
			if ok and type(v) == "number" then return v end
		end
		if hasGlobal("GetCombatRatingBonus") then
			local ids = {}
			if CR_HASTE_MELEE then ids[#ids + 1] = CR_HASTE_MELEE end
			if CR_HASTE_RANGED then ids[#ids + 1] = CR_HASTE_RANGED end
			if CR_HASTE_SPELL then ids[#ids + 1] = CR_HASTE_SPELL end
			local best = 0
			for i = 1, #ids do
				local ok, v = pcall(GetCombatRatingBonus, ids[i])
				if ok and type(v) == "number" and v > best then best = v end
			end
			return best
		end
		return 0
	end
end

-- 2.7 遭遇战：IsEncounterInProgress 在新客户端是 Deprecated 包装
if not hasGlobal("IsEncounterInProgress") and C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress then
	IsEncounterInProgress = function()
		return C_InstanceEncounter.IsEncounterInProgress()
	end
end

-- 2.8 天赋双系：TBC 有双天赋，但无 WotLK 专精系统
if not hasGlobal("GetActiveTalentGroup") and C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
	GetActiveTalentGroup = function()
		return C_SpecializationInfo.GetActiveSpecGroup(false, false)
	end
end

-- ------------------------------------------------------------------
-- 3. 统一读取口
-- ------------------------------------------------------------------
-- 3.1 战斗日志字段（TBC 现代客户端）
-- CLEU 字段位置：1 时间戳 | 2 子事件 | 3 隐藏 | 4 来源GUID | 5 来源名 | 6 来源旗标
-- 7 来源Raid旗标 | 8 目标GUID | 9 目标名 | 10 目标旗标 | 11 目标Raid旗标
-- 12 spellID | 13 spellName | 14 spellSchool
local cleuAvailable = hasGlobal("CombatLogGetCurrentEventInfo")
function HGD.HasCLEU() return cleuAvailable end
function HGD.GetCLEU()
	if not cleuAvailable then return nil end
	return CombatLogGetCurrentEventInfo()
end

-- 3.2 光环读取（统一 10 值布局）
function HGD.GetAura(unit, index, filter, isDebuff)
	if not unit or not index then return nil end
	return auraByIndex(unit, index, filter, isDebuff)
end

-- 按技能ID/名称查找光环，返回 剩余秒数, 层数（无则 nil）
function HGD.FindAura(unit, auraID, filter, isDebuff)
	if not UnitExists(unit) or not auraID then return nil end
	local wantPlayer = filter and (filter:find("PLAYER", 1, true) ~= nil)
	local wantName = nil
	if type(auraID) == "string" then wantName = auraID:gsub("%s+", "") end
	local index = 1
	while index <= 200 do
		local name, _, count, _, duration, expirationTime, source, _, _, spellID =
			auraByIndex(unit, index, filter, isDebuff)
		if not name then break end
		local hit = false
		if type(auraID) == "number" then
			hit = (spellID and spellID == auraID)
		else
			hit = (wantName and name:gsub("%s+", "") == wantName)
		end
		if hit then
			local srcOK = (not wantPlayer) or (not source) or UnitIsUnit("player", source)
			if srcOK then
				local cnt = tonumber(count) or 1
				if cnt <= 0 then cnt = 1 end
				if not duration or duration == 0 then return 999, cnt end
				local exp = tonumber(expirationTime)
				if exp and exp > 1 then
					local remain = exp - GetTime()
					return remain > 0 and remain or 0, cnt
				end
				return 999, cnt
			end
		end
		index = index + 1
	end
	return nil
end

-- 3.3 法术信息与冷却（统一封装，便于 APL 沙箱复用）
function HGD.GetSpellInfo(spellIdentifier)
	local ok, a, b, c, d, e, f, g = pcall(GetSpellInfo, spellIdentifier)
	if not ok then return nil end
	return a, b, c, d, e, f, g
end

function HGD.GetSpellName(spellIdentifier)
	local name = HGD.GetSpellInfo(spellIdentifier)
	return name
end

function HGD.GetSpellCD(spellIdentifier)
	if spellIdentifier == nil then return 0 end
	if C_Spell and C_Spell.GetSpellCooldown then
		local ok, cd = pcall(C_Spell.GetSpellCooldown, spellIdentifier)
		if ok and cd then
			local startT, dur = cd.startTime or 0, cd.duration or 0
			if dur > 0 and dur < 604800 and startT > 0 then
				local remain = dur - (GetTime() - startT)
				if remain > 0 then return remain end
			end
			return 0
		end
	end
	local ok, s, d = pcall(GetSpellCooldown, spellIdentifier)
	if ok and s and d and d > 0 and d < 604800 then
		local remain = d - (GetTime() - s)
		if remain > 0 then return remain end
	end
	return 0
end

-- 3.4 全局冷却（TBC 基础 1.5s，急速下限 1.0s；非法术书可查时的通用值）
function HGD.GetBaseGCD()
	local haste = HGD.GetHastePercent() or 0
	local gcd = 1.5 / (1 + haste / 100)
	if gcd < 1.0 then gcd = 1.0 end
	return gcd
end

-- 3.5 属性（带兜底）
function HGD.GetHastePercent()
	if hasGlobal("GetHaste") then
		local ok, v = pcall(GetHaste)
		if ok and type(v) == "number" then return v end
	end
	return 0
end

function HGD.GetCritPercent()
	if hasGlobal("GetCritChance") then
		local ok, v = pcall(GetCritChance)
		if ok and type(v) == "number" then return v end
	end
	if hasGlobal("GetSpellCritChance") then
		local ok, v = pcall(GetSpellCritChance, 1)
		if ok and type(v) == "number" then return v end
	end
	return 5
end

function HGD.GetSpellPower()
	if hasGlobal("GetSpellBonusDamage") then
		local ok, v = pcall(GetSpellBonusDamage, 6)
		if ok and type(v) == "number" then return v end
	end
	return 0
end

-- 3.6 连击点：TBC 连击点挂在"目标"上，不是玩家的 COMBO_POINTS 能量
function HGD.GetComboPoints()
	if hasGlobal("GetComboPoints") then
		local ok, pts = pcall(GetComboPoints, "player", "target")
		if ok and type(pts) == "number" then return pts end
	end
	if UnitPower and Enum and Enum.PowerType and Enum.PowerType.ComboPoints then
		local ok, pts = pcall(UnitPower, "player", Enum.PowerType.ComboPoints)
		if ok and type(pts) == "number" then return pts end
	end
	return 0
end

-- 3.7 仇恨/威胁（TBC 坦克与高仇恨职业需要）
-- 返回 威胁百分比, 仇恨状态(0..3), 是否正在坦
function HGD.GetThreat(unit)
	unit = unit or "target"
	if not UnitExists(unit) then return 0, 0, false end
	if hasGlobal("UnitDetailedThreatSituation") then
		local ok, isTanking, status, pct = pcall(UnitDetailedThreatSituation, "player", unit)
		if ok then
			return pct or 0, status or 0, isTanking and true or false
		end
	end
	if hasGlobal("UnitThreatSituation") then
		local ok, status = pcall(UnitThreatSituation, "player", unit)
		if ok then return 0, status or 0, (status == 3) end
	end
	return 0, 0, false
end

-- 3.8 副本与 BOSS 判定
-- 关键：TBC 玩家等级上限 70，副本 BOSS 为 71~73 级精英；时光服用 >80 的阈值在 TBC 恒假
function HGD.IsInInstance()
	if hasGlobal("IsInInstance") then
		local ok, inInstance, instanceType = pcall(IsInInstance)
		if ok then return inInstance and true or false, instanceType or "none" end
	end
	return false, "none"
end

function HGD.IsEncounterInProgress()
	if hasGlobal("IsEncounterInProgress") then
		local ok, v = pcall(IsEncounterInProgress)
		if ok then return v and true or false end
	end
	if C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress then
		local ok, v = pcall(C_InstanceEncounter.IsEncounterInProgress)
		if ok then return v and true or false end
	end
	return false
end

-- 目标是否按 BOSS 级处理（供爆发/长CD技能开关）
function HGD.IsBossUnit(unit)
	unit = unit or "target"
	if not UnitExists(unit) or UnitIsDead(unit) then return false end
	local lvl = UnitLevel and UnitLevel(unit)
	if lvl == -1 then return true end
	local cls
	if UnitClassification then
		local ok, c = pcall(UnitClassification, unit)
		if ok then cls = c end
	end
	if cls == "worldboss" then return true end
	local inInst, itype = HGD.IsInInstance()
	if inInst and (itype == "party" or itype == "raid") then
		if cls == "elite" or cls == "rareelite" or cls == "worldboss" then
			if lvl and lvl >= 71 then return true end
		end
		if HGD.IsEncounterInProgress() then return true end
	end
	return false
end

-- 兼容旧调用名
function HGD.InBossFight()
	return HGD.IsBossUnit("target") or (HGD.IsEncounterInProgress() and UnitExists("target"))
end

-- 3.9 天赋树读取（TBC：GetSpecializationInfo 返回 id, name, desc, icon, role, primaryStat, pointsSpent...）
-- 统一返回 名称, 已投入点数
function HGD.GetNumTalentTabs(group)
	if hasGlobal("GetNumTalentTabs") then
		local ok, n = pcall(GetNumTalentTabs, false, false)
		if ok and type(n) == "number" and n > 0 then return n end
	end
	return 3
end

function HGD.GetTalentTabInfo(tab, group)
	if not tab then return nil, 0 end
	if C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo then
		local ok, id, name, desc, icon, role, primaryStat, pointsSpent =
			pcall(C_SpecializationInfo.GetSpecializationInfo, tab, false, false, nil, nil, group or 1)
		if ok and type(name) == "string" and name ~= "" then
			return name, tonumber(pointsSpent) or 0
		end
	end
	-- 旧全局（若客户端提供）点数在 #5
	if hasGlobal("GetTalentTabInfo") then
		local ok, id, name, desc, icon, pointsSpent =
			pcall(GetTalentTabInfo, tab, false, false, group)
		if ok and type(name) == "string" and name ~= "" then
			return name, tonumber(pointsSpent) or 0
		end
	end
	return nil, 0
end

function HGD.GetActiveGroup()
	if C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
		local ok, g = pcall(C_SpecializationInfo.GetActiveSpecGroup)
		if ok and type(g) == "number" and g >= 1 then return g end
	end
	if hasGlobal("GetActiveTalentGroup") then
		local ok, g = pcall(GetActiveTalentGroup)
		if ok and type(g) == "number" and g >= 1 then return g end
	end
	return 1
end

-- ------------------------------------------------------------------
-- 4. 安全施放链路辅助
-- ------------------------------------------------------------------
function HGD.InCombatLockdown()
	if InCombatLockdown then
		local ok, v = pcall(InCombatLockdown)
		if ok then return v and true or false end
	end
	return false
end

-- 受保护调用统一包裹：返回 ok, 结果...
function HGD.SafeCall(fn, ...)
	if type(fn) ~= "function" then return false end
	local ok, a, b, c, d = pcall(fn, ...)
	if ok then return true, a, b, c, d end
	return false
end

-- TBC 无 SecureCmdItemParse；仅 SecureCmdOptionParse 可用（存在性核查）
function HGD.HasSecureCmdParse()
	return hasGlobal("SecureCmdOptionParse")
end

-- 3.3.5 内核对 UNIT_SPELLCAST_* 用旧签名(unit, spellName, rank, lineID, spellID)；
-- 现代客户端统一 (unit, castGUID, spellID)。统一解析函数，供 Executor 复用
function HGD.ParseUnitSpellcast(...)
	local unit, a, b, c, d = ...
	local spellID, token
	if type(d) == "number" then
		-- 旧版 3.3.5：(unit, spellName, rank, lineID, spellID)
		token, spellID = c, d
	elseif type(b) == "number" then
		-- 现代：(unit, castGUID(string), spellID(number))
		token, spellID = a, b
	else
		spellID = type(a) == "number" and a or nil
		token = (type(a) == "number") and nil or a
	end
	return unit, spellID, token
end

-- 3.10 版本能力位（供 UI/APL 查询，避免各处散落版本判断）
HGD.Capabilities = {
	modernAura = (C_UnitAuras ~= nil),
	modernCLEU = (cleuAvailable == true),
	spellCharges = (hasGlobal("GetSpellCharges") == true),
	bossLevelMinusOne = true,
	comboOnTarget = true,   -- TBC 连击点在目标
	talentBasedSpec = true, -- TBC 无 WotLK 专精系统
	dualTalent = true,      -- TBC 双天赋
	downranking = true,     -- TBC 分级法术
}

-- 版本摘要打印（仅调试开关打开时）
if HuaGuDuo.DebugEnabled then
	print(string.format("花咕朵[适配层] 客户端=%s build=%s Interface=%s 模式=%s",
		tostring(HGD.version), tostring(HGD.build), tostring(HGD.interface), HGD.EXPANSION_NAME))
end

return HGD
