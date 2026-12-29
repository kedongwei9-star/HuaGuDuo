--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  奥术法师 Arcane Mage APL（燃烧的远征周年服 2.5.x / TBC）
  参考: wowsims/tbc mage 奥术循环 + Hekili-TBC 奥法；技能ID经 TalentEmuX/Data/bcc.lua 校验
  TBC 真实机制:
    - 奥术冲击(30451)主力, 自带"奥术冲击"增伤/增蓝debuff(36032, 最多3层, 可叠加保持);
    - 奥术专注触发"节能施法"(12536)时用奥术飞弹(38699)消耗免费施法；
    - 奥术强化(12042, 3min) + 气定神闲(12043, 3min) 爆发；
    - 无飞弹连射/奥术弹幕(WLK)、无虚空风暴(WLK)；法力消耗大, 低蓝优先唤醒。
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Arcane then return HuaGuDuo.APL_Arcane end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,        -- 奥术强化+气定神闲
    useMissilesProc = true,  -- 节能施法时奥术飞弹
    useArcaneExplosion = true, -- 3+目标且近身魔爆术
    useEvocation = true,     -- 低蓝唤醒
    evocationAt = 15,        -- 法力低于该百分比唤醒
}

local WAParam = { config = config }

local SpellId = {
    ArcaneBlast     = 30451, -- 奥术冲击
    ArcaneMissiles  = 38699, -- 奥术飞弹 rank9
    ArcaneExplosion = 27082, -- 魔爆术 rank10
    ArcanePower     = 12042, -- 奥术强化
    PresenceOfMind  = 12043, -- 气定神闲
    Evocation       = 12051, -- 唤醒
    ManaGem         = 22044, -- 法力翡翠(手动)
}

local AuraId = {
    Clearcasting = 12536, -- 节能施法(奥术专注)
    ArcanePower  = 12042,
    ArcaneBlastStack = 36032,
}

local burstDb = HuaGuDuoDB
local BurstMacroBody = ""
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 奥术强化\n/cast 气定神闲\n/cast 奥术冲击\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. ""

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture(SpellId.ArcanePower) },
    { SpellId.ArcaneBlast,     "spell", "奥术冲击" },
    { SpellId.ArcaneMissiles,  "spell", "奥术飞弹" },
    { SpellId.ArcaneExplosion, "spell", "魔爆术" },
    { SpellId.PresenceOfMind,  "spell", "气定神闲" },
    { SpellId.Evocation,       "spell", "唤醒" },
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

-- 本地节流（mock 里 TBC 法术 CD 多为 0，避免每帧洪泛推荐）
local lastArcanePowerAt = -999

-- ===== 决策 =====
local function APLCallback_Arcane()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end

    local win = winSec()
    local aoe = aoeCount()
    local mana = manaPct()
    local ttd = tonumber(Engine.getTargetDeadTime and Engine.getTargetDeadTime()) or 999

    -- 0) 低蓝唤醒(奥法蓝耗极高, 阈值可调)
    if config.useEvocation and mana < (tonumber(config.evocationAt) or 15)
        and ready(SpellId.Evocation) then
        return SpellId.Evocation
    end

    -- 1) 奥术强化爆发（TTD>10 且本地 120s 节流）
    if config.autoBurst and known(SpellId.ArcanePower) and cd(SpellId.ArcanePower) <= win
        and ttd > 10 and (GetTime() - lastArcanePowerAt) >= 120 then
        lastArcanePowerAt = GetTime()
        return 9000001
    end

    -- 2) 3+目标且近身(<=10码): 魔爆术(以自身为中心, 非地面目标法术)
    if config.useArcaneExplosion and aoe >= 3 and targetRange() <= 10
        and known(SpellId.ArcaneExplosion) and ready(SpellId.ArcaneExplosion) then
        return SpellId.ArcaneExplosion
    end

    -- 3) 节能施法(奥术专注)触发: 奥术飞弹(免费且引导可移动补伤)
    if config.useMissilesProc and buffRemain(AuraId.Clearcasting) > 0
        and known(SpellId.ArcaneMissiles) and ready(SpellId.ArcaneMissiles) then
        return SpellId.ArcaneMissiles
    end

    -- 4) 填充: 奥术冲击
    if ready(SpellId.ArcaneBlast) then return SpellId.ArcaneBlast end

    return 6603
end

HuaGuDuo.APL_Arcane = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Arcane,
    Name = "wowsims/tbc 奥术标准(奥冲+节能飞弹)",
    config = config,
    Specials = {
        { 9000001, "爆发(奥术强化+气定神闲)", "auto" },
    },
    debug = function()
        local _, stacks = Engine.getBuff("player", AuraId.ArcaneBlastStack, "HELPFUL|PLAYER")
        return string.format("奥术强化CD=%.1fs | 气定神闲CD=%.1fs | 节能施法=%.0fs | 奥冲层数=%s | 法力=%.0f%%",
            cd(SpellId.ArcanePower), cd(SpellId.PresenceOfMind),
            buffRemain(AuraId.Clearcasting), tostring(stacks or 0), manaPct())
    end,
}
HuaGuDuo.APL_Arcane.key = "MAGE:ARCANE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.ARCANE = HuaGuDuo.APL_Arcane
return HuaGuDuo.APL_Arcane
