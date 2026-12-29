--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  火焰法师 Fire Mage APL（燃烧的远征周年服 2.5.x / TBC）
  参考: wowsims/tbc mage 火焰循环 + Hekili-TBC 火法；技能ID经 TalentEmuX/Data/bcc.lua 校验
  TBC 真实机制:
    - 火球术(27070)主力；灼烧(27074)维持"强化灼烧"火焰易伤(最多5层/30s)；
    - 火焰冲击(27079)瞬发但会占GCD, 仅移动时用于补伤害；
    - 燃烧(11129, 3min)爆发；无法术连击/活体炸弹/点燃池(WLK机制)；
    - 炎爆术/气定神闲为手动/天赋可选, 不塞进自动爆发宏以免天赋不符时报错。
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Fire then return HuaGuDuo.APL_Fire end

local Engine = HuaGuDuo.Engine
local HE = HuaGuDuo.Expansion

local config = {
    autoBurst = true,          -- 燃烧爆发
    maintainScorch = true,     -- 维持强化灼烧火焰易伤
    useFireBlastMoving = true, -- 移动时火焰冲击
    useBlastWave = true,       -- 3+目标且近身时冲击波
    useEvocation = true,       -- 低蓝唤醒
}

local WAParam = { config = config }

local SpellId = {
    Fireball    = 27070, -- 火球术 rank13
    Scorch      = 27074, -- 灼烧 rank9
    FireBlast   = 27079, -- 火焰冲击 rank9
    Pyroblast   = 33938, -- 炎爆术 rank8(手动/气定神闲)
    Combustion  = 11129, -- 燃烧
    PresenceOfMind = 12043,
    BlastWave   = 33933, -- 冲击波 rank7
    DragonBreath= 33043, -- 龙息术
    Evocation   = 12051, -- 唤醒
}

local AuraId = {
    Combustion = 11129,
    -- 强化灼烧火焰易伤: TBC 效果ID 12873(rank3), 兼容 WotLK 系ID 22959
    ScorchVuln = { 12873, 22959 },
}

local burstDb = HuaGuDuoDB
local BurstMacroBody = ""
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 燃烧\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. ""

local PomPyroMacroBody = "/cast 气定神闲\n/cast 炎爆术\n" .. Engine.getBurstDynamicPart() .. ""

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture(SpellId.Combustion) },
    { 9000002, "macro", PomPyroMacroBody, GetSpellTexture(SpellId.PresenceOfMind) },
    { SpellId.Fireball,  "spell", "火球术" },
    { SpellId.Scorch,    "spell", "灼烧" },
    { SpellId.FireBlast, "spell", "火焰冲击" },
    { SpellId.BlastWave, "spell", "冲击波" },
    { SpellId.DragonBreath, "spell", "龙息术" },
    { SpellId.Pyroblast, "spell", "炎爆术" },
    { SpellId.Evocation, "spell", "唤醒" },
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
local function buffRemain(id)
    return tonumber((Engine.getBuff("player", id, "HELPFUL|PLAYER"))) or 0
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
local function isMoving()
    return Engine.isMoving and Engine.isMoving() or false
end

-- 强化灼烧侦测: 返回 剩余秒, 层数; 全部未知时返回 nil(靠节流避免误刷)
local function scorchVuln()
    for i = 1, #AuraId.ScorchVuln do
        local r, n = Engine.getDebuff("target", AuraId.ScorchVuln[i], "HARMFUL")
        r = tonumber(r)
        if r then return r, tonumber(n) or 1 end
    end
    if HE and HE.FindAura then
        local r, n = HE.FindAura("target", "强化灼烧", "HARMFUL")
        r = tonumber(r)
        if r then return r, tonumber(n) or 1 end
    end
    return nil, 0
end

local lastScorchAt = 0
-- 本地节流（mock 里 TBC 法术 CD 多为 0，避免每帧洪泛推荐）
local lastCombustionAt = -999
local lastPomPyroAt = -999
local lastBreathAt = -999

-- ===== 决策 =====
local function APLCallback_Fire()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end

    local win = winSec()
    local aoe = aoeCount()
    local mana = manaPct()
    local ttd = tonumber(Engine.getTargetDeadTime and Engine.getTargetDeadTime()) or 999

    -- 0) 低蓝唤醒
    if config.useEvocation and mana < 12 and ready(SpellId.Evocation) then
        return SpellId.Evocation
    end

    -- 1) 燃烧爆发（TTD>10 且本地 120s 节流）
    if config.autoBurst and known(SpellId.Combustion) and cd(SpellId.Combustion) <= win
        and ttd > 10 and (GetTime() - lastCombustionAt) >= 120 then
        lastCombustionAt = GetTime()
        return 9000001
    end

    -- 1.5) 气定神闲+炎爆术组合（TTD>12 且本地 120s 节流）
    if known(SpellId.PresenceOfMind) and cd(SpellId.PresenceOfMind) <= win
        and ttd > 12 and (GetTime() - lastPomPyroAt) >= 120 then
        lastPomPyroAt = GetTime()
        return 9000002
    end

    -- 2) 3+目标且近身(<=10码): 冲击波瞬发AOE(非地面目标法术)
    if config.useBlastWave and aoe >= 3 and targetRange() <= 10
        and known(SpellId.BlastWave) and ready(SpellId.BlastWave) then
        return SpellId.BlastWave
    end

    -- 2.5) 3+目标且近身(<=10码): 龙息术（本地 20s 节流）
    if known(SpellId.DragonBreath) and aoe >= 3 and targetRange() <= 10
        and (GetTime() - lastBreathAt) >= 20 then
        lastBreathAt = GetTime()
        return SpellId.DragonBreath
    end

    -- 3) 维持强化灼烧(5层/30s): 层数不足或剩余<5.5s补一次
    if config.maintainScorch and known(SpellId.Scorch) and mana > 25 then
        local remain, stacks = scorchVuln()
        local need
        if remain == nil then
            -- 无法识别debuff(极端ID差异): 26s内最多补一次, 避免每GCD空刷灼烧
            need = (GetTime() - lastScorchAt) > 26
        else
            need = (remain <= 5.5) or (stacks < 5)
        end
        if need and ready(SpellId.Scorch) then
            lastScorchAt = GetTime()
            return SpellId.Scorch
        end
    end

    -- 4) 移动中: 火焰冲击瞬发补伤
    if config.useFireBlastMoving and isMoving()
        and known(SpellId.FireBlast) and ready(SpellId.FireBlast) then
        return SpellId.FireBlast
    end

    -- 5) 填充: 火球术
    if ready(SpellId.Fireball) then return SpellId.Fireball end

    return 6603
end

HuaGuDuo.APL_Fire = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Fire,
    Name = "wowsims/tbc 火焰标准(火球+强化灼烧)",
    config = config,
    Specials = {
        { 9000001, "爆发(燃烧+饰品)", "auto" },
        { 9000002, "气定炎爆", "auto" },
    },
    debug = function()
        local r, n = scorchVuln()
        return string.format("燃烧CD=%.1fs | 灼烧易伤=%s层/%s秒 | 法力=%.0f%% | 距离=%.0f",
            cd(SpellId.Combustion), tostring(n or 0), r and string.format("%.1f", r) or "未知",
            manaPct(), targetRange())
    end,
}
HuaGuDuo.APL_Fire.key = "MAGE:FIRE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.FIRE = HuaGuDuo.APL_Fire
return HuaGuDuo.APL_Fire
