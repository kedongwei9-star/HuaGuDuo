--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  防护骑士 Prot Paladin APL (TBC 2.5.x)
  循环来源: wowsims/tbc paladin/protection + Wowhead TBC Protection Paladin（威胁循环）
  核心: 神圣之盾常驻 -> 复仇者之盾(30s) -> 审判(10s) -> 奉献(2+目标/蓝量) -> 驱邪(亡灵恶魔) -> 愤怒之锤(<20%);
        正义圣印平砍, 蓝量低于阈值自动切智慧圣印回蓝; 失去仇恨自动正义防御.
  TBC 无正义之锤/神圣风暴; 群体仇恨依赖 奉献+复仇者之盾; 蓝量吃紧时停奉献.
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_ProtPaladin then return HuaGuDuo.APL_ProtPaladin end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]

local config = {
	autoBurst = true,     -- 饰品/药水爆发
	SmartAOE = true,      -- 多目标自动奉献/复仇者之盾
	autoInterrupt = false,
	autoTaunt = true,     -- 丢失仇恨时正义防御嘲讽
	useSeal = "正义圣印",  -- 正义圣印 / 智慧圣印
	manaFloor = 25,       -- 低于该法力%时停止高蓝耗技能
	--[2026-11-04 同步时光服坦克门控: 以下三项由配置页"坦克"滑块写入(db.tankCfg按专精回灌),
	-- 默认值保持TBC原循环行为(自保25%/奉献25%/复仇盾不设门控)]
	selfSaveHealthPercent = 25,
	consecrationManaPercent = 25,
	avengersShieldManaPercent = 0,
}
local HGDParam = { config = config }
local hgd_env = { config = config }

local ID = {
	HolyShield       = 27179,  -- 神圣之盾 r4
	AvengerShield    = 32700,  -- 复仇者之盾 r3
	Consecration     = 27173,  -- 奉献 r6
	Judgement        = 20271,  -- 审判
	SealRight        = 27155,  -- 正义圣印 r7
	SealWisdom       = 27166,  -- 智慧圣印 r4
	Exorcism         = 27138,  -- 驱邪术 r7
	HammerWrath      = 27180,  -- 愤怒之锤 r4
	LayOnHands       = 633,    -- 圣疗术
	DivineShield     = 1020,   -- 圣盾术 r2（无敌）
	DivineProtection = 498,    -- 圣佑术
	RighteousDefense = 31789,  -- 正义防御（嘲讽）
	BlessSanctuary   = 27169,  -- 庇护祝福 r2
	HolyLight        = 27136,  -- 圣光术 r11（应急）
	FlashLight       = 27137,  -- 圣光闪现 r7（应急）
}

local function tex(name) return GetSpellTexture(name) end

local ActionList = {
	{ 9000001, "macro", Engine.getBurstDynamicPart(), tex("正义圣印") },
	{ 9000101, "macro", "/cast [target=mouseover,help,nodead][help,nodead][target=targettarget,help,nodead][target=player] 圣光闪现", tex("圣光闪现") },
	{ 9000102, "macro", "/cast [target=mouseover,help,nodead][help,nodead][target=targettarget,help,nodead][target=player] 圣光术", tex("圣光术") },
	{ ID.LayOnHands, "macro", "/cast 圣疗术", tex("圣疗术") },
	{ ID.DivineShield, "macro", "/cast 圣盾术", tex("圣盾术") },
	{ ID.HolyShield, "macro", "/cast 神圣之盾", tex("神圣之盾") },
	{ ID.AvengerShield, "macro", "/cast 复仇者之盾", tex("复仇者之盾") },
	{ ID.Consecration, "macro", "/cast 奉献", tex("奉献") },
	{ ID.Judgement, "macro", "/cast 审判", tex("审判") },
	{ ID.SealRight, "macro", "/cast 正义圣印", tex("正义圣印") },
	{ ID.SealWisdom, "macro", "/cast 智慧圣印", tex("智慧圣印") },
	{ ID.Exorcism, "macro", "/cast 驱邪术", tex("驱邪术") },
	{ ID.HammerWrath, "macro", "/cast 愤怒之锤", tex("愤怒之锤") },
	{ ID.RighteousDefense, "macro", "/cast 正义防御", tex("正义防御") },
	{ ID.BlessSanctuary, "macro", "/cast 庇护祝福", tex("庇护祝福") },
	{ 6603, "macro", "/startattack" },
}

local function hpPct(unit)
	unit = unit or "target"
	if not UnitExists(unit) then return 100 end
	local m = UnitHealthMax(unit)
	if not m or m <= 0 then return 100 end
	return UnitHealth(unit) / m * 100
end
local function manaPct() return Engine.manaPct(0) or 0 end
local function cd(id) return Engine.getSpellCD(id) or 0 end
local function winSec() return (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000 end
local function ready(id) return Engine.isUsable(id) and cd(id) <= winSec() end
local function haveBuff(id) return (Engine.getBuff("player", id, "HELPFUL|PLAYER") or 0) > 0 end
local function aoeCount()
	if not config.SmartAOE then return 1 end
	return Engine.getAOECount and Engine.getAOECount() or 1
end

local function desiredSeal()
	if config.useSeal == "智慧圣印" or manaPct() < config.manaFloor then return ID.SealWisdom end
	return ID.SealRight
end

local function lostAggro()
	if not config.autoTaunt or not UnitExists("target") or not UnitThreatSituation then return false end
	local sit = UnitThreatSituation("player", "target")
	return sit ~= nil and sit < 2
end

local function APLCallback()
	local win = winSec()
	local isCombat = UnitAffectingCombat("player")
	local mana = manaPct()
	local aoe = aoeCount()
	local seal = desiredSeal()

	if not isCombat then
		if not haveBuff(seal) then return seal end
		if not haveBuff(ID.BlessSanctuary) and Engine.isSpellKnown(ID.BlessSanctuary) then return ID.BlessSanctuary end
		return 6603
	end
	if not UnitExists("target") or UnitIsDead("target") then return 6603 end

	-- 0) 嘲讽抢回仇恨
	if lostAggro() and ready(ID.RighteousDefense) then return ID.RighteousDefense end

	-- 1) 自保: 低血圣疗 > 圣盾术
	if hpPct("player") < config.selfSaveHealthPercent and ready(ID.LayOnHands) then return ID.LayOnHands end
	if hpPct("player") < config.selfSaveHealthPercent and ready(ID.DivineShield) then return ID.DivineShield end

	-- 2) 庇护祝福维持（王者/庇护，无 buff 时）
	if Engine.isSpellKnown(ID.BlessSanctuary) and not haveBuff(ID.BlessSanctuary) and ready(ID.BlessSanctuary) then
		return ID.BlessSanctuary
	end

	-- 3) 神圣之盾常驻（减伤+仇恨，8s/8s）
	if not haveBuff(ID.HolyShield) and ready(ID.HolyShield) then return ID.HolyShield end

	-- 4) 复仇者之盾（30s，开场/多目标）
	if mana >= config.avengersShieldManaPercent and ready(ID.AvengerShield) then return ID.AvengerShield end

	-- 5) 圣印维持（审判会消耗）
	if not haveBuff(seal) then
		if Engine.isUsable(seal) then return seal end
		return ID.SealRight
	end

	-- 6) 审判（10s）
	if ready(ID.Judgement) then return ID.Judgement end

	-- 7) 奉献：2+目标按阈值；单体仅蓝量很足时
	if config.SmartAOE and mana >= config.consecrationManaPercent then
		if aoe >= 2 and ready(ID.Consecration) then return ID.Consecration end
		if aoe == 1 and mana >= math.max(60, config.consecrationManaPercent) and ready(ID.Consecration) then
			return ID.Consecration
		end
	end

	-- 8) 驱邪术：仅亡灵/恶魔（isUsable 自动置灰），蓝>30%
	if mana > 30 and ready(ID.Exorcism) then return ID.Exorcism end

	-- 9) 斩杀阶段愤怒之锤
	if hpPct("target") < 20 and ready(ID.HammerWrath) then return ID.HammerWrath end

	-- 10) 蓝量低: 保智慧圣印平砍回蓝
	if mana < config.manaFloor then
		if not haveBuff(ID.SealWisdom) and Engine.isUsable(ID.SealWisdom) then return ID.SealWisdom end
		return 6603
	end

	return 6603
end

HuaGuDuo.APL_ProtPaladin = {
	enabled = true,
	ActionList = ActionList,
	Callback = rangeGuard(APLCallback),
	Name = "防护骑士(TBC威胁循环)",
	config = config,
	Specials = { { 9000001, "防护爆发(饰品/药水)", "auto" } },
	debug = function()
		return string.format("法力=%.0f%% AOE=%d 神圣之盾=%s 复仇盾CD=%.1fs 奉献CD=%.1fs",
			manaPct(), aoeCount(), tostring(haveBuff(ID.HolyShield)),
			cd(ID.AvengerShield), cd(ID.Consecration))
	end,
}
HuaGuDuo.APL_ProtPaladin.key = "PALADIN:PROTECTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PALADIN = HuaGuDuo.APLs.PALADIN or {}
HuaGuDuo.APLs.PALADIN.PROTECTION = HuaGuDuo.APL_ProtPaladin
return HuaGuDuo.APL_ProtPaladin
