--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil
--[[
  射击猎 Marksmanship APL（MoP 5.5.4 / 社区5.4 + 社区循环模板）
  循环来源: 5.5.4数据/HUNTER.md 优先级 + 模板/HunterMarksmanship.lua 法术ID核对
  资源: 集中值(SPELL_POWER=2)。核心: 奇美拉射击(53209)卡CD并刷新毒蛇、连打2稳固维持稳固聚焦(53220)、
        神射手(82926)proc打瞬发免费瞄准(19434)、稳固/眼镜蛇回集中。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_MM then return HuaGuDuo.APL_MM end

local config = {
    autoBurst = true,   -- 专精爆发总开关（必含）
    useAoE = true,      -- AOE(>=2目标)自动用多重射击
}

local HGDParam = { config = config }

local SpellId = {
    ChimeraShot  = 53209,  -- 奇美拉射击（最高伤，刷新毒蛇）
    AimedShot    = 19434,  -- 瞄准射击（神射手proc瞬发，平时读条filler）
    SteadyShot   = 56641,  -- 稳固射击（回集中/维持稳固聚焦）
    KillShot     = 53351,  -- 杀戮射击（<20%）
    SerpentSting = 1978,   -- 毒蛇钉刺（DoT）
    ArcaneShot   = 3044,   -- 奥术射击（泄集中）
    MultiShot    = 2643,   -- 多重射击（AOE泄集中）
    GlaiveToss   = 117050, -- 飞刃（天赋CD）
    AMurderCrows = 131894, -- 百鸟朝凤（天赋CD）
    RapidFire    = 3045,   -- 急速射击（专精爆发）
    Stampede     = 121740, -- 群兽奔腾（90级天赋爆发）
}
local AuraId = {
    SerpentSting   = 118253, -- 毒蛇钉刺 目标DoT
    SteadyFocus    = 53220,  -- 稳固聚焦（连打2稳固触发，自身急速buff）
    MasterMarksman = 82926,  -- 神射手/Ready Set Aim（下一发瞄准瞬发免费）
}

-- ===== 阈值常量（不开放用户开关） =====
local FOCUS_DUMP_MARGIN = 20   -- 集中值 >= 上限-20 视为高位, 可打瞄准/泄奥术
local AIMED_MIN_FOCUS   = 40   -- 瞄准消耗50; 低于约40不推荐, 先稳固回集中
local ARCANE_MIN_FOCUS  = 30   -- 奥术射击消耗25, 低于30不推荐
local MULTISHOT_COST    = 40   -- 多重射击消耗40集中
local AOE_CLEAVE        = 3    -- 3+ 目标启用多重射击
local AOE_HEAVY         = 5    -- 5+ 目标进入重AOE
local SS_DURATION       = 15   -- 毒蛇钉刺持续(秒)
local SS_TICKS          = 5    -- 毒蛇钉刺总跳数

local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 急速射击\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("急速射击") },
    { SpellId.SerpentSting, "spell", "毒蛇钉刺" },
    { SpellId.ChimeraShot,  "spell", "奇美拉射击" },
    { SpellId.Stampede,     "spell", "群兽奔腾" },
    { SpellId.AimedShot,    "spell", "瞄准射击" },
    { SpellId.KillShot,     "spell", "杀戮射击" },
    { SpellId.AMurderCrows, "spell", "百鸟朝凤" },
    { SpellId.GlaiveToss,   "spell", "飞刃" },
    { SpellId.SteadyShot,   "spell", "稳固射击" },
    { SpellId.ArcaneShot,   "spell", "奥术射击" },
    { SpellId.MultiShot,    "spell", "多重射击" },
    { 6603, "macro", "/startattack" },
}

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
local function debuffRemain(id)
    return (Engine.getDebuff("target", id, "HARMFUL|PLAYER")) or 0
end
local function ready(id)
    return Engine.isUsable(id) and (cd(id) <= winSec())
end

local function APLCallback_MM()
    if not U.targetValid() then return 6603 end
    local hpPct = U.hpPct("target")
    local focus = U.power(2)
    local focusMax = U.powerMax(2)
    if focusMax <= 0 then focusMax = 100 end
    local sf = U.buff(AuraId.SteadyFocus) > 0
    local mm = U.buff(AuraId.MasterMarksman) > 0
    local aoe = (config.useAoE and U.aoe(30)) or 0  -- 远程职业按 30 码统计多目标
    local moving = U.moving()

    -- 1) 毒蛇钉刺保持：剩余不足一跳才补
    if U.known(SpellId.SerpentSting) and ready(SpellId.SerpentSting)
        and U.dotRefresh(U.debuff(AuraId.SerpentSting), SS_DURATION, SS_TICKS, 0.3) then
        return SpellId.SerpentSting
    end
    -- 2) 奇美拉射击卡CD（最高伤，自动刷新毒蛇）
    if U.known(SpellId.ChimeraShot) and U.ready(SpellId.ChimeraShot) then
        return SpellId.ChimeraShot
    end
    -- 3) 杀戮射击 <20%（天赋）
    if hpPct < 20 and U.known(SpellId.KillShot) and ready(SpellId.KillShot) then
        return SpellId.KillShot
    end
    -- 4) 神射手proc：瞬发免费瞄准，必须打（移动中也可）
    if mm and U.known(SpellId.AimedShot) and U.usable(SpellId.AimedShot) then
        return SpellId.AimedShot
    end
    -- 5) 群兽奔腾爆发（与急速射击/饰品同窗）
    if config.autoBurst and U.known(SpellId.Stampede) and ready(SpellId.Stampede) then
        return SpellId.Stampede
    end
    -- 6) 天赋CD
    if U.known(SpellId.AMurderCrows) and ready(SpellId.AMurderCrows) then
        return SpellId.AMurderCrows
    end
    if U.known(SpellId.GlaiveToss) and ready(SpellId.GlaiveToss) then
        return SpellId.GlaiveToss
    end
    -- 7) 5+ 目标：多重射击倾泻
    if aoe >= AOE_HEAVY and focus >= MULTISHOT_COST and ready(SpellId.MultiShot) then
        return SpellId.MultiShot
    end
    -- 8) 3~4 目标：多重射击顺劈
    if aoe >= AOE_CLEAVE and focus >= MULTISHOT_COST and ready(SpellId.MultiShot) then
        return SpellId.MultiShot
    end
    -- 9) 瞄准射击：集中高位(>=上限-20)且不低于约40；移动中不读条
    if not moving and U.known(SpellId.AimedShot) and focus >= AIMED_MIN_FOCUS
        and focus >= focusMax - FOCUS_DUMP_MARGIN and ready(SpellId.AimedShot) then
        return SpellId.AimedShot
    end
    -- 10) 维持稳固聚焦：buff未激活时连打稳固；移动中不推荐
    if not moving and not sf and ready(SpellId.SteadyShot) then
        return SpellId.SteadyShot
    end
    -- 11) 集中高位泄奥术（瞬发，移动可用）
    if focus >= focusMax - FOCUS_DUMP_MARGIN and focus >= ARCANE_MIN_FOCUS
        and ready(SpellId.ArcaneShot) then
        return SpellId.ArcaneShot
    end
    -- 12) 移动中：只剩瞬发可用，避免推荐读条技能
    if moving then
        if focus >= ARCANE_MIN_FOCUS and ready(SpellId.ArcaneShot) then
            return SpellId.ArcaneShot
        end
        return 6603
    end
    -- 13) 兜底稳固回集中
    return SpellId.SteadyShot
end

HuaGuDuo.APL_MM = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_MM,
    Name = "射击猎人",
    config = config,
    Specials = {
        { 9000001, "爆发(急速射击)", "auto" },
    },
    debug = function()
        return string.format("集中=%d 稳固聚焦=%s 神射手=%s 毒蛇=%.0fs 血量=%.0f%%",
            UnitPower("player", 2) or 0, tostring(haveBuff(AuraId.SteadyFocus)),
            tostring(haveBuff(AuraId.MasterMarksman)), debuffRemain(AuraId.SerpentSting),
            Engine.targetHpPct("target"))
    end,
}
HuaGuDuo.APL_MM.key = "HUNTER:MARKSMANSHIP"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.MARKSMANSHIP = HuaGuDuo.APL_MM
return HuaGuDuo.APL_MM
