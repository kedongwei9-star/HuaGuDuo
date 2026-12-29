--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
local Engine = HuaGuDuo.Engine
--[[
  元素萨 Elemental Shaman APL（TBC 2.5.x）
  来源: wowsims/tbc shaman/elemental + Wowhead TBC Elemental Shaman
  核心: 烈焰震击保持 -> 闪电链(2+目标/蓝量) -> 闪电箭填充; 元素掌握+自然迅捷+火元素图腾+饰品进爆发;
        图腾四槽(天怒/灼热占火, 空气之怒, 法力之泉, 大地之力)按剩余时间补; 水之护盾常驻回蓝.
  说明: 2.5 无雷霆风暴/熔岩爆裂(WLK), 无"天怒图腾"以外的火元素替代; 震击共享6s CD, 只保烈焰.
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Elemental then return HuaGuDuo.APL_Elemental end

local config = {
	autoBurst = true,
	useChainLightning = true,   -- 2+目标
	useFireElemental = true,    -- 火元素图腾(10min)
	useTotems = true,           -- 四槽图腾维护
	useWaterShield = true,
	flameShockRefresh = 3,      -- 烈焰震击剩余<该秒数补(考虑跳数)
	chainLightningMana = 20,    -- 单体闪电链需要的法力%
}

local WAParam = { config = config }

local SpellId = {
	FlameShock      = 25457,  -- 烈焰震击 r8
	EarthShock      = 25454,  -- 地震术 r8
	LightningBolt   = 25449,  -- 闪电箭 r12
	ChainLightning  = 25442,  -- 闪电链 r6
	ElementalMastery= 16166,  -- 元素掌握
	NaturesSwiftness= 16188,  -- 自然迅捷（修正：原17116为WLK错误ID）
	FireElemental   = 2894,   -- 火元素图腾
	TotemOfWrath    = 30706,  -- 天怒图腾（火槽，法伤）
	SearingTotem    = 25533,  -- 灼热图腾（火槽兜底）
	WrathOfAir      = 3738,   -- 空气之怒图腾（空气槽）
	ManaSpring      = 25570,  -- 法力之泉图腾（水槽）
	StrengthOfEarth = 25528,  -- 大地之力图腾（大地槽）
	WaterShield     = 33736,  -- 水之护盾 r2
	Bloodlust       = 2825,
	Heroism         = 32182,
}

local AuraId = {
	FlameShock   = 25457,
	WaterShield  = 33736,
	TotemOfWrath = 30706,
	WrathOfAir   = 3738,
	ManaSpring   = 25570,
	StrengthOfEarth = 25528,
}

local BurstBody = ""
if not (HuaGuDuoDB and HuaGuDuoDB.autoBurst == false) then
	BurstBody = "/cast 元素掌握\n/cast 自然迅捷\n"
end
BurstBody = BurstBody .. Engine.getBurstDynamicPart() .. ""

local ActionList = {
	{ 9000001, "macro", BurstBody, GetSpellTexture("元素掌握") },
	{ 9000002, "macro", "", GetSpellTexture("火元素图腾") },
	{ SpellId.ChainLightning,  "spell", "闪电链" },
	{ SpellId.LightningBolt,   "spell", "闪电箭" },
	{ SpellId.FlameShock,      "spell", "烈焰震击" },
	{ SpellId.EarthShock,      "spell", "地震术" },
	{ SpellId.FireElemental,   "spell", "火元素图腾" },
	{ SpellId.TotemOfWrath,    "spell", "天怒图腾" },
	{ SpellId.SearingTotem,    "spell", "灼热图腾" },
	{ SpellId.WrathOfAir,      "spell", "空气之怒图腾" },
	{ SpellId.ManaSpring,      "spell", "法力之泉图腾" },
	{ SpellId.StrengthOfEarth, "spell", "大地之力图腾" },
	{ SpellId.WaterShield,     "spell", "水之护盾" },
	{ 6603, "macro", "/startattack" },
}

local function cd(id) return Engine.getSpellCD(id) or 0 end
local function winSec() return (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000 end
local function haveBuff(id) return (Engine.getBuff("player", id, "HELPFUL|PLAYER") or 0) > 0 end
local function ready(id) return Engine.isSpellKnown(id) and Engine.isUsable(id) and cd(id) <= winSec() end
local function manaPct() return Engine.manaPct(0) or 100 end
local function aoeCount() return Engine.getAOECount and Engine.getAOECount() or 1 end
local function known(id) return Engine.isSpellKnown and Engine.isSpellKnown(id) or false end

local function totemLeft(slot)
	if not GetTotemInfo then return nil, 0 end
	local ok, have, name, startTime, duration = pcall(GetTotemInfo, slot)
	if not (ok and have) then return nil, 0 end
	local left = 0
	if startTime and duration and duration > 0 then
		left = duration - (GetTime() - startTime)
	end
	return name, left
end
-- 图腾本地节流：2.5 客户端 GetTotemInfo 偶发缺失或 mock 未建模时，防止每帧重复推荐
local lastTotem = {}
local function totemReady(slot)
	return GetTime() - (lastTotem[slot] or -999) > 8
end
local function markTotem(slot)
	lastTotem[slot] = GetTime()
end

local function APLCallback_Elemental()
	if not UnitExists("target") or UnitIsDead("target") then return 6603 end
	local mana = manaPct()
	local aoe = aoeCount()

	-- 0) 水之护盾常驻（回蓝/减伤）
	if config.useWaterShield and not haveBuff(AuraId.WaterShield) and ready(SpellId.WaterShield) then
		return SpellId.WaterShield
	end

	-- 1) 图腾四槽维护（剩余<3s 或无图腾才补，避免GCD浪费）
	if config.useTotems then
		local fName, fLeft = totemLeft(1)
		if (not fName or fLeft <= 3) and totemReady(1) then
			if known(SpellId.TotemOfWrath) and ready(SpellId.TotemOfWrath) then markTotem(1); return SpellId.TotemOfWrath end
			if known(SpellId.SearingTotem) and ready(SpellId.SearingTotem) then markTotem(1); return SpellId.SearingTotem end
		end
		local aName, aLeft = totemLeft(4)
		if (not aName or aLeft <= 3) and totemReady(4) and known(SpellId.WrathOfAir) and ready(SpellId.WrathOfAir) then
			markTotem(4); return SpellId.WrathOfAir
		end
		local wName, wLeft = totemLeft(3)
		if (not wName or wLeft <= 3) and totemReady(3) and known(SpellId.ManaSpring) and ready(SpellId.ManaSpring) then
			markTotem(3); return SpellId.ManaSpring
		end
		local eName, eLeft = totemLeft(2)
		if (not eName or eLeft <= 3) and totemReady(2) and known(SpellId.StrengthOfEarth) and ready(SpellId.StrengthOfEarth) then
			markTotem(2); return SpellId.StrengthOfEarth
		end
	end

	-- 2) 爆发：元素掌握/自然迅捷/饰品；火元素图腾单独(长CD)
	if config.autoBurst and (Engine.getTargetDeadTime() or 999) > 10 then
		if config.useFireElemental and known(SpellId.FireElemental) and ready(SpellId.FireElemental)
			and (Engine.getTargetDeadTime() or 999) > 25 then
			return SpellId.FireElemental
		end
		if ready(SpellId.ElementalMastery) or (Engine.hasAnyBurstReady and Engine.hasAnyBurstReady()) then
			return 9000001
		end
	end

	-- 3) 烈焰震击：剩余<刷新阈值才补，避免吞跳
	if known(SpellId.FlameShock) then
		local remain = Engine.getDebuff("target", AuraId.FlameShock, "HARMFUL") or 0
		if remain < (tonumber(config.flameShockRefresh) or 3) and mana > 15 and ready(SpellId.FlameShock) then
			return SpellId.FlameShock
		end
	end

	-- 4) 闪电链：2+目标卡CD；单体仅蓝量充足(>阈值)时作为高DPCT填充
	if config.useChainLightning and known(SpellId.ChainLightning) and ready(SpellId.ChainLightning) then
		if aoe >= 2 then return SpellId.ChainLightning end
		if mana > (tonumber(config.chainLightningMana) or 20) and cd(SpellId.ChainLightning) <= winSec() then
			return SpellId.ChainLightning
		end
	end

	-- 5) 闪电箭填充
	if known(SpellId.LightningBolt) and mana > 5 and ready(SpellId.LightningBolt) then
		return SpellId.LightningBolt
	end

	-- 6) 蓝枯竭但震击CD空转：地震术只在高蓝时用，避免空蓝
	if known(SpellId.EarthShock) and mana > 25 and ready(SpellId.EarthShock) then
		return SpellId.EarthShock
	end

	return 6603
end

HuaGuDuo.APL_Elemental = {
	enabled = true,
	ActionList = ActionList,
	Callback = APLCallback_Elemental,
	Name = "wowsims/tbc 标准",
	config = config,
	Specials = {
		{ 9000001, "爆发(元素掌握/自然迅捷)", "auto" },
		{ SpellId.FireElemental, "火元素图腾", "auto" },
	},
	debug = function()
		return string.format("烈焰=%.1fs 链CD=%.1f 法力=%.0f%% AOE=%d 水盾=%s",
			Engine.getDebuff("target", AuraId.FlameShock, "HARMFUL") or 0,
			cd(SpellId.ChainLightning), manaPct(), aoeCount(), tostring(haveBuff(AuraId.WaterShield)))
	end,
}
HuaGuDuo.APL_Elemental.key = "SHAMAN:ELEMENTAL"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.ELEMENTAL = HuaGuDuo.APL_Elemental
return HuaGuDuo.APL_Elemental
