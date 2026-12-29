--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  神圣圣骑士 Holy Paladin APL（燃烧的远征周年服 2.5.x）
  参考: wowsims/tbc paladin/holy 治疗优先级 + Wowhead TBC Holy Paladin（降级/法力断点）
        TBC 法术等级与ID见本机 TalentEmuX\Data\bcc.lua（bcc=TBC）
  核心: 圣光术主治疗 / 圣光闪现高效填充 / 神圣震击瞬发 / 圣疗术保命 / 清洁术驱散 /
        智慧圣印维持回蓝 + 审判智慧；治疗目标用 [@unit] 宏，不切当前目标。
  降级施法: 法力<25% 且缺口不大时切 圣光术(等级9)/圣光闪现(等级6)，已学才推荐，未学自动回最高rank。
  说明: TBC 无圣光道标、无圣洁护盾、无神圣恳求(WotLK 技能已全部移除)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_HolyPaladin then return HuaGuDuo.APL_HolyPaladin end

local Engine = HuaGuDuo.Engine
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

local config = {
	autoBurst = true,          -- 神启/饰品(群体掉血时)
	autoCleanse = true,        -- 清洁术驱散魔法/疾病/毒药
	autoSeal = true,           -- 智慧圣印维持
	autoBlessing = true,       -- 智慧祝福维持
	autoJudgement = true,      -- 审判智慧(目标敌对时)
	autoLayOnHands = true,     -- 圣疗术保命
	holyLightPct = 55,         -- 圣光术: 目标低于该血量
	flashPct = 82,             -- 圣光闪现: 目标低于该血量
	shockPct = 45,             -- 神圣震击: 目标低于该血量(瞬发)
	layOnHandsPct = 15,        -- 圣疗术: 目标低于该血量
	burstPct = 60,             -- 神启: 最低血量低于该值且受伤>=3人
}

local HGDParam = { config = config }

-- TBC 满级/降级 rank 技能ID（仅作 ActionList key；实际检测走名称桥）
local Spell = {
	HolyLight = 27136,       -- r11
	HolyLightR9 = 25292,     -- r9（lvl60，降级）
	FlashOfLight = 27137,    -- r7
	FlashOfLightR6 = 19943,  -- r6（lvl58，降级）
	HolyShock = 33072,       -- r5
	LayOnHands = 27154,
	Cleanse = 4987,
	SealOfWisdom = 27166,
	BlessingOfWisdom = 27142,
	Judgement = 20271,
	DivineFavor = 20216,     -- 神恩术
	DivineIllumination = 31842, -- 神启
	DivineProtection = 5573,
}

local SName = {
	HolyLight = "圣光术",
	HolyLightR9 = "圣光术(等级 9)",
	FlashOfLight = "圣光闪现",
	FlashOfLightR6 = "圣光闪现(等级 6)",
	HolyShock = "神圣震击",
	LayOnHands = "圣疗术",
	Cleanse = "清洁术",
	SealOfWisdom = "智慧圣印",
	BlessingOfWisdom = "智慧祝福",
	Judgement = "审判",
	DivineFavor = "神恩术",
	DivineIllumination = "神启",
	DivineProtection = "圣佑术",
}

local ICON_FALLBACK = "Interface\\Icons\\INV_Misc_QuestionMark"

-- ===== ActionList：治疗技能 × 每个友方单位一条宏 =====
local idBase = 8380000
local actionIds = {}
local ActionList = {}

local function addUnitMacro(key, unit, spellName)
	actionIds[key] = actionIds[key] or {}
	local id = idBase + (#ActionList + 1)
	actionIds[key][unit] = id
	local text = "/cast [@" .. unit .. ",help,nodead] " .. spellName
	ActionList[#ActionList + 1] = { id, "macro", text, GetSpellTexture(spellName) or GetSpellTexture(SName.HolyLight) or ICON_FALLBACK }
end

local units = { "player", "focus" }
for i = 1, 4 do units[#units + 1] = "party" .. i end
for i = 1, 40 do units[#units + 1] = "raid" .. i end
units[#units + 1] = "targettarget"

for _, u in ipairs(units) do
	addUnitMacro("HolyLight", u, SName.HolyLight)
	addUnitMacro("HolyLightR9", u, SName.HolyLightR9)
	addUnitMacro("FlashOfLight", u, SName.FlashOfLight)
	addUnitMacro("FlashOfLightR6", u, SName.FlashOfLightR6)
	addUnitMacro("HolyShock", u, SName.HolyShock)
	addUnitMacro("LayOnHands", u, SName.LayOnHands)
	addUnitMacro("Cleanse", u, SName.Cleanse)
	addUnitMacro("DivineProtection", u, SName.DivineProtection)
end

local function addMacro(key, text, iconName)
	actionIds[key] = actionIds[key] or {}
	local id = idBase + (#ActionList + 1)
	actionIds[key].self = id
	ActionList[#ActionList + 1] = { id, "macro", text, GetSpellTexture(iconName) or ICON_FALLBACK }
end

addMacro("SealOfWisdom", "/cast " .. SName.SealOfWisdom, SName.SealOfWisdom)
addMacro("BlessingOfWisdom", "/cast " .. SName.BlessingOfWisdom, SName.BlessingOfWisdom)
addMacro("Judgement", "/cast " .. SName.Judgement, SName.Judgement)
addMacro("DivineFavor", "/cast " .. SName.DivineFavor, SName.DivineFavor)

-- 爆发占位行（宏内换行用 \n 字面量，Executor 注入时会转换为真实换行）
local NL = string.char(92) .. "n"
local BurstBody = "" .. NL
if not (HuaGuDuoDB and HuaGuDuoDB.autoBurst == false) then
	if Engine.isSpellKnown(Spell.DivineIllumination) then
		BurstBody = BurstBody .. "/cast " .. SName.DivineIllumination .. NL
	end
end
BurstBody = BurstBody .. Engine.getBurstDynamicPart() .. ""

local BurstRowID = 9000001
ActionList[#ActionList + 1] = { BurstRowID, "macro", BurstBody, GetSpellTexture(SName.DivineIllumination) or ICON_FALLBACK }
ActionList[#ActionList + 1] = { 6603, "macro", "/startattack", GetSpellTexture("攻击") or ICON_FALLBACK }

-- ===== 辅助 =====
local function cd(id) return Engine.getSpellCD(id) or 0 end
local function winSec()
	return Engine.getSpellQueueWindow and Engine.getSpellQueueWindow()
		or ((tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000)
end
local function ready(id) return Engine.isSpellKnown(id) and Engine.isUsable(id) and cd(id) <= winSec() end
local function manaPct() return Engine.manaPct(0) or 0 end
local function hpPct(unit)
	if not UnitExists(unit) then return 100 end
	if UnitIsDead and UnitIsDead(unit) then return 100 end
	local max = UnitHealthMax(unit)
	if not max or max <= 0 then return 100 end
	local p = UnitHealth(unit) / max * 100
	if p < 0 then return 0 end
	if p > 100 then return 100 end
	return p
end
local function inRange(unit)
	if UnitIsUnit(unit, "player") then return true end
	if UnitInRange then return UnitInRange(unit) and true or false end
	return true
end
local function beingHealed(unit)
	if not (Engine.isTargetBeingHealed and UnitGUID) then return false end
	return Engine.isTargetBeingHealed(UnitGUID(unit))
end
local function groupUnits()
	local t = { "player" }
	if IsInRaid and IsInRaid() then
		local n = (GetNumRaidMembers and GetNumRaidMembers()) or 0
		for i = 1, n do t[#t + 1] = "raid" .. i end
	elseif IsInGroup and IsInGroup() then
		local n = (GetNumPartyMembers and GetNumPartyMembers()) or 0
		for i = 1, n do t[#t + 1] = "party" .. i end
	end
	if UnitExists("targettarget") and UnitIsFriend("player", "targettarget") then
		t[#t + 1] = "targettarget"
	end
	return t
end
local function scan()
	local lowUnit, lowPct, injured = nil, 101, 0
	local list = groupUnits()
	for _, u in ipairs(list) do
		if UnitExists(u) and inRange(u) and not beingHealed(u) then
			local p = hpPct(u)
			if p < 100 then injured = injured + 1 end
			if p < lowPct then lowUnit, lowPct = u, p end
		end
	end
	return lowUnit, lowPct, injured
end
local function findDispelUnit()
	if not (config.autoCleanse and Engine.hasDispellableDebuff) then return nil end
	local list = groupUnits()
	for _, u in ipairs(list) do
		if UnitExists(u) and inRange(u)
			and Engine.hasDispellableDebuff(u, { "Magic", "Disease", "Poison" }) then
			return u
		end
	end
	return nil
end

-- 降级宏行：已学 rank 才返回，未学自动回最高 rank
local function pickRank(key, rankKey, rankID, unit)
	if Engine.isSpellKnown(rankID) and actionIds[rankKey] and actionIds[rankKey][unit] then
		return actionIds[rankKey][unit]
	end
	return actionIds[key] and actionIds[key][unit] or nil
end

local function pickHeal(lowUnit, lowPct, injured)
	if not lowUnit or lowPct >= 100 then return nil end
	local mana = manaPct()
	if config.autoLayOnHands and lowPct < config.layOnHandsPct and ready(Spell.LayOnHands) and actionIds.LayOnHands[lowUnit] then
		return actionIds.LayOnHands[lowUnit]
	end
	-- 神恩术+圣光术: 极低血量保证暴击大 heal（神恩术瞬发不占GCD时优先）
	if lowPct < 25 and ready(Spell.DivineFavor) and Engine.isSpellKnown(Spell.HolyLight) and mana > 15 then
		return actionIds.DivineFavor.self
	end
	if lowPct < config.shockPct and ready(Spell.HolyShock) and actionIds.HolyShock[lowUnit] then
		return actionIds.HolyShock[lowUnit]
	end
	if lowPct < config.holyLightPct and ready(Spell.HolyLight) then
		if mana < 25 then
			-- 低蓝降级：仍能覆盖缺口时用 r9
			return pickRank("HolyLight", "HolyLightR9", Spell.HolyLightR9, lowUnit)
		end
		return actionIds.HolyLight[lowUnit]
	end
	if lowPct < config.flashPct and ready(Spell.FlashOfLight) then
		if mana < 20 then
			return pickRank("FlashOfLight", "FlashOfLightR6", Spell.FlashOfLightR6, lowUnit)
		end
		return actionIds.FlashOfLight[lowUnit]
	end
	if config.autoBurst and lowPct < config.burstPct and injured >= 3 and (ready(Spell.DivineIllumination) or (Engine.hasAnyBurstReady and Engine.hasAnyBurstReady())) then
		return BurstRowID
	end
	return nil
end

local function APLCallback_HolyPaladin()
	if select(2, UnitClass("player")) ~= "PALADIN" then return 0 end

	local lowUnit, lowPct, injured = scan()

	-- 1) 治疗：按血量分级
	local heal = pickHeal(lowUnit, lowPct, injured)
	if heal then return heal end

	-- 2) 驱散
	local dispelUnit = findDispelUnit()
	if dispelUnit and actionIds.Cleanse[dispelUnit] then
		return actionIds.Cleanse[dispelUnit]
	end

	-- 3) 自身应急减伤
	if actionIds.DivineProtection.player and hpPct("player") < 25 and ready(Spell.DivineProtection) then
		return actionIds.DivineProtection.player
	end

	-- 4) 圣印/祝福维持（都在自己身上）
	if config.autoSeal and not Engine.hasSeal("player") then
		if ready(Spell.SealOfWisdom) then return actionIds.SealOfWisdom.self end
	end
	if config.autoBlessing and (Engine.getBuff("player", Spell.BlessingOfWisdom) or 0) <= 0 then
		if ready(Spell.BlessingOfWisdom) then return actionIds.BlessingOfWisdom.self end
	end

	-- 5) 敌对目标审判智慧（需身上有圣印）
	if config.autoJudgement and UnitExists("target") and not UnitIsDead("target")
		and Engine.hasSeal("player") and ready(Spell.Judgement) then
		return actionIds.Judgement.self
	end

	return 6603
end

HuaGuDuo.APL_HolyPaladin = {
	enabled = true,
	ActionList = ActionList,
	Callback = APLCallback_HolyPaladin,
	Name = "神圣骑(TBC 圣光/闪现/震击)",
	config = config,
	Specials = { { BurstRowID, "爆发(神启/饰品)", "auto" } },
	debug = function()
		local u, p, n = scan()
		return string.format("最低单位=%s 血量=%.0f%% 受伤人数=%d 圣印=%s 法力=%.0f%%",
			tostring(u), p, n, tostring(Engine.hasSeal("player")), manaPct())
	end,
}

HuaGuDuo.APL_HolyPaladin.key = "PALADIN:HOLY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PALADIN = HuaGuDuo.APLs.PALADIN or {}
HuaGuDuo.APLs.PALADIN.HOLY = HuaGuDuo.APL_HolyPaladin
return HuaGuDuo.APL_HolyPaladin
