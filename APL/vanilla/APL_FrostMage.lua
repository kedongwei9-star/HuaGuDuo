--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
--[[
  冰霜法师 Frost APL (经典60 Era 1.15.9 / 循环来源: wowsims/classic 法术ID + NGA经典60标准循环)
  循环来源: research/hekili/era/fallback_wowsims/mage/*.go (frostbolt/talents)
  核心(纯60特色): 寒冰箭填充 -> 冰冷血脉(急速爆发) -> 急速冷却重置冰系CD;
        纯60无召唤水元素(TBC天赋31687), 无深度冻结/寒冰指(WLK才有)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Frost then return HuaGuDuo.APL_Frost end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,       -- 冰冷血脉爆发总开关
    useColdSnap = true,      -- 急速冷却(重置冰系CD)
}

local WAParam = { config = config }

-- 技能ID表 (wowsims/classic era mage/*.go 的 SpellID, 纯60最高rank)
local SpellId = {
    Frostbolt  = 10181, -- 寒冰箭 (frostbolt.go:11, rank10 56级; rank11=25304为AQ)
    IcyVeins   = 12472, -- 冰冷血脉 (talents.go:471, 急速爆发)
    ColdSnap   = 11958, -- 急速冷却 (重置冰系CD, 经典法师冰系天赋; [待核: era talents.go将12472注册为冰系重置效果, 11958为客户端正式ColdSnap ID, 沿用TBC参考])
}

local AuraId = {
    IcyVeins = 12472, -- 冰冷血脉 玩家Buff(施法急速)
}

-- 爆发宏 (§3 模板): 冰冷血脉
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 冰冷血脉\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("冰冷血脉") },
    { SpellId.IcyVeins,   "spell", "冰冷血脉" },
    { SpellId.ColdSnap,    "spell", "急速冷却" },
    { SpellId.Frostbolt,   "spell", "寒冰箭" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function buffRemain(id)
    local r = Engine.getBuff("player", id, "HELPFUL|PLAYER")
    return tonumber(r) or 0
end

local function APLCallback_Frost()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") then return NextSpellID end

    local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000

    for i = 1, 1 do
        -- 1. 冰冷血脉爆发: CD就绪且未在持续 (急速窗口)
        if config.autoBurst and Engine.getSpellCD(SpellId.IcyVeins) <= win
            and buffRemain(AuraId.IcyVeins) <= 0 then
            NextSpellID = SpellId.IcyVeins
            break
        end

        -- 2. 急速冷却: 冰冷血脉正在CD(未就绪)时使用以重置冰系CD
        if config.useColdSnap and Engine.getSpellCD(SpellId.ColdSnap) <= win
            and Engine.getSpellCD(SpellId.IcyVeins) > win then
            NextSpellID = SpellId.ColdSnap
            break
        end

        -- 3. 填充: 寒冰箭
        NextSpellID = SpellId.Frostbolt
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Frost = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Frost,
    Name = "NGA经典60 冰霜标准(寒冰箭+冰冷血脉)",
    config = config,
    Specials = {
        { 9000001, "爆发(冰冷血脉)", "auto" },
    },
    debug = function()
        return string.format("冰冷血脉=%.1fs | 冰冷血脉CD=%.1fs | 急速冷却CD=%.1fs | 法力=%.0f%%",
            buffRemain(AuraId.IcyVeins),
            Engine.getSpellCD(SpellId.IcyVeins),
            Engine.getSpellCD(SpellId.ColdSnap),
            Engine.manaPct())
    end,
}
HuaGuDuo.APL_Frost.key = "MAGE:FROST"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.FROST = HuaGuDuo.APL_Frost
return HuaGuDuo.APL_Frost
