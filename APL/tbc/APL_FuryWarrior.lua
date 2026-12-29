--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  狂暴战 Fury Warrior APL (TBC 2.5.x)
  循环来源: wowsims/tbc warrior/dps rotation.go（normal: Rampage>Bloodthirst>Whirlwind, execute: Execute）
  核心: 暴怒(AP buff)维持 -> 嗜血卡CD -> 旋风斩卡CD -> 英勇打击/顺劈斩倾泻怒气;
        <20% 斩杀优先; 死亡之愿+鲁莽(狂暴姿态下无需切姿态)进爆发宏.
  资源门: 嗜血30/旋风25/暴怒15/斩杀15/顺劈45 怒气, 避免空怒推荐.
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Fury then return HuaGuDuo.APL_Fury end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]

local config = {
	autoBurst = true,      -- 专精爆发总开关（必含，与 Loader BurstDefs 绑定）
	useHeroicStrike = true,-- 英勇打击泄怒(怒气>=50 时排队)
	hsRageThreshold = 50,  -- 英勇打击泄怒怒气阈值
}

local WAParam = { config = config }

local SpellId = {
	Bloodthirst  = 30335,  -- 嗜血 r6
	Whirlwind    = 1680,   -- 旋风斩
	Rampage      = 30033,  -- 暴怒 r3
	Execute      = 25236,  -- 斩杀 r7
	HeroicStrike = 29707,  -- 英勇打击 r10
	Cleave       = 25231,  -- 顺劈斩 r6
	DeathWish    = 12292,  -- 死亡之愿
	Recklessness = 1719,   -- 鲁莽
	Bloodrage    = 2687,   -- 血性狂暴
	BattleShout  = 2048,   -- 战斗怒吼 r8
}

local AuraId = {
	BattleShout = 2048,
	Rampage     = 30033,
	DeathWish   = 12292,
}

-- 爆发宏：死亡之愿+鲁莽(狂暴姿态可用) + 饰品/药水/种族
local BurstMacroBody = "/cast 死亡之愿\n/cast 鲁莽\n" .. Engine.getBurstDynamicPart()

local ActionList = {
	{ 9000001, "macro", BurstMacroBody, GetSpellTexture("死亡之愿") },
	{ SpellId.Execute,       "spell", "斩杀" },
	{ SpellId.Bloodthirst,   "spell", "嗜血" },
	{ SpellId.Whirlwind,     "spell", "旋风斩" },
	{ SpellId.Rampage,       "spell", "暴怒" },
	{ SpellId.Cleave,        "spell", "顺劈斩" },
	{ SpellId.HeroicStrike,  "spell", "英勇打击" },
	{ SpellId.Bloodrage,     "spell", "血性狂暴" },
	{ SpellId.BattleShout,   "spell", "战斗怒吼" },
	{ 6603, "macro", "/startattack" },
}

local function cd(id) return Engine.getSpellCD(id) or 0 end
local function winSec()
	return Engine.getSpellQueueWindow and Engine.getSpellQueueWindow()
		or ((tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000)
end
local function haveBuff(id) return (Engine.getBuff("player", id, "HELPFUL|PLAYER") or 0) > 0 end
local function ready(id) return Engine.isUsable(id) and cd(id) <= winSec() end
local function known(id) return Engine.isSpellKnown(id) end
local function rage() return UnitPower("player", 1) or 0 end
local function ttd() return Engine.getTargetDeadTime() or 999 end
local function aoeCount() return Engine.getAOECount and Engine.getAOECount() or 1 end
-- 血性狂暴本地节流（同武器战，防 2.5 客户端 CD 读取偶发为0导致反复推荐）
local lastBloodrage = -999
local function bloodrageReady()
	if GetTime() - lastBloodrage < 55 then return false end
	return Engine.isUsable(SpellId.Bloodrage)
end
local function useBloodrage()
	lastBloodrage = GetTime()
	return SpellId.Bloodrage
end

local function APLCallback_Fury()
	if not UnitExists("target") or UnitIsDead("target") then return 6603 end
	local r = rage()
	local hp = Engine.targetHpPct("target") or 100
	local aoe = aoeCount()
	local dead = ttd()

	-- 0) 战斗怒吼维持
	if not haveBuff(AuraId.BattleShout) and known(SpellId.BattleShout) and Engine.isUsable(SpellId.BattleShout) then
		return SpellId.BattleShout
	end

	-- 1) 爆发：长期目标才开（死亡之愿+鲁莽+饰品）
	if config.autoBurst and dead > 10 and Engine.hasAnyBurstReady and Engine.hasAnyBurstReady() then
		return 9000001
	end

	-- 2) 斩杀期(<20%)：斩杀刷怒；怒不够先血性狂暴
	if hp < 20 and known(SpellId.Execute) then
		if ready(SpellId.Execute) and r >= 15 then return SpellId.Execute end
		if r < 15 and bloodrageReady() then return useBloodrage() end
		return 6603
	end

	-- 3) 暴怒维持：断了且怒气>=15（需嗜血暴击 proc 才 available）
	if known(SpellId.Rampage) and not haveBuff(AuraId.Rampage) and r >= 15 and ready(SpellId.Rampage) then
		return SpellId.Rampage
	end

	-- 4) 嗜血：卡CD（30怒）
	if ready(SpellId.Bloodthirst) and r >= 30 then return SpellId.Bloodthirst end

	-- 5) 旋风斩：卡CD（25怒；多目标提前到嗜血前）
	if aoe >= 2 and ready(SpellId.Whirlwind) and r >= 25 then return SpellId.Whirlwind end
	if ready(SpellId.Whirlwind) and r >= 25 and cd(SpellId.Bloodthirst) > 1.5 then return SpellId.Whirlwind end

	-- 6) 多目标倾泻：顺劈斩（45怒）
	if aoe >= 2 and known(SpellId.Cleave) and r >= 45 and ready(SpellId.Cleave) then return SpellId.Cleave end

	-- 7) 单体泄怒：英勇打击（阈值可配，且不抢嗜血前一刀）
	if config.useHeroicStrike and known(SpellId.HeroicStrike) and r >= config.hsRageThreshold
		and cd(SpellId.Bloodthirst) > 1.5 and ready(SpellId.HeroicStrike) then
		return SpellId.HeroicStrike
	end

	-- 8) 怒气枯竭：血性狂暴
	if r < 15 and bloodrageReady() then return useBloodrage() end
	return 6603
end

HuaGuDuo.APL_Fury = {
	enabled = true,
	ActionList = ActionList,
	Callback = rangeGuard(APLCallback_Fury),
	Name = "wowsims/tbc 标准",
	config = config,
	Specials = {
		{ 9000001, "爆发(死亡之愿/鲁莽)", "auto" },
	},
	debug = function()
		return string.format("怒气=%d 血量=%.0f%% AOE=%d 暴怒=%s 死亡之愿=%s 嗜血CD=%.1f",
			rage(), Engine.targetHpPct("target") or 0, aoeCount(),
			tostring(haveBuff(AuraId.Rampage)), tostring(haveBuff(AuraId.DeathWish)),
			cd(SpellId.Bloodthirst))
	end,
}
HuaGuDuo.APL_Fury.key = "WARRIOR:FURY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.FURY = HuaGuDuo.APL_Fury
return HuaGuDuo.APL_Fury
