--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  狂暴战 Fury Warrior APL（经典60 Era 1.15.9 / NGA经典60公认循环自建）
  循环来源: 无正版Hekili(Era从未支持); 法术ID取自 wowsims/classic(SoD) 纯60技能, 循环按 NGA 经典60狂暴战标准自建。
  资源: 怒气(Rage, UnitPower=1)。核心: 嗜血卡CD + 旋风斩 + 斩杀期(<20% 怒优先斩杀) +
        英勇打击泄怒; 死亡之愿爆发(+20%伤害, 双持)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Fury then return HuaGuDuo.APL_Fury end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst = true,      -- 专精爆发总开关（必含，与 Loader BurstDefs 绑定）
    useHeroicStrike = true,-- 英勇打击泄怒(怒气>=阈值 时排队, 不占GCD)
    hsRageThreshold = 50,  -- 英勇打击泄怒怒气阈值
}

local WAParam = { config = config }

-- 技能ID表（wowsims/classic Go 源码 SpellID; 纯60存在技能）
local SpellId = {
    Bloodthirst   = 23894,  -- 嗜血（bloodthirst.go:16, fury核心6s CD）
    Whirlwind     = 1680,   -- 旋风斩（whirlwind.go:14）
    Execute       = 20662,  -- 斩杀（execute.go:11, <20%血）
    HeroicStrike  = 11567,  -- 英勇打击 rank8（heroic_strike_cleave.go:9, 非AQ默认; 泄怒）
    DeathWish     = 12292,  -- 死亡之愿（sweeping_strikes.go:50 talents登记; fury爆发+20%伤害）
    BattleShout   = 11551,  -- 战斗怒吼 rank6/lvl60（core buffs.go:1401 BattleShoutSpellId[6]）
}
-- 光环ID表
local AuraId = {
    BattleShout = 11551,  -- 战斗怒吼 buff
    DeathWish   = 12292,  -- 死亡之愿 buff
}

-- 爆发宏（§3模板）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 死亡之愿\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（§2契约：含6603平砍行与9000001爆发占位行）
local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("死亡之愿") },
    { SpellId.Execute,       "spell", "斩杀" },
    { SpellId.Bloodthirst,   "spell", "嗜血" },
    { SpellId.Whirlwind,     "spell", "旋风斩" },
    { SpellId.HeroicStrike,  "spell", "英勇打击" },
    { SpellId.BattleShout,   "spell", "战斗怒吼" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function cd(id)
    local c = Engine.getSpellCD(id) or 0
    local g = Engine.getGCD() or 0
    return math.max(0, c - g)
end
local function winSec()
    return Engine.getSpellQueueWindow and Engine.getSpellQueueWindow()
        or ((tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000)
end
local function haveBuff(id)
    return (Engine.getBuff("player", id, "HELPFUL|PLAYER")) ~= nil
end
local function ready(id)
    return Engine.isUsable(id) and (cd(id) <= winSec())
end
local function rage()
    return UnitPower("player", 1) or 0   -- 怒气
end

-- ===== 决策 =====
local function APLCallback_Fury()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end
    local hpPct = Engine.targetHpPct("target") or 100
    local r = rage()
    local executePhase = hpPct < 20

    -- 0) 战斗怒吼：身上没怒吼时补
    if not haveBuff(AuraId.BattleShout) and Engine.isSpellKnown(SpellId.BattleShout)
        and Engine.isUsable(SpellId.BattleShout) then
        return SpellId.BattleShout
    end
    -- 1) 斩杀期(<20%)：怒气优先给斩杀
    if executePhase and Engine.isSpellKnown(SpellId.Execute) and ready(SpellId.Execute) then
        return SpellId.Execute
    end
    -- 2) 嗜血：卡CD（核心, 6s CD）
    if Engine.isSpellKnown(SpellId.Bloodthirst) and ready(SpellId.Bloodthirst) then
        return SpellId.Bloodthirst
    end
    -- 3) 旋风斩：卡CD
    if Engine.isSpellKnown(SpellId.Whirlwind) and ready(SpellId.Whirlwind) then
        return SpellId.Whirlwind
    end
    -- 4) 英勇打击：泄怒（怒气超阈值时排队; 不占GCD, 由下次平砍触发）
    if config.useHeroicStrike and r >= config.hsRageThreshold
        and Engine.isSpellKnown(SpellId.HeroicStrike) and Engine.isUsable(SpellId.HeroicStrike) then
        return SpellId.HeroicStrike
    end
    -- 5) 兜底：平砍
    return 6603
end

-- ===== 注册（§6）=====
HuaGuDuo.APL_Fury = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Fury,
    Name = "NGA经典60标准(wowsims/classic ID溯源)",
    config = config,
    Specials = {
        { 9000001, "爆发(死亡之愿)", "auto" },
    },
    debug = function()
        return string.format("怒气=%d 血量=%.0f%% 死亡之愿=%s 嗜血CD=%.1f 怒吼=%s",
            rage(), Engine.targetHpPct("target") or 0,
            tostring(haveBuff(AuraId.DeathWish)),
            Engine.getSpellCD(SpellId.Bloodthirst) or 0, tostring(haveBuff(AuraId.BattleShout)))
    end,
}
HuaGuDuo.APL_Fury.key = "WARRIOR:FURY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.FURY = HuaGuDuo.APL_Fury
return HuaGuDuo.APL_Fury
