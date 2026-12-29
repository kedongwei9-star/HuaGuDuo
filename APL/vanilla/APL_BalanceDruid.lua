--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
local Engine = HuaGuDuo.Engine
--[[
  平衡德 Balance Druid APL（经典60 Era 1.15.9 / wowsims/classic 法术ID + NGA 香草60平衡标准循环）
  循环来源: research/hekili/era/fallback_wowsims/druid/*.go SpellID（纯60最高等级rank，已剔除SoD符文）
            + NGA 经典旧世德鲁伊区公认循环：月火术保持 -> 星火术主填充
            -> 自然之赐proc(读条加速窗口)打愤怒 -> 飓风AOE(3+目标)。
  60 硬差异: 无虫群(Insect Swarm；era数据insect_swarm.go=SoD/TBC新ID，已剔除)；
            无月蚀(Eclipse,WLK)；平衡60无个人伤害爆发，爆发宏仅带种族/药水/饰品。
  待核: 星火术25298 rank7 为60级AQ20掉落书《星火书七卷》学习(classicdb核实)，非训练师；
            未学书时客户端无此技能，Executor侧isUsable会自动跳过，不影响降级rank6(9876)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Balance then return HuaGuDuo.APL_Balance end

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst   = true,  -- 爆发总开关（平衡60无个人爆发，仅种族/药水/饰品窗口）
    useHurricane = true, -- 3+目标切飓风AOE
}

local WAParam = { config = config }

-- 技能ID表（全部来自 era/fallback_wowsims/druid/*.go，纯60最高等级rank）
local SpellId = {
    Moonfire       = 9835, -- 月火术 rank10 (moonfire.go:12, level58; 保持DoT)
    Starfire       = 25298, -- 星火术 rank7 (starfire.go:11, level60 AQ书; 主填充)
    Wrath          = 9912, -- 愤怒 rank8 (wrath.go:11, level54; 自然之赐窗口填充)
    Hurricane      = 17402, -- 飓风 rank3 (hurricane.go:21, level60; AOE引导)
    MoonkinForm    = 24858, -- 枭兽形态 (forms.go:391, 平衡天赋; 保持)
}

-- 光环ID表
local AuraId = {
    MoonfireDot    = 9835, -- 月火术 目标DoT
    NaturesGrace   = 16886, -- 自然之赐proc(读条加速) 玩家buff (talents.go:61)
    MoonkinForm    = 24858, -- 枭兽形态 玩家buff
}

-- 爆发宏（§3 模板：平衡60无个人伤害爆发技能，仅拼接动态部分）
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
-- 平衡60无专精个人爆发技(如镜像/冰冷冷却)，不拼/cast，只带种族/药水/饰品
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.MoonkinForm,    "spell", "枭兽形态" },
    { SpellId.Moonfire,       "spell", "月火术" },
    { SpellId.Starfire,       "spell", "星火术" },
    { SpellId.Wrath,          "spell", "愤怒" },
    { SpellId.Hurricane,      "spell", "飓风(AOE)" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("星火术") },
}

-- ===== 辅助函数 =====
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000

local function gcdRemain()
    return Engine.getSpellCD(61304) or 0
end

local function cd(id)
    local c = Engine.getSpellCD(id) or 0
    return math.max(0, c - gcdRemain())
end

local function debuffRemains(id)
    local r = Engine.getDebuff("target", id)
    return r or 0
end

local function buffUp(id)
    local r = Engine.getBuff("player", id)
    return r and r > 0
end

local function targetReady()
    if not (UnitExists("target") and UnitCanAttack("player", "target")) then return false end
    local hp = UnitHealth("target") or 0
    return hp > 0
end

local function playerBusy()
    local c = UnitCastingInfo("player")
    local h = UnitChannelInfo("player")
    return c ~= nil or h ~= nil
end

-- ===== 决策函数 =====
local function APLCallback_Balance()
    local NextSpellID = 6603

    if not targetReady() then return NextSpellID end

    local aoe = Engine.getAOECount() or 0

    for i = 1, 1 do
        -- 1. 枭兽形态：断了立刻补（法伤/暴击核心）
        if not buffUp(AuraId.MoonkinForm) then
            NextSpellID = SpellId.MoonkinForm
            break
        end

        -- 2. 飓风：3+目标AOE（引导中不重复推荐）
        if config.useHurricane and aoe >= 3 and not playerBusy() then
            NextSpellID = SpellId.Hurricane
            break
        end

        -- 3. 月火术：保持DoT，剩 <4s 补
        if debuffRemains(AuraId.MoonfireDot) < 4 then
            NextSpellID = SpellId.Moonfire
            break
        end

        -- 4. 自然之赐proc：读条加速窗口打愤怒（瞬发感，提高DPS）
        if buffUp(AuraId.NaturesGrace) then
            NextSpellID = SpellId.Wrath
            break
        end

        -- 5. 主填充：星火术
        NextSpellID = SpellId.Starfire
    end

    return NextSpellID
end

-- ===== 注册 =====
HuaGuDuo.APL_Balance = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Balance,
    Name = "wowsims/classic(纯60) + NGA 香草60 平衡标准循环",
    config = config,
    Specials = {
        { 9000001, "爆发(种族/药水/饰品)", "auto" },
    },
    debug = function()
        return string.format("月火余=%.1fs 自然之赐=%s 枭兽=%s AOE=%d 法力=%.0f%%",
            debuffRemains(AuraId.MoonfireDot),
            buffUp(AuraId.NaturesGrace) and "ON" or "cd",
            buffUp(AuraId.MoonkinForm) and "ON" or "断",
            Engine.getAOECount() or 0,
            Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_Balance.key = "DRUID:BALANCE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.BALANCE = HuaGuDuo.APL_Balance
return HuaGuDuo.APL_Balance
