--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
local Engine = HuaGuDuo.Engine
--[[
  生存猎 Survival Hunter APL（TBC 2.5.x）
  来源: wowsims/tbc sim/hunter/rotation.go（三系共享循环）+ Wowhead TBC SV Hunter
  核心: 猎人印记 -> 毒蛇钉刺 -> 瞄准射击(若有) -> 多重射击 -> 奥术射击 -> 稳固填充;
        多目标爆炸陷阱(需贴近/站定); 急速射击+饰品爆发; 低蓝切蝰蛇守护.
  说明: TBC 无爆炸射击/黑箭(WLK 技能); 破甲弱点(Expose Weakness)为暴击被动 proc, 不主动施放.
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_SV then return HuaGuDuo.APL_SV end

local config = {
	autoBurst = true,
	autoTrap = true,
	useMultiShot = true,
	maintainSerpentSting = true,
	maintainHuntersMark = true,
	autoAspect = true,
}

local WAParam = { config = config }

local SpellId = {
	SerpentSting   = 27016,
	AimedShot      = 27065,
	SteadyShot     = 34120,
	MultiShot      = 27021,
	ArcaneShot     = 27019,
	ExplosiveTrap  = 27025,
	RapidFire      = 3045,
	HuntersMark    = 1130,
	AspectHawk     = 27044,
	AspectViper    = 34074,
}

local AuraId = {
	RapidFire   = 3045,
	AspectHawk  = 27044,
	AspectViper = 34074,
	HuntersMark = 1130,
}

local BurstBody = ""
if not (HuaGuDuoDB and HuaGuDuoDB.autoBurst == false) then
	BurstBody = "/cast 急速射击\n"
end
BurstBody = BurstBody .. Engine.getBurstDynamicPart() .. ""

local ActionList = {
	{ 9000001, "macro", BurstBody, GetSpellTexture("急速射击") },
	{ SpellId.ExplosiveTrap, "spell", "爆炸陷阱" },
	{ SpellId.AimedShot,     "spell", "瞄准射击" },
	{ SpellId.MultiShot,     "spell", "多重射击" },
	{ SpellId.ArcaneShot,    "spell", "奥术射击" },
	{ SpellId.SerpentSting,  "spell", "毒蛇钉刺" },
	{ SpellId.HuntersMark,   "spell", "猎人印记" },
	{ SpellId.SteadyShot,    "spell", "稳固射击" },
	{ SpellId.AspectHawk,    "spell", "雄鹰守护" },
	{ SpellId.AspectViper,   "spell", "蝰蛇守护" },
	{ 6603, "macro", "/startattack" },
}

local function cd(id) return Engine.getSpellCD(id) or 0 end
local function winSec() return (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000 end
local function haveBuff(id) return (Engine.getBuff("player", id, "HELPFUL|PLAYER") or 0) > 0 end
local function debuff(id) return Engine.getDebuff("target", id, "HARMFUL") or 0 end
local function ready(id) return Engine.isUsable(id) and cd(id) <= winSec() end
local function moving() return GetUnitSpeed and GetUnitSpeed("player") > 0 end
local function aoeCount() return Engine.getAOECount and Engine.getAOECount() or 1 end
local function manaPct() return Engine.manaPct(0) or 100 end

local function APLCallback_SV()
	if not UnitExists("target") or UnitIsDead("target") then return 6603 end
	local mana = manaPct()
	local aoe = aoeCount()

	-- 0) 守护切换
	if config.autoAspect then
		if mana < 20 and not haveBuff(AuraId.AspectViper) and ready(SpellId.AspectViper) then
			return SpellId.AspectViper
		end
		if mana > 45 and haveBuff(AuraId.AspectViper) and ready(SpellId.AspectHawk) then
			return SpellId.AspectHawk
		end
		if not haveBuff(AuraId.AspectHawk) and not haveBuff(AuraId.AspectViper) and ready(SpellId.AspectHawk) then
			return SpellId.AspectHawk
		end
	end

	-- 1) 爆发
	if config.autoBurst and (Engine.getTargetDeadTime() or 999) > 10
		and (ready(SpellId.RapidFire) or (Engine.hasAnyBurstReady and Engine.hasAnyBurstReady())) then
		return 9000001
	end

	-- 2) 猎人印记
	if config.maintainHuntersMark and Engine.isSpellKnown(SpellId.HuntersMark)
		and debuff(AuraId.HuntersMark) <= 0 and ready(SpellId.HuntersMark) then
		return SpellId.HuntersMark
	end

	-- 3) 毒蛇钉刺
	if config.maintainSerpentSting and Engine.isSpellKnown(SpellId.SerpentSting)
		and debuff(SpellId.SerpentSting) <= 0.5 and ready(SpellId.SerpentSting) then
		return SpellId.SerpentSting
	end

	-- 4) 爆炸陷阱：3+目标、站定、非近战位（陷阱需贴近，避免浪费GCD）
	if config.autoTrap and aoe >= 3 and not moving() and Engine.isSpellKnown(SpellId.ExplosiveTrap)
		and ready(SpellId.ExplosiveTrap) then
		return SpellId.ExplosiveTrap
	end

	-- 5) 瞄准射击（有天赋才可用），目标将死则跳过
	if Engine.isSpellKnown(SpellId.AimedShot) and ready(SpellId.AimedShot)
		and (Engine.getTargetDeadTime() or 999) > 4 and mana > 30 then
		return SpellId.AimedShot
	end

	-- 6) 多重射击：卡CD
	if config.useMultiShot and Engine.isSpellKnown(SpellId.MultiShot)
		and mana > 25 and ready(SpellId.MultiShot) then
		return SpellId.MultiShot
	end

	-- 7) 奥术射击
	if Engine.isSpellKnown(SpellId.ArcaneShot) and mana > 35 and ready(SpellId.ArcaneShot) then
		return SpellId.ArcaneShot
	end

	-- 8) 稳固射击填充
	if Engine.isSpellKnown(SpellId.SteadyShot) and not moving() and ready(SpellId.SteadyShot) then
		return SpellId.SteadyShot
	end

	return 6603
end

HuaGuDuo.APL_SV = {
	enabled = true,
	ActionList = ActionList,
	Callback = APLCallback_SV,
	Name = "wowsims/tbc 标准",
	config = config,
	Specials = { { 9000001, "爆发(急速射击/饰品)", "auto" } },
	debug = function()
		return string.format("守护=%s 钉刺=%.1fs 陷阱CD=%.1f 多重CD=%.1f AOE=%d 法力=%.0f%%",
			haveBuff(AuraId.AspectViper) and "蝰蛇" or "雄鹰",
			debuff(SpellId.SerpentSting), cd(SpellId.ExplosiveTrap), cd(SpellId.MultiShot), aoeCount(), manaPct())
	end,
}
HuaGuDuo.APL_SV.key = "HUNTER:SURVIVAL"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.SURVIVAL = HuaGuDuo.APL_SV
return HuaGuDuo.APL_SV
