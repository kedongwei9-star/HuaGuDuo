--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil
--[[
  兽王猎 BeastMastery APL（MoP 5.5.4 / 社区5.4 + 社区循环模板）
  循环来源: 5.5.4数据/HUNTER.md 优先级 + 模板/HunterBeastMastery.lua 法术ID核对
  资源: 集中值(SPELL_POWER=2, 上限100)。核心: 杀戮命令(34026)卡CD、毒蛇钉刺(DoT118253)保持、
        眼镜蛇射击(77767)回集中并延长毒蛇、宠物狂怒(19615)5层转集中火力(82692)、狂野怒火爆发对齐。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_BM then return HuaGuDuo.APL_BM end

local config = {
    autoBurst = true,   -- 专精爆发总开关（必含）
    useAoE = true,      -- AOE(>=2目标)自动用多重射击
}

local HGDParam = { config = config }

local SpellId = {
    KillCommand    = 34026,  -- 杀戮命令（兽王核心，卡CD）
    KillShot       = 53351,  -- 杀戮射击（<20%斩杀）
    CobraShot      = 77767,  -- 眼镜蛇射击（回集中/延长毒蛇）
    ArcaneShot     = 3044,   -- 奥术射击（泄集中）
    MultiShot      = 2643,   -- 多重射击（AOE泄集中）
    SerpentSting   = 1978,   -- 毒蛇钉刺（DoT）
    FocusFire      = 82692,  -- 集中火力（消耗宠物狂怒换自身加速）
    DireBeast      = 120679, -- 凶暴野兽（天赋CD）
    GlaiveToss     = 117050, -- 飞刃（天赋CD）
    AMurderCrows   = 131894, -- 百鸟朝凤（天赋CD）
    BestialWrath   = 19574,  -- 狂野怒火（专精爆发）
    Stampede       = 121740, -- 群兽奔腾（90级天赋爆发）
    CallPet        = 883,    -- 召唤宠物（无宠物时先召唤）
    RevivePet      = 982,    -- 复活宠物（宠物死亡时复活）
}
local AuraId = {
    SerpentSting = 118253, -- 毒蛇钉刺 目标DoT（眼镜蛇延长）
    PetFrenzy    = 19615,  -- 宠物狂怒（集中火力前置叠层，宠物unit）
    BeastCleave  = 118455, -- 野兽顺劈（多重射击后宠物AOE buff，宠物unit）
    BestialWrath = 19574,  -- 狂野怒火 玩家Buff（集中火力对齐窗口）
}

-- ===== 阈值常量（不开放用户开关） =====
local FOCUS_DUMP_MARGIN = 20   -- 集中值 >= 上限-20 视为高位, 提前泄
local ARCANE_MIN_FOCUS   = 30   -- 奥术射击消耗25, 低于30不推荐(留突发余量)
local MULTISHOT_COST     = 40   -- 多重射击消耗40集中
local AOE_CLEAVE         = 3    -- 3+ 目标启用多重射击(维持野兽顺劈)
local AOE_HEAVY          = 5    -- 5+ 目标进入重AOE
local SS_DURATION        = 15   -- 毒蛇钉刺持续(秒)
local SS_TICKS           = 5    -- 毒蛇钉刺总跳数
local BW_ALIGN_WINDOW    = 2    -- 狂野怒火就绪窗口(秒), 集中火力与之对齐

local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 狂野怒火\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("狂野怒火") },
    { SpellId.KillCommand,  "spell", "杀戮命令" },
    { SpellId.Stampede,     "spell", "群兽奔腾" },
    { SpellId.KillShot,     "spell", "杀戮射击" },
    { SpellId.SerpentSting, "spell", "毒蛇钉刺" },
    { SpellId.AMurderCrows, "spell", "百鸟朝凤" },
    { SpellId.GlaiveToss,   "spell", "飞刃" },
    { SpellId.DireBeast,    "spell", "凶暴野兽" },
    { SpellId.CallPet,      "spell", "召唤宠物" },
    { SpellId.RevivePet,    "spell", "复活宠物" },
    { SpellId.FocusFire,    "spell", "集中火力" },
    { SpellId.ArcaneShot,   "spell", "奥术射击" },
    { SpellId.MultiShot,    "spell", "多重射击" },
    { SpellId.CobraShot,    "spell", "眼镜蛇射击" },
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
local function haveDebuff(id)
    return (Engine.getDebuff("target", id, "HARMFUL|PLAYER")) ~= nil
end
local function debuffRemain(id)
    return (Engine.getDebuff("target", id, "HARMFUL|PLAYER")) or 0
end
local function petBuffStacks(id)
    local _, n = Engine.getBuff("pet", id, "HELPFUL")
    return n or 0
end
local function ready(id)
    return Engine.isUsable(id) and (cd(id) <= winSec())
end

local function APLCallback_BM()
    if not U.targetValid() then return 6603 end
    local hpPct = U.hpPct("target")
    local focus = U.power(2)              -- 集中值
    local focusMax = U.powerMax(2)        -- 集中上限(随装备/天赋变化)
    if focusMax <= 0 then focusMax = 100 end
    local aoe = (config.useAoE and U.aoe(30)) or 0  -- 远程职业按 30 码统计多目标
    local petOk = UnitExists("pet") and not UnitIsDead("pet")
    local petFrenzy = petBuffStacks(AuraId.PetFrenzy)
    local petCleave = petBuffStacks(AuraId.BeastCleave)
    local bw = U.buff(AuraId.BestialWrath)

    -- 0) 宠物缺失/死亡：先召唤/复活，否则杀戮命令与集中火力全部失效
    if not UnitExists("pet") then
        if U.known(SpellId.CallPet) and ready(SpellId.CallPet) then
            return SpellId.CallPet
        end
    elseif UnitIsDead("pet") then
        if U.known(SpellId.RevivePet) and ready(SpellId.RevivePet) then
            return SpellId.RevivePet
        end
    end

    -- 1) 毒蛇钉刺保持：DoT剩余不足一跳才补(眼镜蛇射击可延长)
    if U.known(SpellId.SerpentSting) and ready(SpellId.SerpentSting)
        and U.dotRefresh(U.debuff(AuraId.SerpentSting), SS_DURATION, SS_TICKS, 0.3) then
        return SpellId.SerpentSting
    end
    -- 2) 杀戮命令：宠物存活时卡CD即打（最高优先级）
    if petOk and U.usable(SpellId.KillCommand) and U.ready(SpellId.KillCommand) then
        return SpellId.KillCommand
    end
    -- 3) 杀戮射击：真实斩杀线 <20%（天赋技能）
    if hpPct < 20 and U.known(SpellId.KillShot) and ready(SpellId.KillShot) then
        return SpellId.KillShot
    end
    -- 4) 群兽奔腾：与狂野怒火/饰品同窗的爆发
    if config.autoBurst and U.known(SpellId.Stampede) and ready(SpellId.Stampede) then
        return SpellId.Stampede
    end
    -- 5) 天赋CD
    if U.known(SpellId.AMurderCrows) and ready(SpellId.AMurderCrows) then
        return SpellId.AMurderCrows
    end
    if U.known(SpellId.GlaiveToss) and ready(SpellId.GlaiveToss) then
        return SpellId.GlaiveToss
    end
    if U.known(SpellId.DireBeast) and ready(SpellId.DireBeast) then
        return SpellId.DireBeast
    end
    -- 6) 集中火力：宠物狂怒5层，在狂野怒火窗口(或爆发关闭时)转自身加速
    if petOk and petFrenzy >= 5 and U.known(SpellId.FocusFire) and U.usable(SpellId.FocusFire)
        and (bw > 0 or not config.autoBurst or U.readyIn(SpellId.BestialWrath, BW_ALIGN_WINDOW)) then
        return SpellId.FocusFire
    end
    -- 7) 5+ 目标：多重射击倾泻并维持野兽顺劈
    if aoe >= AOE_HEAVY and focus >= MULTISHOT_COST and ready(SpellId.MultiShot) then
        return SpellId.MultiShot
    end
    -- 8) 3~4 目标：野兽顺劈将断时补一发多重射击
    if aoe >= AOE_CLEAVE and focus >= MULTISHOT_COST and petCleave <= 1.5
        and ready(SpellId.MultiShot) then
        return SpellId.MultiShot
    end
    -- 9) 单体/2目标：集中值 >= 上限-20 提前泄奥术；不足不推荐
    if focus >= focusMax - FOCUS_DUMP_MARGIN and focus >= ARCANE_MIN_FOCUS
        and ready(SpellId.ArcaneShot) then
        return SpellId.ArcaneShot
    end
    -- 10) 兜底：眼镜蛇射击回集中（同时延长毒蛇钉刺）
    return SpellId.CobraShot
end

HuaGuDuo.APL_BM = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_BM,
    Name = "兽王猎人",
    config = config,
    Specials = {
        { 9000001, "爆发(狂野怒火)", "auto" },
    },
    debug = function()
        return string.format("集中=%d 毒蛇=%.0fs 宠物狂怒层=%d 血量=%.0f%%",
            UnitPower("player", 2) or 0, debuffRemain(AuraId.SerpentSting),
            petBuffStacks(AuraId.PetFrenzy), Engine.targetHpPct("target"))
    end,
}
HuaGuDuo.APL_BM.key = "HUNTER:BEASTMASTERY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.BEASTMASTERY = HuaGuDuo.APL_BM
return HuaGuDuo.APL_BM
