--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  冰霜法师 Frost Mage APL（燃烧的远征周年服 2.5.x / TBC）
  参考: wowsims/tbc mage 冰霜循环 + Hekili-TBC 冰法；技能ID经本机 TalentEmuX/Data/bcc.lua 校验
  TBC 真实机制:
    - 主力寒冰箭(27072 rank13)；冰枪术(30455)仅对"被冻结"目标三倍伤害；
    - 冰冷血脉(12472, 3min) + 召唤水元素(31687, 41点冰霜天赋) + 急速冷却(11958, 重置冰系CD)；
    - 无寒冰指/深度冻结(WLK特有)；碎冰(Shatter)只提升对被冻结目标的暴击，非新技能。
  实现要点: 全部走名称桥(Engine.resolveID/isSpellKnown)，APL只写最高rank ID，实机自动解析到已学rank。
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Frost then return HuaGuDuo.APL_Frost end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,            -- 冰冷血脉爆发
    useWaterElemental = true,    -- 召唤水元素(41点冰霜天赋)
    useColdSnap = true,          -- 急速冷却重置冰冷血脉
    useIceLance = true,          -- 冻结目标打冰枪术
    useConeOfCold = true,        -- 3+目标且近身时冰锥术
    useEvocation = true,         -- 低蓝唤醒
}

local WAParam = { config = config }

-- 技能ID表 (TBC 2.5.x 最高rank; 来源: bcc.lua + wowsims/tbc)
local SpellId = {
    Frostbolt            = 27072, -- 寒冰箭 rank13
    IceLance             = 30455, -- 冰枪术(TBC新增, 对冻结目标3倍)
    ConeOfCold           = 27087, -- 冰锥术 rank6
    IcyVeins             = 12472, -- 冰冷血脉
    SummonWaterElemental = 31687, -- 召唤水元素(41点天赋)
    ColdSnap             = 11958, -- 急速冷却
    Evocation            = 12051, -- 唤醒
    IceBarrier           = 33405, -- 寒冰护体 rank6(手动/防御按钮)
}

local AuraId = {
    IcyVeins = 12472,
    IceBarrier = 33405,
    -- 被冻结: 水元素冰冻(33395) + 冰霜新星各rank(122/865/6131/10230/27088)
    Frozen   = { 33395, 122, 865, 6131, 10230, 27088 },
}

-- 爆发宏: 冰冷血脉 + 饰品/种族动态部分
local burstDb = HuaGuDuoDB
local BurstMacroBody = ""
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 冰冷血脉\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. ""

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture(SpellId.IcyVeins) },
    { SpellId.IcyVeins,             "spell", "冰冷血脉" },
    { SpellId.SummonWaterElemental, "spell", "召唤水元素" },
    { SpellId.ColdSnap,             "spell", "急速冷却" },
    { SpellId.IceLance,             "spell", "冰枪术" },
    { SpellId.ConeOfCold,           "spell", "冰锥术" },
    { SpellId.Frostbolt,            "spell", "寒冰箭" },
    { SpellId.IceBarrier,           "spell", "寒冰护体" },
    { SpellId.Evocation,            "spell", "唤醒" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function cd(id)
    -- 纯CD: max(0,CD-GCD) 会提前推荐仍在冷却的技能, 客户端按 max(CD,GCD) 判定拒绝 → fizzle
    return Engine.getSpellCD(id) or 0
end
local function winSec()
    return (Engine.getSpellQueueWindow and Engine.getSpellQueueWindow())
        or ((tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000)
end
local function ready(id)
    return Engine.isUsable(id) and cd(id) <= winSec()
end
local function buffRemain(id)
    return tonumber((Engine.getBuff("player", id, "HELPFUL|PLAYER"))) or 0
end
local function debuffRemain(id)
    if type(id) == "table" then
        for i = 1, #id do
            local r = tonumber((Engine.getDebuff("target", id[i], "HARMFUL"))) or 0
            if r > 0 then return r end
        end
        return 0
    end
    return tonumber((Engine.getDebuff("target", id, "HARMFUL"))) or 0
end
local function aoeCount()
    return tonumber(Engine.getAOECount and Engine.getAOECount()) or 0
end
local function manaPct()
    return tonumber(Engine.manaPct()) or 100
end
local function known(id)
    return Engine.isSpellKnown and Engine.isSpellKnown(id) or false
end
local function targetRange()
    return tonumber(Engine.getRange and Engine.getRange("target")) or 999
end

-- 本地节流（mock 里 TBC 法术 CD 多为 0，避免每帧洪泛推荐）
local lastIcyVeinsAt = -999
local lastWaterAt = -999
local lastColdSnapAt = -999
local lastBarrierAt = -999

-- ===== 决策 =====
local function APLCallback_Frost()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end

    local win = winSec()
    local aoe = aoeCount()
    local ttd = tonumber(Engine.getTargetDeadTime and Engine.getTargetDeadTime()) or 999

    -- 0) 低蓝唤醒: 脱手引导回蓝(身上无冰冷血脉更佳)
    if config.useEvocation and manaPct() < 12
        and buffRemain(AuraId.IcyVeins) <= 0 and ready(SpellId.Evocation) then
        return SpellId.Evocation
    end

    -- 1) 冰冷血脉爆发(仅当已学会该天赋; TTD>10 且本地 120s 节流)
    if config.autoBurst and known(SpellId.IcyVeins) and cd(SpellId.IcyVeins) <= win
        and ttd > 10 and (GetTime() - lastIcyVeinsAt) >= 120 then
        lastIcyVeinsAt = GetTime()
        return 9000001
    end

    -- 2) 3+目标且近身(<=10码): 冰锥术瞬发锥形AOE(非地面目标法术, 不会卡选取)
    if config.useConeOfCold and aoe >= 3 and targetRange() <= 10
        and known(SpellId.ConeOfCold) and ready(SpellId.ConeOfCold) then
        return SpellId.ConeOfCold
    end

    -- 3) 召唤水元素: 3min CD, 提供持续DPS（本地 180s 节流）
    if config.useWaterElemental and known(SpellId.SummonWaterElemental)
        and ready(SpellId.SummonWaterElemental) and (GetTime() - lastWaterAt) >= 180 then
        lastWaterAt = GetTime()
        return SpellId.SummonWaterElemental
    end

    -- 4) 急速冷却: 冰冷血脉不可用且身上无buff时重置(两次冰冷血脉; 本地 60s 节流)
    if config.useColdSnap and known(SpellId.ColdSnap) and ready(SpellId.ColdSnap)
        and buffRemain(AuraId.IcyVeins) <= 0 and cd(SpellId.IcyVeins) > 25
        and (GetTime() - lastColdSnapAt) >= 60 then
        lastColdSnapAt = GetTime()
        return SpellId.ColdSnap
    end

    -- 4.5) 寒冰护体自身维持: 无 buff 且蓝 >20%（本地 25s 节流）
    if known(SpellId.IceBarrier) and buffRemain(AuraId.IceBarrier) <= 0
        and manaPct() > 20 and (GetTime() - lastBarrierAt) >= 25 then
        lastBarrierAt = GetTime()
        return SpellId.IceBarrier
    end

    -- 5) 冰枪术: 目标被冻结时(冰霜新星/水元素冰冻)三倍伤害
    if config.useIceLance and known(SpellId.IceLance) and ready(SpellId.IceLance)
        and debuffRemain(AuraId.Frozen) > 0 then
        return SpellId.IceLance
    end

    -- 6) 填充: 寒冰箭
    if ready(SpellId.Frostbolt) then return SpellId.Frostbolt end

    return 6603
end

HuaGuDuo.APL_Frost = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Frost,
    Name = "wowsims/tbc 冰霜标准(寒冰箭+碎冰)",
    config = config,
    Specials = {
        { 9000001, "爆发(冰冷血脉+饰品)", "auto" },
    },
    debug = function()
        return string.format("冰冷血脉=%.1fs | 冰脉CD=%.1fs | 水元素CD=%.1fs | 急速冷却CD=%.1fs | 冻结debuff=%.1fs | 法力=%.0f%%",
            buffRemain(AuraId.IcyVeins),
            cd(SpellId.IcyVeins),
            cd(SpellId.SummonWaterElemental),
            cd(SpellId.ColdSnap),
            debuffRemain(AuraId.Frozen),
            manaPct())
    end,
}
HuaGuDuo.APL_Frost.key = "MAGE:FROST"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.FROST = HuaGuDuo.APL_Frost
return HuaGuDuo.APL_Frost
