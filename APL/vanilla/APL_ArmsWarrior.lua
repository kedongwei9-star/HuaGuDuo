--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  武器战 Arms Warrior APL（经典60 Era 1.15.9 / NGA经典60公认循环自建）
  循环来源: 无正版Hekili(Era从未支持); 法术ID取自 wowsims/classic(SoD) 纯60技能, 循环按 NGA 经典60武器战标准自建。
  资源: 怒气(Rage, UnitPower=1)。核心: 致死打击卡CD + 撕裂保持 + 压制(躲闪触发) + 旋风斩(AOE) +
        斩杀(<20% 怒全给) + 英勇打击泄怒; 鲁莽爆发。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Arms then return HuaGuDuo.APL_Arms end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst = true,     -- 专精爆发总开关（必含，与 Loader BurstDefs 绑定）
    useRend = true,       -- 保持撕裂(DoT)
    useAoE = true,        -- AOE(>=2目标)优先旋风斩/横扫攻击
    hsRageThreshold = 50, -- 英勇打击泄怒怒气阈值
}

local WAParam = { config = config }

-- 技能ID表（wowsims/classic Go 源码 SpellID; 纯60存在技能, 已剔除SoD符文/409xxx高ID）
local SpellId = {
    MortalStrike   = 21553,  -- 致死打击（mortal_strike.go:15, arms核心6s CD）
    Whirlwind      = 1680,   -- 旋风斩（whirlwind.go:14, fury天赋; AOE顺劈）
    Overpower      = 11585,  -- 压制（overpower.go:11, 躲闪触发; IsUsable仅proc时亮）
    Execute        = 20662,  -- 斩杀（execute.go:11, <20%血, 耗全部额外怒）
    Rend           = 11574,  -- 撕裂 rank4/lvl60（rend.go:19）
    HeroicStrike   = 11567,  -- 英勇打击 rank8（heroic_strike_cleave.go:9, 非AQ默认; 泄怒, 不占GCD）
    Recklessness   = 1719,   -- 鲁莽（recklessness.go:16, arms爆发）
    SweepingStrikes= 12723,  -- 横扫攻击（sweeping_strikes.go:19, AOE）
    BattleShout    = 11551,  -- 战斗怒吼 rank6/lvl60（core buffs.go:1401 BattleShoutSpellId[6]）
}
-- 光环ID表
local AuraId = {
    BattleShout   = 11551,  -- 战斗怒吼 buff（同施放ID）
    Recklessness  = 1719,   -- 鲁莽 buff
}

-- 爆发宏（§3模板）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 鲁莽\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（§2契约：含6603平砍行与9000001爆发占位行）
local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("鲁莽") },
    { SpellId.Execute,        "spell", "斩杀" },
    { SpellId.MortalStrike,   "spell", "致死打击" },
    { SpellId.Whirlwind,      "spell", "旋风斩" },
    { SpellId.Overpower,      "spell", "压制" },
    { SpellId.Rend,           "spell", "撕裂" },
    { SpellId.SweepingStrikes,"spell", "横扫攻击" },
    { SpellId.HeroicStrike,   "spell", "英勇打击" },
    { SpellId.BattleShout,    "spell", "战斗怒吼" },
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
local function APLCallback_Arms()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end
    local hpPct = Engine.targetHpPct("target") or 100
    local r = rage()
    local aoe = (config.useAoE and Engine.getAOECount()) or 0
    local executePhase = hpPct < 20

    -- 0) 战斗怒吼：身上没怒吼时优先补（2min buff）
    if not haveBuff(AuraId.BattleShout) and Engine.isSpellKnown(SpellId.BattleShout)
        and Engine.isUsable(SpellId.BattleShout) then
        return SpellId.BattleShout
    end
    -- 1) 斩杀期(<20%)：怒气全给斩杀
    if executePhase and Engine.isSpellKnown(SpellId.Execute) and ready(SpellId.Execute) then
        return SpellId.Execute
    end
    -- 2) 致死打击：卡CD（核心, 6s CD）
    if Engine.isSpellKnown(SpellId.MortalStrike) and ready(SpellId.MortalStrike) then
        return SpellId.MortalStrike
    end
    -- 3) 压制：躲闪触发(IsUsable仅proc时亮), 怒气不高时打
    if r < 60 and ready(SpellId.Overpower) then
        return SpellId.Overpower
    end
    -- 4) 撕裂：目标身上没撕裂 DoT 时补（保持; <20%斩杀期不补）
    if config.useRend and not executePhase and Engine.isSpellKnown(SpellId.Rend) then
        local rendRemain = Engine.getDebuff("target", SpellId.Rend, "HARMFUL") or 0
        if rendRemain < 2 and r >= 10 and Engine.isUsable(SpellId.Rend) then
            return SpellId.Rend
        end
    end
    -- 5) 旋风斩：CD; AOE 时优先级提前（arms旋风斩为顺劈, 需fury天赋）
    if Engine.isSpellKnown(SpellId.Whirlwind) and ready(SpellId.Whirlwind) then
        return SpellId.Whirlwind
    end
    -- 6) 横扫攻击：AOE 爆发（多目标, 配旋风斩）
    if aoe >= 2 and Engine.isSpellKnown(SpellId.SweepingStrikes)
        and ready(SpellId.SweepingStrikes) then
        return SpellId.SweepingStrikes
    end
    -- 7) 英勇打击：泄怒（怒气超阈值; 不占GCD, 由下次平砍触发; 避免卡致死CD前泄怒）
    if r >= config.hsRageThreshold
        and Engine.isSpellKnown(SpellId.HeroicStrike) and Engine.isUsable(SpellId.HeroicStrike) then
        return SpellId.HeroicStrike
    end
    -- 8) 兜底：平砍
    return 6603
end

-- ===== 注册（§6）=====
HuaGuDuo.APL_Arms = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Arms,
    Name = "NGA经典60标准(wowsims/classic ID溯源)",
    config = config,
    Specials = {
        { 9000001, "爆发(鲁莽)", "auto" },
    },
    debug = function()
        return string.format("怒气=%d 血量=%.0f%% 斩杀期=%s AOE=%d MS-CD=%.1f 怒吼=%s",
            rage(), Engine.targetHpPct("target") or 0, tostring(Engine.targetHpPct("target") < 20),
            Engine.getAOECount() or 0,
            Engine.getSpellCD(SpellId.MortalStrike) or 0, tostring(haveBuff(AuraId.BattleShout)))
    end,
}
HuaGuDuo.APL_Arms.key = "WARRIOR:ARMS"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.ARMS = HuaGuDuo.APL_Arms
return HuaGuDuo.APL_Arms
