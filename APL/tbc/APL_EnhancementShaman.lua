--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  增强萨满 Enhancement Shaman APL（燃烧的远征周年服 2.5.x / TBC）
  参考: wowsims/tbc shaman enhancement + Hekili-TBC 增强萨；技能ID经 TalentEmuX/Data/bcc.lua 校验
  TBC 真实机制:
    - 风暴打击(17364, 10s CD) 为主优先级, 命中后获得"风暴打击"debuff(+20%自然伤害)；
    - 地震术(25454, 6s CD) 与烈焰/冰霜震击共享震击CD；AOE 用闪电链(25442)；
    - 萨满之怒(30823, 2min) 回蓝；嗜血/英勇(2825/32182) 按阵营；
    - 火图腾槽 灼热(25533)/熔岩(25552) 用 GetTotemInfo(1) 管理, 不重复插图腾；
    - 无熔岩猛击/野性之魂/漩涡武器(WLK机制)；双持法伤/攻强混合, 默认以物理为主。
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Enhancement then return HuaGuDuo.APL_Enhancement end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]

local config = {
    autoBurst = true,
    autoLust = false,          -- 嗜血/英勇是团队CD, 默认关闭, 由团长/玩家手动开
    useStormstrike = true,
    useChainLightning = true,  -- 2+目标
    useSearingTotem = true,
    useTotems = true,          -- 空气/大地/水槽图腾维护
    useWaterShield = true,     -- 水之护盾常驻回蓝
    aoeThreshold = 3,
    shamanisticRageAt = 50,    -- 法力低于该百分比用萨满之怒(2min)
}

local WAParam = { config = config }

local SpellId = {
    Stormstrike     = 17364, -- 风暴打击
    EarthShock      = 25454, -- 地震术 rank8
    FlameShock      = 25457, -- 烈焰震击 rank8
    FrostShock      = 25464, -- 冰霜震击 rank6
    ChainLightning  = 25442, -- 闪电链 rank6
    LightningBolt   = 25449, -- 闪电箭 rank12 (远程补刀)
    ShamanisticRage = 30823, -- 萨满之怒
    SearingTotem    = 25533, -- 灼热图腾
    MagmaTotem      = 25552, -- 熔岩图腾
    WindfuryTotem   = 25587, -- 风怒图腾(空气槽)
    GraceOfAir      = 25359, -- 风之优雅图腾(空气槽兜底)
    StrengthOfEarth = 25528, -- 大地之力图腾(大地槽)
    ManaSpring      = 25570, -- 法力之泉图腾(水槽)
    WaterShield     = 33736, -- 水之护盾 r2
    Bloodlust       = 2825,
    Heroism         = 32182,
}

local AuraId = {
    StormstrikeDebuff = 17364,
    WaterShield = 33736,
}

local burstDb = HuaGuDuoDB
local SrMacro = ""
local LustMacro = ""
if not (burstDb and burstDb.autoBurst == false) then
    SrMacro = "/cast 萨满之怒\n"
    if UnitFactionGroup and UnitFactionGroup("player") == "Horde" then
        LustMacro = "/cast 嗜血\n"
    else
        LustMacro = "/cast 英勇\n"
    end
end
SrMacro = SrMacro .. Engine.getBurstDynamicPart() .. ""

local ActionList = {
    { 9000001, "macro", SrMacro, GetSpellTexture(SpellId.ShamanisticRage) },
    { 9000002, "macro", LustMacro, GetSpellTexture(SpellId.Bloodlust) },
    { SpellId.Stormstrike,  "spell", "风暴打击" },
    { SpellId.EarthShock,   "spell", "地震术" },
    { SpellId.FlameShock,   "spell", "烈焰震击" },
    { SpellId.FrostShock,   "spell", "冰霜震击" },
    { SpellId.ChainLightning, "spell", "闪电链" },
    { SpellId.LightningBolt,  "spell", "闪电箭" },
    { SpellId.SearingTotem, "spell", "灼热图腾" },
    { SpellId.MagmaTotem,   "spell", "熔岩图腾" },
    { SpellId.WindfuryTotem, "spell", "风怒图腾" },
    { SpellId.GraceOfAir,   "spell", "风之优雅图腾" },
    { SpellId.StrengthOfEarth, "spell", "大地之力图腾" },
    { SpellId.ManaSpring,   "spell", "法力之泉图腾" },
    { SpellId.WaterShield,  "spell", "水之护盾" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function cd(id)
    return Engine.getSpellCD(id) or 0
end
local function winSec()
    return (Engine.getSpellQueueWindow and Engine.getSpellQueueWindow())
        or ((tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000)
end
local function ready(id)
    return Engine.isUsable(id) and cd(id) <= winSec()
end
local function aoeCount(range)
    return tonumber(Engine.getAOECount and Engine.getAOECount(range)) or 0
end
local function manaPct()
    return tonumber(Engine.manaPct()) or 100
end
local function known(id)
    return Engine.isSpellKnown and Engine.isSpellKnown(id) or false
end
local function haveBuff(id)
    return (Engine.getBuff("player", id, "HELPFUL|PLAYER") or 0) > 0
end

local function fireTotemInfo()
    local ok, have, name, startTime, duration = pcall(GetTotemInfo, 1)
    if ok and have and name and name ~= "" then
        local left = 0
        if startTime and duration and duration > 0 then
            left = duration - (GetTime() - startTime)
        end
        return name, left
    end
    return nil, 0
end

local function totemLeft(slot)
    if not GetTotemInfo then return nil, 0 end
    local ok, have, name, startTime, duration = pcall(GetTotemInfo, slot)
    if not (ok and have and name and name ~= "") then return nil, 0 end
    local left = 0
    if startTime and duration and duration > 0 then
        left = duration - (GetTime() - startTime)
    end
    return name, left
end

-- ===== 决策 =====
local function APLCallback_Enhancement()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end

    local win = winSec()
    local mana = manaPct()
    local aoe = aoeCount(30)

    -- 0) 萨满之怒回蓝(2min, 法力偏低时)
    if config.autoBurst and known(SpellId.ShamanisticRage)
        and mana < (tonumber(config.shamanisticRageAt) or 80)
        and cd(SpellId.ShamanisticRage) <= win then
        return 9000001
    end

    -- 1) 嗜血/英勇（默认关闭；开启时只在长战斗、进战后开一次）
    if config.autoLust and UnitAffectingCombat("player") then
        local lustId = (known(SpellId.Bloodlust) and SpellId.Bloodlust) or SpellId.Heroism
        if known(lustId) and cd(lustId) <= win and (Engine.getTargetDeadTime() or 999) > 30 then
            return 9000002
        end
    end

    -- 1.5) 水之护盾常驻（增强核心回蓝，掉了就补）
    if config.useWaterShield and not haveBuff(AuraId.WaterShield) and ready(SpellId.WaterShield) then
        return SpellId.WaterShield
    end

    -- 1.6) 空气/大地/水槽图腾维护（剩余<3s 或无图腾）
    if config.useTotems then
        local aName, aLeft = totemLeft(4)
        if (not aName or aLeft <= 3) and known(SpellId.WindfuryTotem) and ready(SpellId.WindfuryTotem) then
            return SpellId.WindfuryTotem
        end
        local eName, eLeft = totemLeft(2)
        if (not eName or eLeft <= 3) and known(SpellId.StrengthOfEarth) and ready(SpellId.StrengthOfEarth) then
            return SpellId.StrengthOfEarth
        end
        local wName, wLeft = totemLeft(3)
        if (not wName or wLeft <= 3) and known(SpellId.ManaSpring) and ready(SpellId.ManaSpring) then
            return SpellId.ManaSpring
        end
    end

    -- 2) 火图腾槽: 3+目标熔岩图腾, 否则灼热图腾
    if config.useSearingTotem then
        local ftName, ftLeft = fireTotemInfo()
        if aoe >= (tonumber(config.aoeThreshold) or 3) and known(SpellId.MagmaTotem) then
            if ftName ~= "熔岩图腾" or ftLeft <= 2 then
                if ready(SpellId.MagmaTotem) then return SpellId.MagmaTotem end
            end
        elseif known(SpellId.SearingTotem) then
            if ftName ~= "灼热图腾" or ftLeft <= 2 then
                if ready(SpellId.SearingTotem) then return SpellId.SearingTotem end
            end
        end
    end

    -- 3) 风暴打击(主CD, 近战范围, isUsable 会做距离检查)
    if config.useStormstrike and known(SpellId.Stormstrike) and ready(SpellId.Stormstrike) then
        return SpellId.Stormstrike
    end

    -- 4) 2+目标: 闪电链
    if config.useChainLightning and aoe >= 2
        and known(SpellId.ChainLightning) and ready(SpellId.ChainLightning) then
        return SpellId.ChainLightning
    end

    -- 5) 地震术(与烈焰/冰霜震击共享6s震击CD)
    if known(SpellId.EarthShock) and mana > 15 and ready(SpellId.EarthShock) then
        return SpellId.EarthShock
    end

    -- 6) 距离过远(>20码)时用闪电箭补刀, 避免站着发呆
    local range = tonumber(Engine.getRange and Engine.getRange("target")) or 999
    if range > 20 and known(SpellId.LightningBolt) and mana > 20 and ready(SpellId.LightningBolt) then
        return SpellId.LightningBolt
    end

    return 6603
end

HuaGuDuo.APL_Enhancement = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Enhancement),
    Name = "wowsims/tbc 增强标准(风暴打击+地震术)",
    config = config,
    Specials = {
        { 9000001, "萨满之怒回蓝(2min)", "auto" },
        { 9000002, "嗜血/英勇(按阵营)", "auto" },
    },
    debug = function()
        local ftName, ftLeft = fireTotemInfo()
        local deb = tonumber((Engine.getDebuff("target", AuraId.StormstrikeDebuff, "HARMFUL"))) or 0
        return string.format("风暴打击CD=%.1fs | 震击CD=%.1fs | 风暴debuff=%.1fs | 火图腾=%s(%.0fs) | 目标数=%d | 法力=%.0f%%",
            cd(SpellId.Stormstrike), cd(SpellId.EarthShock), deb,
            tostring(ftName or "无"), ftLeft, aoeCount(30), manaPct())
    end,
}
HuaGuDuo.APL_Enhancement.key = "SHAMAN:ENHANCEMENT"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.ENHANCEMENT = HuaGuDuo.APL_Enhancement
return HuaGuDuo.APL_Enhancement
