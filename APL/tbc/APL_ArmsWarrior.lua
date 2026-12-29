--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  武器战 Arms Warrior APL (TBC 2.5.x)
  循环来源: wowsims/tbc warrior/dps rotation.go + Wowhead TBC Arms 指南交叉核对
  核心: 致死打击卡CD -> 旋风斩卡CD -> 压制(躲闪proc) -> 猛击填充 -> 撕裂保持;
        <20% 斩杀刷怒; 多目标 横扫攻击+旋风斩+顺劈斩倾泻; 怒气不足先血性狂暴.
  资源门: 所有技能按 TBC 怒气消耗门控(致死30/旋风25/猛击15/撕裂10/斩杀15), 避免"有CD但怒气不足"的无效推荐.
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Arms then return HuaGuDuo.APL_Arms end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]

local config = {
	autoBurst = true,     -- 专精爆发总开关（必含，与 Loader BurstDefs 绑定）
	useRend = true,       -- 保持撕裂(DoT)
	useAoE = true,        -- AOE(>=2目标)优先旋风斩/横扫攻击/顺劈斩
}

local WAParam = { config = config }

-- 技能ID表（TBC 2.5 已学 rank 由名称桥自动解析，仅需名称正确）
local SpellId = {
	MortalStrike    = 30330,  -- 致死打击 r6
	Whirlwind       = 1680,   -- 旋风斩
	Slam            = 25242,  -- 猛击 r6
	Overpower       = 11585,  -- 压制 r4（仅躲闪 proc 时可用）
	Execute         = 25236,  -- 斩杀 r7（<20%）
	Rend            = 25208,  -- 撕裂 r8
	HeroicStrike    = 29707,  -- 英勇打击 r10（怒气倾泻）
	Cleave          = 25231,  -- 顺劈斩 r6（多目标倾泻）
	Recklessness    = 1719,   -- 鲁莽（手动/狂暴姿态）
	Bloodrage       = 2687,   -- 血性狂暴（补怒）
	SweepingStrikes = 12328,  -- 横扫攻击
	BattleShout     = 2048,   -- 战斗怒吼 r8
	StanceBattle    = 2457,   -- 战斗姿态
}

local AuraId = {
	BattleShout  = 2048,
	Recklessness = 1719,
	Sweeping     = 12328,
	DeepWounds   = 12867,
}

-- 爆发宏：血性狂暴 + 饰品/药水/种族（不含鲁莽，避免 Arms 反复切姿态损失 GCD）
local BurstMacroBody = "/cast 血性狂暴\n" .. Engine.getBurstDynamicPart()

local ActionList = {
	{ 9000001, "macro", BurstMacroBody, GetSpellTexture("血性狂暴") },
	{ SpellId.Execute,         "spell", "斩杀" },
	{ SpellId.MortalStrike,    "spell", "致死打击" },
	{ SpellId.Whirlwind,       "spell", "旋风斩" },
	{ SpellId.Cleave,          "spell", "顺劈斩" },
	{ SpellId.Overpower,       "spell", "压制" },
	{ SpellId.Slam,            "spell", "猛击" },
	{ SpellId.Rend,            "spell", "撕裂" },
	{ SpellId.SweepingStrikes, "spell", "横扫攻击" },
	{ SpellId.HeroicStrike,    "spell", "英勇打击" },
	{ SpellId.Bloodrage,       "spell", "血性狂暴" },
	{ SpellId.BattleShout,     "spell", "战斗怒吼" },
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
local function aoeCount()
	if not config.useAoE then return 1 end
	return Engine.getAOECount and Engine.getAOECount() or 1
end
-- 血性狂暴兜底计时：部分 2.5 客户端 GetSpellCooldown 对非当前 rank 偶发返回0，
-- 本地 55s 节流保证不会在真实 CD 内反复推荐（真机 CD 仍由 ready() 叠加）
local lastBloodrage = -999
local function bloodrageReady()
	if GetTime() - lastBloodrage < 55 then return false end
	return Engine.isUsable(SpellId.Bloodrage)
end
local function useBloodrage()
	lastBloodrage = GetTime()
	return SpellId.Bloodrage
end

local function APLCallback_Arms()
	if not UnitExists("target") or UnitIsDead("target") then return 6603 end
	local r = rage()
	local hp = Engine.targetHpPct("target") or 100
	local aoe = aoeCount()
	local dead = ttd()

	-- 0) 战斗怒吼维持（2min，脱手即补）
	if not haveBuff(AuraId.BattleShout) and known(SpellId.BattleShout) and Engine.isUsable(SpellId.BattleShout) then
		return SpellId.BattleShout
	end

	-- 1) 爆发窗口：目标还会活 > 10s 时才开饰品/药水/血性狂暴
	if config.autoBurst and dead > 10 and Engine.hasAnyBurstReady and Engine.hasAnyBurstReady() then
		return 9000001
	end

	-- 2) 斩杀期(<20%)：斩杀优先，怒气不足先血性狂暴，再回平砍攒怒
	if hp < 20 and known(SpellId.Execute) then
		if ready(SpellId.Execute) and r >= 15 then return SpellId.Execute end
		if r < 15 and bloodrageReady() then return useBloodrage() end
		return 6603
	end

	-- 3) 撕裂：只在目标还会活过下一轮 DoT 且快断/未上时补，避免打在不死目标上
	if config.useRend and known(SpellId.Rend) then
		local remain = Engine.getDebuff("target", SpellId.Rend, "HARMFUL") or 0
		if remain <= 3 and dead > remain + 12 and r >= 10 and ready(SpellId.Rend) then
			return SpellId.Rend
		end
	end

	-- 4) 多目标起手：横扫攻击（30s，覆盖后续 4 次攻击）
	if aoe >= 2 and known(SpellId.SweepingStrikes) and not haveBuff(AuraId.Sweeping) and r >= 30 and ready(SpellId.SweepingStrikes) then
		return SpellId.SweepingStrikes
	end

	-- 5) 致死打击：核心卡CD（30怒）
	if ready(SpellId.MortalStrike) and r >= 30 then return SpellId.MortalStrike end

	-- 6) 旋风斩：卡CD（25怒）；多目标时提高到致死之前
	if aoe >= 2 and ready(SpellId.Whirlwind) and r >= 25 then return SpellId.Whirlwind end
	if ready(SpellId.Whirlwind) and r >= 25 and cd(SpellId.MortalStrike) > 1.5 then return SpellId.Whirlwind end

	-- 7) 压制：躲闪 proc 时无消耗门槛，优先插入
	if ready(SpellId.Overpower) then return SpellId.Overpower end

	-- 8) 多目标倾泻：顺劈斩（怒气>45 才用，避免抢致死/旋风怒气）
	if aoe >= 2 and known(SpellId.Cleave) and r >= 45 and ready(SpellId.Cleave) then return SpellId.Cleave end

	-- 9) 单体怒气倾泻：英勇打击（>65 怒，且不在致死前 1.5s）
	if known(SpellId.HeroicStrike) and r >= 65 and cd(SpellId.MortalStrike) > 1.5 and ready(SpellId.HeroicStrike) then
		return SpellId.HeroicStrike
	end

	-- 10) 猛击填充：怒气>=15，且不推迟致死（致死CD>1.5s 才读条）
	if known(SpellId.Slam) and r >= 15 and cd(SpellId.MortalStrike) > 1.5 and ready(SpellId.Slam) then
		return SpellId.Slam
	end

	-- 11) 怒气枯竭：血性狂暴补怒
	if r < 15 and bloodrageReady() then return useBloodrage() end
	return 6603
end

HuaGuDuo.APL_Arms = {
	enabled = true,
	ActionList = ActionList,
	Callback = rangeGuard(APLCallback_Arms),
	Name = "wowsims/tbc 标准",
	config = config,
	Specials = {
		{ 9000001, "爆发(饰品/药水/血性狂暴)", "auto" },
		{ SpellId.Recklessness, "鲁莽(需狂暴姿态)", "manual" },
	},
	debug = function()
		return string.format("怒气=%d 血量=%.0f%% AOE=%d 致死CD=%.1f 撕裂=%.1fs 怒吼=%s",
			rage(), Engine.targetHpPct("target") or 0, aoeCount(),
			cd(SpellId.MortalStrike), Engine.getDebuff("target", SpellId.Rend, "HARMFUL") or 0,
			tostring(haveBuff(AuraId.BattleShout)))
	end,
}
HuaGuDuo.APL_Arms.key = "WARRIOR:ARMS"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.ARMS = HuaGuDuo.APL_Arms
return HuaGuDuo.APL_Arms
