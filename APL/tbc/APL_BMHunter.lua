--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
local Engine = HuaGuDuo.Engine
--[[
  兽王猎 BeastMastery Hunter APL（TBC 2.5.x）
  来源: wowsims/tbc sim/hunter/rotation.go（猎人三系共享一份循环）+ Wowhead TBC BM Hunter
  核心: 猎人印记 -> 毒蛇钉刺(DoT未激活才补) -> 杀戮命令(卡CD) -> 多重射击(卡CD) -> 奥术射击(蓝量足够) -> 稳固射击填充;
        狂野怒火+急速射击+饰品进爆发宏; 法力<20%切蝰蛇守护, >45%切回雄鹰.
  资源: 法力; 蓝量不足时停奥术/多重, 保稳固.
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_BM then return HuaGuDuo.APL_BM end

local config = {
	autoBurst = true,
	useMultiShot = true,
	useArcaneShot = true,
	maintainSerpentSting = true,
	maintainHuntersMark = true,
	autoAspect = true,       -- 低蓝自动蝰蛇守护
}

local WAParam = { config = config }

local SpellId = {
	SerpentSting    = 27016,
	KillCommand     = 34026,
	SteadyShot      = 34120,
	MultiShot       = 27021,
	ArcaneShot      = 27019,
	RapidFire       = 3045,
	BestialWrath    = 19574,
	HuntersMark     = 1130,
	AspectHawk      = 27044,
	AspectViper     = 34074,
}

local AuraId = {
	RapidFire   = 3045,
	BestialWrath= 19574,
	AspectHawk  = 27044,
	AspectViper = 34074,
	HuntersMark = 1130,
}

local BurstBody = ""
if not (HuaGuDuoDB and HuaGuDuoDB.autoBurst == false) then
	BurstBody = "/cast 狂野怒火\n/cast 急速射击\n"
end
BurstBody = BurstBody .. Engine.getBurstDynamicPart() .. ""

local ActionList = {
	{ 9000001, "macro", BurstBody, GetSpellTexture("狂野怒火") },
	{ SpellId.KillCommand,   "spell", "杀戮命令" },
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

local function APLCallback_BM()
	if not UnitExists("target") or UnitIsDead("target") then return 6603 end
	local mana = manaPct()

	-- 0) 守护切换：<20% 蝰蛇，>45% 雄鹰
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

	-- 1) 爆发：狂野怒火/急速射击/饰品（目标还会活>10s）
	if config.autoBurst and (Engine.getTargetDeadTime() or 999) > 10 then
		if ready(SpellId.BestialWrath) or (Engine.hasAnyBurstReady and Engine.hasAnyBurstReady()) then
			return 9000001
		end
	end

	-- 2) 猎人印记：团队物理增伤，保持
	if config.maintainHuntersMark and Engine.isSpellKnown(SpellId.HuntersMark)
		and debuff(AuraId.HuntersMark) <= 0 and ready(SpellId.HuntersMark) then
		return SpellId.HuntersMark
	end

	-- 3) 毒蛇钉刺：DoT 消失才补（避免提前刷新吞跳）
	if config.maintainSerpentSting and Engine.isSpellKnown(SpellId.SerpentSting)
		and debuff(SpellId.SerpentSting) <= 0.5 and ready(SpellId.SerpentSting) then
		return SpellId.SerpentSting
	end

	-- 4) 杀戮命令：卡CD（宠物技能，自动射击触发）
	if Engine.isSpellKnown(SpellId.KillCommand) and ready(SpellId.KillCommand) then
		return SpellId.KillCommand
	end

	-- 5) 多重射击：卡CD（单体也打，蓝>25%）
	if config.useMultiShot and Engine.isSpellKnown(SpellId.MultiShot)
		and mana > 25 and ready(SpellId.MultiShot) then
		return SpellId.MultiShot
	end

	-- 6) 奥术射击：蓝量充足才用（>35%），避免和稳固抢蓝
	if config.useArcaneShot and Engine.isSpellKnown(SpellId.ArcaneShot)
		and mana > 35 and ready(SpellId.ArcaneShot) then
		return SpellId.ArcaneShot
	end

	-- 7) 稳固射击：填充（移动中无法读条，交给自动射击）
	if Engine.isSpellKnown(SpellId.SteadyShot) and not moving() and ready(SpellId.SteadyShot) then
		return SpellId.SteadyShot
	end

	return 6603
end

HuaGuDuo.APL_BM = {
	enabled = true,
	ActionList = ActionList,
	Callback = APLCallback_BM,
	Name = "wowsims/tbc 标准",
	config = config,
	Specials = { { 9000001, "爆发(狂野怒火/急速射击)", "auto" } },
	debug = function()
		return string.format("守护=%s 钉刺=%.1fs 印记=%.1fs 杀戮CD=%.1f 多重CD=%.1f 法力=%.0f%%",
			haveBuff(AuraId.AspectViper) and "蝰蛇" or "雄鹰",
			debuff(SpellId.SerpentSting), debuff(AuraId.HuntersMark),
			cd(SpellId.KillCommand), cd(SpellId.MultiShot), manaPct())
	end,
}
HuaGuDuo.APL_BM.key = "HUNTER:BEASTMASTERY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.BEASTMASTERY = HuaGuDuo.APL_BM
return HuaGuDuo.APL_BM
