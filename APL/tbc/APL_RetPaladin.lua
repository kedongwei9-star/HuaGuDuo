--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
local Engine = HuaGuDuo.Engine
--[[
  惩戒骑 Retribution APL (TBC 2.5.x)
  循环来源: wowsims/tbc paladin/retribution + Wowhead TBC Retribution Paladin（起手/目标数/蓝量断点）
  核心: 愤怒之锤(<20%) > 十字军打击(6s) > 审判(10s, 需圣印) > 圣印维持/圣印舞 > 奉献/驱邪 > 神圣愤怒;
        复仇之怒+饰品+药水进爆发宏, 目标还会活>10s 才开.
  仇恨/蓝量门控: 奉献按蓝量/目标数分级, 驱邪仅亡灵恶魔(客户端 isUsable 自动置灰), 低蓝自动切智慧圣印.
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Ret then return HuaGuDuo.APL_Ret end

local config = {
	autoBurst = true,         -- 专精爆发总开关（必含，与 Loader BurstDefs 绑定）
	enableSealTwisting = true,-- 圣印舞(审判后自动补圣印; 完整 SoC-on-swing 需挥杆计时, 此处按节奏简化)
	useConsecration = true,   -- 奉献填充(按蓝量/目标数)
	useExorcism = true,       -- 驱邪(仅亡灵/恶魔)
	useHolyWrath = true,      -- 神圣愤怒(仅亡灵/恶魔 AOE)
}

local WAParam = { config = config }

local SpellId = {
	CrusaderStrike   = 35395,  -- 十字军打击
	Judgment         = 20271,  -- 审判
	SealOfBlood      = 31892,  -- 鲜血圣印（部落）
	SealOfCommand    = 20375,  -- 命令圣印（联盟）
	SealOfVengeance   = 31801,  -- 复仇圣印
	SealOfWisdom     = 27166,  -- 智慧圣印（低蓝回蓝）
	Consecration     = 27173,  -- 奉献 r6
	Exorcism         = 27138,  -- 驱邪术 r7
	HolyWrath        = 27139,  -- 神圣愤怒 r3
	HammerOfWrath    = 27180,  -- 愤怒之锤 r4
	AvengingWrath    = 31884,  -- 复仇之怒
}

local AuraId = {
	AvengingWrath = 31884,
}

local function burstBody()
	local db = HuaGuDuoDB
	local body = ""
	if not (db and db.autoBurst == false) then body = body .. "/cast 复仇之怒\n" end
	return body .. Engine.getBurstDynamicPart()
end

local ActionList = {
	{ 9000001, "macro", burstBody(), GetSpellTexture("复仇之怒") },
	{ SpellId.HammerOfWrath,   "spell", "愤怒之锤" },
	{ SpellId.CrusaderStrike,  "spell", "十字军打击" },
	{ SpellId.Judgment,        "spell", "审判" },
	{ SpellId.SealOfBlood,     "spell", "鲜血圣印" },
	{ SpellId.SealOfCommand,   "spell", "命令圣印" },
	{ SpellId.SealOfVengeance, "spell", "复仇圣印" },
	{ SpellId.SealOfWisdom,    "spell", "智慧圣印" },
	{ SpellId.Consecration,    "spell", "奉献" },
	{ SpellId.Exorcism,        "spell", "驱邪术" },
	{ SpellId.HolyWrath,       "spell", "神圣愤怒" },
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
local function manaPct() return Engine.manaPct(0) or 0 end
local function ttd() return Engine.getTargetDeadTime() or 999 end
local function aoeCount() return Engine.getAOECount and Engine.getAOECount() or 1 end
-- 驱邪/神圣愤怒只对亡灵/恶魔有效：真实客户端 IsUsableSpell 会置灰，但离线台未建模目标类型，
-- 这里显式用 UnitCreatureType 门控（nil 时放行，仅离线台会返回 nil）
local function undeadOrDemon()
	if not UnitExists("target") then return false end
	local t = UnitCreatureType and UnitCreatureType("target")
	if not t then return true end
	return t == "亡灵" or t == "恶魔" or t == "Undead" or t == "Demon"
end

-- 期望圣印：低蓝用智慧圣印回蓝，否则按阵营选择（鲜血/命令/复仇）
local function desiredSeal()
	if manaPct() < 15 and known(SpellId.SealOfWisdom) then return SpellId.SealOfWisdom end
	local s = Engine.pickSeal and Engine.pickSeal()
	if s and known(s) then return s end
	if known(SpellId.SealOfBlood) then return SpellId.SealOfBlood end
	if known(SpellId.SealOfCommand) then return SpellId.SealOfCommand end
	return SpellId.SealOfVengeance
end

local function APLCallback_Ret()
	if not UnitExists("target") or UnitIsDead("target") then return 6603 end
	local hp = Engine.targetHpPct("target") or 100
	local win = winSec()
	local seal = desiredSeal()
	local sealUp = haveBuff(seal)

	-- 1) 爆发：复仇之怒就绪或饰品就绪，且目标还会活>10s
	if config.autoBurst and ttd() > 10 then
		if ready(SpellId.AvengingWrath) or (Engine.hasAnyBurstReady and Engine.hasAnyBurstReady()) then
			return 9000001
		end
	end

	-- 2) 愤怒之锤：<20% 最高优先
	if hp < 20 and known(SpellId.HammerOfWrath) and ready(SpellId.HammerOfWrath) then
		return SpellId.HammerOfWrath
	end

	-- 3) 圣印维持：审判会吃掉圣印，先行补当前期望圣印
	if not sealUp then
		if Engine.isUsable(seal) then return seal end
		if Engine.isUsable(SpellId.SealOfBlood) then return SpellId.SealOfBlood end
		if Engine.isUsable(SpellId.SealOfCommand) then return SpellId.SealOfCommand end
	end

	-- 4) 十字军打击：卡CD（6s）
	if ready(SpellId.CrusaderStrike) then return SpellId.CrusaderStrike end

	-- 5) 审判：卡CD（10s，圣印存在才可用）
	if sealUp and ready(SpellId.Judgment) then return SpellId.Judgment end

	-- 6) 奉献：多目标(>=2)且蓝>30%；单体蓝>65% 才填
	if config.useConsecration and known(SpellId.Consecration) then
		local aoe = aoeCount()
		local floor = (aoe >= 2) and 30 or 65
		if manaPct() > floor and ready(SpellId.Consecration) then return SpellId.Consecration end
	end

	-- 7) 驱邪：仅亡灵/恶魔，蓝>25%
	if config.useExorcism and undeadOrDemon() and known(SpellId.Exorcism) and manaPct() > 25 and ready(SpellId.Exorcism) then
		return SpellId.Exorcism
	end

	-- 8) 神圣愤怒：仅亡灵/恶魔 AOE，蓝>30%，2+目标
	if config.useHolyWrath and undeadOrDemon() and aoeCount() >= 2 and known(SpellId.HolyWrath) and manaPct() > 30 and ready(SpellId.HolyWrath) then
		return SpellId.HolyWrath
	end

	-- 9) 圣印舞：审判后立刻回补（蓝量允许时），提高圣印覆盖率
	if config.enableSealTwisting and not sealUp and manaPct() > 12 and Engine.isUsable(seal) then
		return seal
	end

	return 6603
end

HuaGuDuo.APL_Ret = {
	enabled = true,
	ActionList = ActionList,
	Callback = APLCallback_Ret,
	Name = "wowsims/tbc 标准",
	config = config,
	Specials = { { 9000001, "爆发(复仇之怒/饰品)", "auto" } },
	debug = function()
		return string.format("圣印=%s 翅膀=%s 血量=%.0f%% 法力=%.0f%% CS-CD=%.1f 审判-CD=%.1f AOE=%d",
			tostring(Engine.hasSeal and Engine.hasSeal("player")), tostring(haveBuff(AuraId.AvengingWrath)),
			Engine.targetHpPct("target") or 0, manaPct(),
			cd(SpellId.CrusaderStrike), cd(SpellId.Judgment), aoeCount())
	end,
}
HuaGuDuo.APL_Ret.key = "PALADIN:RETRIBUTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PALADIN = HuaGuDuo.APLs.PALADIN or {}
HuaGuDuo.APLs.PALADIN.RETRIBUTION = HuaGuDuo.APL_Ret
return HuaGuDuo.APL_Ret
