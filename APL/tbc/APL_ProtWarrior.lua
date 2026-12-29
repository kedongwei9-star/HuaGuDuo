--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  防护战士 Prot Warrior APL (TBC 2.5.x)
  循环来源: wowsims/tbc warrior/protection（threat rotation）+ Wowhead TBC Protection Warrior
  核心: 盾牌猛击 > 复仇(格挡/闪避/招架后) > 毁灭打击(叠破甲) > 雷霆一击(AOE) > 英勇/顺劈泄怒;
        盾牌格挡维持; 低血盾墙/破釜沉舟; 失去仇恨自动嘲讽.
  TBC 无冲击波/警戒/警戒之怒; 怒气按技能消耗门控(盾猛20/复仇15/毁灭15/雷霆20).
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_ProtWarrior then return HuaGuDuo.APL_ProtWarrior end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]

local config = {
	autoBurst = true,
	SmartAOE = true,
	autoShieldBlock = true,  -- 盾牌格挡
	autoTaunt = true,        -- 嘲讽
	heroicStrikeRage = 50,   -- 怒气高于该值用英勇/顺劈倾泻
	--[2026-11-04 同步时光服坦克门控: 配置页"坦克"滑块写入(db.tankCfg按专精回灌), 默认30保持原行为]
	selfSaveHealthPercent = 30,
}
local HGDParam = { config = config }
local hgd_env = { config = config }

local ID = {
	ShieldSlam     = 30356,  -- 盾牌猛击 r6
	Revenge        = 30357,  -- 复仇 r8
	Devastate      = 30022,  -- 毁灭打击 r2
	Sunder         = 25225,  -- 破甲攻击 r6（未学毁灭时兜底）
	ThunderClap    = 25264,  -- 雷霆一击 r6
	ShieldBlock    = 2565,   -- 盾牌格挡
	ShieldWall     = 871,    -- 盾墙
	LastStand      = 12975,  -- 破釜沉舟
	Taunt          = 355,
	HeroicStrike   = 25286,  -- 英勇打击 r9
	Cleave         = 25231,  -- 顺劈斩 r6
	BattleShout    = 2048,   -- 战斗怒吼 r8
	CommandingShout= 469,    -- 命令怒吼
	DemoShout      = 25202,  -- 挫志怒吼 r6
	Retaliation    = 20230,  -- 反击风暴
	ShieldBash     = 29704,  -- 盾击 r4（打断，手动）
}

local function tex(name) return GetSpellTexture(name) end

local ActionList = {
	{ 9000001, "macro", Engine.getBurstDynamicPart(), tex("战斗怒吼") },
	{ ID.ShieldSlam, "macro", "/cast 盾牌猛击", tex("盾牌猛击") },
	{ ID.Revenge, "macro", "/cast 复仇", tex("复仇") },
	{ ID.Devastate, "macro", "/cast 毁灭打击", tex("毁灭打击") },
	{ ID.Sunder, "macro", "/cast 破甲攻击", tex("破甲攻击") },
	{ ID.ThunderClap, "macro", "/cast 雷霆一击", tex("雷霆一击") },
	{ ID.ShieldBlock, "macro", "/cast 盾牌格挡", tex("盾牌格挡") },
	{ ID.HeroicStrike, "macro", "/cast 英勇打击", tex("英勇打击") },
	{ ID.Cleave, "macro", "/cast 顺劈斩", tex("顺劈斩") },
	{ ID.ShieldBash, "macro", "/cast 盾击", tex("盾击") },
	{ ID.Taunt, "macro", "/cast 嘲讽", tex("嘲讽") },
	{ ID.ShieldWall, "macro", "/cast 盾墙", tex("盾墙") },
	{ ID.LastStand, "macro", "/cast 破釜沉舟", tex("破釜沉舟") },
	{ ID.Retaliation, "macro", "/cast 反击风暴", tex("反击风暴") },
	{ ID.DemoShout, "macro", "/cast 挫志怒吼", tex("挫志怒吼") },
	{ ID.CommandingShout, "macro", "/cast 命令怒吼", tex("命令怒吼") },
	{ ID.BattleShout, "macro", "/cast 战斗怒吼", tex("战斗怒吼") },
	{ 6603, "macro", "/startattack" },
}

local function hpPct(unit)
	unit = unit or "target"
	if not UnitExists(unit) then return 100 end
	local m = UnitHealthMax(unit)
	if not m or m <= 0 then return 100 end
	return UnitHealth(unit) / m * 100
end

local function rage()
	if UnitPower then
		local p = UnitPower("player", 1)
		if p then return p end
	end
	return 0
end

local function winSec() return (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000 end
local function cd(id) return Engine.getSpellCD(id) or 0 end
local function ready(id, cost)
	if cost and rage() < cost then return false end
	if not Engine.isUsable(id) then return false end
	return cd(id) <= winSec()
end
local function haveBuff(id) return (Engine.getBuff("player", id, "HELPFUL|PLAYER") or 0) > 0 end
local function aoeCount()
	if not config.SmartAOE then return 1 end
	return Engine.getAOECount and Engine.getAOECount() or 1
end

-- 仇恨丢失判定: 目标当前攻击对象不是自己且自己不是高仇恨时嘲讽
local function lostAggro()
	if not config.autoTaunt or not UnitExists("target") or not UnitThreatSituation then return false end
	local sit = UnitThreatSituation("player", "target")
	return sit ~= nil and sit < 2
end

local function APLCallback()
	local win = winSec()
	local isCombat = UnitAffectingCombat("player")
	local aoe = aoeCount()

	if not isCombat then
		if not haveBuff(ID.BattleShout) and Engine.isSpellKnown(ID.BattleShout) and Engine.isUsable(ID.BattleShout) then
			return ID.BattleShout
		end
		return 6603
	end
	if not UnitExists("target") or UnitIsDead("target") then return 6603 end

	-- 0) 嘲讽抢回仇恨
	if lostAggro() and ready(ID.Taunt) then return ID.Taunt end

	-- 1) 自保链: 盾墙(30%) > 破釜沉舟(35%)
	if hpPct("player") < config.selfSaveHealthPercent and ready(ID.ShieldWall) then return ID.ShieldWall end
	if hpPct("player") < math.max(config.selfSaveHealthPercent, 35) and ready(ID.LastStand) then return ID.LastStand end

	-- 2) 盾牌格挡：怒气>=10 且无 buff 时维持（5s CD/10s buff）
	if config.autoShieldBlock and rage() >= 10 and not haveBuff(ID.ShieldBlock) and ready(ID.ShieldBlock) then
		return ID.ShieldBlock
	end

	-- 3) 盾牌猛击：卡CD（20怒）
	if ready(ID.ShieldSlam, 20) then return ID.ShieldSlam end

	-- 4) 复仇：卡CD（15怒；isUsable 仅在格挡/闪避/招架 proc 后为真）
	if ready(ID.Revenge, 15) then return ID.Revenge end

	-- 5) 挫志怒吼：维持减攻（10怒，无 buff 时）
	if Engine.isSpellKnown(ID.DemoShout) and not haveBuff(ID.DemoShout) and rage() >= 10 and ready(ID.DemoShout) then
		return ID.DemoShout
	end

	-- 6) AOE: 雷霆一击（20怒，2+目标）
	if aoe >= 2 and ready(ID.ThunderClap, 20) then return ID.ThunderClap end

	-- 7) 毁灭打击叠破甲/仇恨填充（15怒）；未学则破甲兜底
	if Engine.isSpellKnown(ID.Devastate) then
		if ready(ID.Devastate, 15) then return ID.Devastate end
	elseif ready(ID.Sunder, 15) then
		return ID.Sunder
	end

	-- 8) 怒气倾泻: 多目标顺劈 > 单体英勇（不抢盾猛/复仇前一刀）
	if aoe >= 2 and Engine.isSpellKnown(ID.Cleave) and rage() >= config.heroicStrikeRage and ready(ID.Cleave) then
		return ID.Cleave
	end
	if rage() >= config.heroicStrikeRage and ready(ID.HeroicStrike) and cd(ID.ShieldSlam) > 1.5 then
		return ID.HeroicStrike
	end

	-- 9) 非战斗/无怒兜底：命令怒吼 > 战斗怒吼
	if not haveBuff(ID.CommandingShout) and Engine.isSpellKnown(ID.CommandingShout) and Engine.isUsable(ID.CommandingShout) then
		return ID.CommandingShout
	end
	if not haveBuff(ID.BattleShout) and Engine.isUsable(ID.BattleShout) then return ID.BattleShout end

	return 6603
end

HuaGuDuo.APL_ProtWarrior = {
	enabled = true,
	ActionList = ActionList,
	Callback = rangeGuard(APLCallback),
	Name = "防护战士(TBC威胁循环)",
	config = config,
	Specials = { { 9000001, "防护爆发(饰品/药水)", "auto" } },
	debug = function()
		return string.format("怒气=%d AOE=%d 盾猛CD=%.1fs 复仇CD=%.1fs 毁灭CD=%.1fs 格挡=%s",
			rage(),
			aoeCount(),
			cd(ID.ShieldSlam), cd(ID.Revenge), cd(ID.Devastate),
			tostring(haveBuff(ID.ShieldBlock)))
	end,
}
HuaGuDuo.APL_ProtWarrior.key = "WARRIOR:PROTECTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.PROTECTION = HuaGuDuo.APL_ProtWarrior
return HuaGuDuo.APL_ProtWarrior
