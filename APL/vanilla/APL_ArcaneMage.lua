--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
--[[
  奥术法师 Arcane APL (经典60 Era 1.15.9 / 循环来源: wowsims/classic 法术ID + NGA经典60标准循环)
  循环来源: research/hekili/era/fallback_wowsims/mage/*.go (arcane_missiles/fireball/evocation/talents)
  核心(纯60特色): 节能施法(Clearcasting)触发时打奥术飞弹 -> 火球术填充 ->
        奥术强化+气定神闲爆发 -> 唤醒回蓝; 纯60无奥术冲击(TBC才有30451)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Arcane then return HuaGuDuo.APL_Arcane end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,     -- 奥术强化+气定神闲爆发总开关
    useEvocation = true,  -- 唤醒回蓝(法力低时)
}

local WAParam = { config = config }

-- 技能ID表 (wowsims/classic era mage/*.go 的 SpellID, 纯60最高rank, 剔除AQ rank)
local SpellId = {
    ArcaneMissiles  = 10212, -- 奥术飞弹 (arcane_missiles.go:12, rank7 56级; rank8=25345为AQ)
    Fireball        = 10151, -- 火球术 (fireball.go:12, rank11 60级; rank12=25306为AQ)
    ArcanePower     = 12042, -- 奥术强化 (talents.go:283)
    PresenceOfMind  = 12043, -- 气定神闲 (talents.go:220)
    Evocation       = 12051, -- 唤醒 (evocation.go:10)
}

local AuraId = {
    Clearcasting      = 12577, -- 节能施法/奥术专注 (talents.go:168, 下一个法术零耗蓝)
}

-- 爆发宏 (§3 模板): 奥术强化 + 气定神闲
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 奥术强化\n/cast 气定神闲\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("奥术强化") },
    { SpellId.ArcanePower,    "spell", "奥术强化" },
    { SpellId.PresenceOfMind, "spell", "气定神闲" },
    { SpellId.Evocation,      "spell", "唤醒" },
    { SpellId.ArcaneMissiles, "spell", "奥术飞弹" },
    { SpellId.Fireball,       "spell", "火球术" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function buffRemain(id)
    local r = Engine.getBuff("player", id, "HELPFUL|PLAYER")
    return tonumber(r) or 0
end

local function APLCallback_Arcane()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") then return NextSpellID end

    local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000

    for i = 1, 1 do
        -- 1. 奥术强化爆发: CD就绪 (1.3x伤害窗口)
        if config.autoBurst and Engine.getSpellCD(SpellId.ArcanePower) <= win then
            NextSpellID = SpellId.ArcanePower
            break
        end

        -- 2. 气定神闲: CD就绪 (配合爆发窗口, 瞬发下一个法术)
        if config.autoBurst and Engine.getSpellCD(SpellId.PresenceOfMind) <= win then
            NextSpellID = SpellId.PresenceOfMind
            break
        end

        -- 3. 唤醒: 法力<20%时回蓝 (OOM保护)
        if config.useEvocation and Engine.getSpellCD(SpellId.Evocation) <= win
            and Engine.manaPct() < 20 then
            NextSpellID = SpellId.Evocation
            break
        end

        -- 4. 节能施法触发(Clearcasting): 打奥术飞弹 (零耗蓝)
        if buffRemain(AuraId.Clearcasting) > 0 then
            NextSpellID = SpellId.ArcaneMissiles
            break
        end

        -- 5. 填充: 火球术 (纯60无奥术冲击)
        NextSpellID = SpellId.Fireball
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Arcane = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Arcane,
    Name = "NGA经典60 奥术标准(飞弹+火球填充)",
    config = config,
    Specials = {
        { 9000001, "爆发(奥术强化/气定神闲)", "auto" },
    },
    debug = function()
        return string.format("节能施法=%.1fs | 奥术强化CD=%.1fs | 气定CD=%.1fs | 唤醒CD=%.1fs | 法力=%.0f%%",
            buffRemain(AuraId.Clearcasting),
            Engine.getSpellCD(SpellId.ArcanePower),
            Engine.getSpellCD(SpellId.PresenceOfMind),
            Engine.getSpellCD(SpellId.Evocation),
            Engine.manaPct())
    end,
}
HuaGuDuo.APL_Arcane.key = "MAGE:ARCANE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.ARCANE = HuaGuDuo.APL_Arcane
return HuaGuDuo.APL_Arcane
