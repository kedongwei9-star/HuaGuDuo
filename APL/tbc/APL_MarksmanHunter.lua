--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
local Engine = HuaGuDuo.Engine
--[[
  射击猎 Marksmanship Hunter APL（TBC 2.5.x）
  来源: wowsims/tbc sim/hunter/rotation.go（共享循环）+ Wowhead TBC MM Hunter
  核心: 猎人印记 -> 毒蛇钉刺 -> 瞄准射击(卡CD) -> 多重射击(卡CD) -> 奥术射击(蓝够) -> 稳固射击填充;
        急速射击+饰品爆发; 准备就绪在瞄准/急速都在CD时重置; 低蓝切蝰蛇守护.
  注意: TBC 射击猎无奇美拉射击/沉默射击(WLK 常驻技能), 沉默射击仅手动.
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_MM then return HuaGuDuo.APL_MM end

local config = {
	autoBurst = true,
	useMultiShot = true,
	maintainSerpentSting = true,
	maintainHuntersMark = true,
	useReadiness = true,
	useArcaneShot = true,
	autoAspect = true,
}

local WAParam = { config = config }

local SpellId = {
	AimedShot     = 27065,
	SerpentSting  = 27016,
	SteadyShot    = 34120,
	MultiShot     = 27021,
	ArcaneShot    = 27019,
	KillCommand   = 34026,
	RapidFire     = 3045,
	Readiness     = 23989,
	HuntersMark   = 1130,
	AspectHawk    = 27044,
	AspectViper   = 34074,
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
	{ SpellId.AimedShot,    "spell", "瞄准射击" },
	{ SpellId.KillCommand,  "spell", "杀戮命令" },
	{ SpellId.MultiShot,    "spell", "多重射击" },
	{ SpellId.ArcaneShot,   "spell", "奥术射击" },
	{ SpellId.SerpentSting, "spell", "毒蛇钉刺" },
	{ SpellId.HuntersMark,  "spell", "猎人印记" },
	{ SpellId.Readiness,    "spell", "准备就绪" },
	{ SpellId.SteadyShot,   "spell", "稳固射击" },
	{ SpellId.AspectHawk,   "spell", "雄鹰守护" },
	{ SpellId.AspectViper,  "spell", "蝰蛇守护" },
	{ 6603, "macro", "/startattack" },
}

local function cd(id) return Engine.getSpellCD(id) or 0 end
local function winSec() return (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000 end
local function haveBuff(id) return (Engine.getBuff("player", id, "HELPFUL|PLAYER") or 0) > 0 end
local function debuff(id) return Engine.getDebuff("target", id, "HARMFUL") or 0 end
local function ready(id) return Engine.isUsable(id) and cd(id) <= winSec() end
local function aoeCount() return Engine.getAOECount and Engine.getAOECount() or 1 end
local function manaPct() return Engine.manaPct(0) or 100 end

local function APLCallback_MM()
	if not UnitExists("target") or UnitIsDead("target") then return 6603 end
	local mana = manaPct()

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

	-- 1) 爆发：急速射击/饰品
	if config.autoBurst and (Engine.getTargetDeadTime() or 999) > 10
		and (ready(SpellId.RapidFire) or (Engine.hasAnyBurstReady and Engine.hasAnyBurstReady())) then
		return 9000001
	end

	-- 2) 猎人印记保持
	if config.maintainHuntersMark and Engine.isSpellKnown(SpellId.HuntersMark)
		and debuff(AuraId.HuntersMark) <= 0 and ready(SpellId.HuntersMark) then
		return SpellId.HuntersMark
	end

	-- 3) 毒蛇钉刺：DoT 消失才补
	if config.maintainSerpentSting and Engine.isSpellKnown(SpellId.SerpentSting)
		and debuff(SpellId.SerpentSting) <= 0.5 and ready(SpellId.SerpentSting) then
		return SpellId.SerpentSting
	end

	-- 4) 瞄准射击：卡CD（3s 读条，目标将死则跳过）
	if Engine.isSpellKnown(SpellId.AimedShot) and ready(SpellId.AimedShot)
		and (Engine.getTargetDeadTime() or 999) > 4 and mana > 30 then
		return SpellId.AimedShot
	end

	-- 5) 杀戮命令（有 BM 天赋才可用）
	if Engine.isSpellKnown(SpellId.KillCommand) and ready(SpellId.KillCommand) then
		return SpellId.KillCommand
	end

	-- 6) 多重射击：卡CD，蓝>25%
	if config.useMultiShot and Engine.isSpellKnown(SpellId.MultiShot)
		and mana > 25 and ready(SpellId.MultiShot) then
		return SpellId.MultiShot
	end

	-- 7) 准备就绪：瞄准与急速都在 CD 时重置
	if config.useReadiness and Engine.isSpellKnown(SpellId.Readiness) and ready(SpellId.Readiness)
		and cd(SpellId.AimedShot) > 15 and cd(SpellId.RapidFire) > 30 then
		return SpellId.Readiness
	end

	-- 8) 奥术射击：蓝量充足
	if config.useArcaneShot and Engine.isSpellKnown(SpellId.ArcaneShot)
		and mana > 35 and ready(SpellId.ArcaneShot) then
		return SpellId.ArcaneShot
	end

	-- 9) 稳固射击填充
	if Engine.isSpellKnown(SpellId.SteadyShot) and mana > 5 and ready(SpellId.SteadyShot) then
		return SpellId.SteadyShot
	end

	return 6603
end

HuaGuDuo.APL_MM = {
	enabled = true,
	ActionList = ActionList,
	Callback = APLCallback_MM,
	Name = "wowsims/tbc 标准",
	config = config,
	Specials = { { 9000001, "爆发(急速射击/饰品)", "auto" } },
	debug = function()
		return string.format("守护=%s 瞄准CD=%.1f 多重CD=%.1f 就绪CD=%.1f 法力=%.0f%%",
			haveBuff(AuraId.AspectViper) and "蝰蛇" or "雄鹰",
			cd(SpellId.AimedShot), cd(SpellId.MultiShot), cd(SpellId.Readiness), manaPct())
	end,
}
HuaGuDuo.APL_MM.key = "HUNTER:MARKSMANSHIP"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.MARKSMANSHIP = HuaGuDuo.APL_MM
return HuaGuDuo.APL_MM
