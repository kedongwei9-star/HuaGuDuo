--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
--[[
  火焰法师 Fire APL (经典60 Era 1.15.9 / 循环来源: wowsims/classic 法术ID + NGA经典60标准循环)
  循环来源: research/hekili/era/fallback_wowsims/mage/*.go (scorch/fireball/fire_blast/talents)
  核心(纯60特色): 保持强化灼烧Debuff(+火伤) -> 火球术填充 -> 燃烧(爆发, 堆叠火暴) -> 火冲穿插。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Fire then return HuaGuDuo.APL_Fire end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,          -- 燃烧爆发总开关
    maintainScorch = true,     -- 保持强化灼烧Debuff
    weaveFireBlast = true,     -- 火冲CD穿插(瞬发)
}

local WAParam = { config = config }

-- 技能ID表 (wowsims/classic era mage/*.go 的 SpellID, 纯60最高rank)
local SpellId = {
    Scorch         = 10207, -- 灼烧 (scorch.go:11, rank7 58级)
    Fireball       = 10151, -- 火球术 (fireball.go:12, rank11 60级)
    FireBlast      = 10199, -- 火冲 (fire_blast.go:11, rank7 54级)
    Combustion     = 11129, -- 燃烧 (talents.go:379, 火法爆发)
    PresenceOfMind = 12043, -- 气定神闲 (talents.go:220)
}

local AuraId = {
    ImprovedScorch = 12873, -- 强化灼烧Debuff(目标, 最多5层) [待核: 沿用TBC参考/Hekili wrath Mage.lua rank3=12873]
}

-- 爆发宏 (§3 模板): 燃烧 + 气定神闲
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 燃烧\n/cast 气定神闲\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("燃烧") },
    { SpellId.Combustion,     "spell", "燃烧" },
    { SpellId.PresenceOfMind, "spell", "气定神闲" },
    { SpellId.Scorch,         "spell", "灼烧" },
    { SpellId.FireBlast,      "spell", "火冲" },
    { SpellId.Fireball,       "spell", "火球术" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function debuffRemain(id)
    local r = Engine.getDebuff("target", id, "HARMFUL|PLAYER")
    return tonumber(r) or 0
end

local function APLCallback_Fire()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") then return NextSpellID end

    local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000

    for i = 1, 1 do
        -- 1. 燃烧爆发: CD就绪 (Combustion MajorCooldown, 3min CD)
        if config.autoBurst and Engine.getSpellCD(SpellId.Combustion) <= win then
            NextSpellID = SpellId.Combustion
            break
        end

        -- 2. 保持强化灼烧: Debuff剩余<5.5s时补灼烧 (堆叠+火伤)
        if config.maintainScorch and debuffRemain(AuraId.ImprovedScorch) < 5.5 then
            NextSpellID = SpellId.Scorch
            break
        end

        -- 3. 火冲穿插: CD就绪时打瞬发火冲
        if config.weaveFireBlast and Engine.getSpellCD(SpellId.FireBlast) <= win then
            NextSpellID = SpellId.FireBlast
            break
        end

        -- 4. 填充: 火球术
        NextSpellID = SpellId.Fireball
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Fire = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Fire,
    Name = "NGA经典60 火焰标准(灼烧debuff+火球)",
    config = config,
    Specials = {
        { 9000001, "爆发(燃烧/气定神闲)", "auto" },
    },
    debug = function()
        return string.format("强化灼烧Debuff=%.1fs | 燃烧CD=%.1fs | 火冲CD=%.1fs | 法力=%.0f%%",
            debuffRemain(AuraId.ImprovedScorch),
            Engine.getSpellCD(SpellId.Combustion),
            Engine.getSpellCD(SpellId.FireBlast),
            Engine.manaPct())
    end,
}
HuaGuDuo.APL_Fire.key = "MAGE:FIRE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.FIRE = HuaGuDuo.APL_Fire
return HuaGuDuo.APL_Fire
