--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil
--[[
  生存猎 Survival APL（MoP 5.5.4 / 社区5.4 + 社区循环模板）
  循环来源: 5.5.4数据/HUNTER.md 优先级 + 模板/HunterSurvival.lua 法术ID核对
  资源: 集中值(SPELL_POWER=2)。核心: 爆炸射击(53301)卡CD、荷枪实弹(56453)proc免费连发3发、
        黑箭(3674)/毒蛇钉刺(DoT118253)保持、眼镜蛇射击(77767)回集中并延长毒蛇。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_SV then return HuaGuDuo.APL_SV end

local config = {
    autoBurst = true,   -- 专精爆发总开关（必含）
    useAoE = true,      -- AOE(>=2目标)自动用多重射击
}

local HGDParam = { config = config }

local SpellId = {
    ExplosiveShot = 53301,  -- 爆炸射击（生存核心，卡CD）
    BlackArrow    = 3674,   -- 黑箭（DoT+CD）
    CobraShot    = 77767,  -- 眼镜蛇射击（回集中/延长毒蛇）
    KillShot      = 53351,  -- 杀戮射击（<20%）
    SerpentSting  = 1978,   -- 毒蛇钉刺（DoT）
    ArcaneShot    = 3044,   -- 奥术射击（泄集中）
    MultiShot     = 2643,   -- 多重射击（AOE泄集中）
    GlaiveToss    = 117050, -- 飞刃（天赋CD）
    AMurderCrows  = 131894, -- 百鸟朝凤（天赋CD）
    RapidFire     = 3045,   -- 急速射击（专精爆发）
    ExplosiveTrap = 13813,  -- 爆炸陷阱（5+目标AOE）
}
local AuraId = {
    SerpentSting  = 118253, -- 毒蛇钉刺 目标DoT
    BlackArrow    = 3674,   -- 黑蚀箭 目标DoT
    LockAndLoad   = 56453,  -- 荷枪实弹（爆炸射击无消耗连发3发）
}

-- ===== 阈值常量（不开放用户开关） =====
local FOCUS_DUMP_MARGIN = 20   -- 集中值 >= 上限-20 视为高位, 提前泄
local ARCANE_MIN_FOCUS  = 30   -- 奥术射击消耗25, 低于30不推荐
local MULTISHOT_COST    = 40   -- 多重射击消耗40集中
local AOE_CLEAVE        = 3    -- 3+ 目标启用多重射击
local AOE_HEAVY         = 5    -- 5+ 目标进入重AOE(爆炸陷阱)
local SS_DURATION       = 15   -- 毒蛇钉刺持续(秒)
local SS_TICKS          = 5    -- 毒蛇钉刺总跳数
local BA_DURATION       = 20   -- 黑蚀箭DoT持续(秒)
local BA_TICKS          = 10   -- 黑蚀箭总跳数

local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 急速射击\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("急速射击") },
    { SpellId.SerpentSting, "spell", "毒蛇钉刺" },
    { SpellId.ExplosiveShot,"spell", "爆炸射击" },
    { SpellId.BlackArrow,   "spell", "黑箭" },
    { SpellId.KillShot,     "spell", "杀戮射击" },
    { SpellId.AMurderCrows, "spell", "百鸟朝凤" },
    { SpellId.GlaiveToss,   "spell", "飞刃" },
    { SpellId.ExplosiveTrap, "macro", "/cast [@cursor] " .. (GetSpellInfo(SpellId.ExplosiveTrap) or "爆炸陷阱") },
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
local function haveBuff(id)
    return (Engine.getBuff("player", id, "HELPFUL|PLAYER")) ~= nil
end
local function buffStacks(id)
    local _, n = Engine.getBuff("player", id, "HELPFUL|PLAYER")
    return n or 0
end
local function debuffRemain(id)
    return (Engine.getDebuff("target", id, "HARMFUL|PLAYER")) or 0
end
local function ready(id)
    return Engine.isUsable(id) and (cd(id) <= winSec())
end

local function APLCallback_SV()
    if not U.targetValid() then return 6603 end
    local hpPct = U.hpPct("target")
    local focus = U.power(2)
    local focusMax = U.powerMax(2)
    if focusMax <= 0 then focusMax = 100 end
    local lnl = U.buff(AuraId.LockAndLoad)   -- 荷枪实弹层数（可连发3发）
    local aoe = (config.useAoE and U.aoe(30)) or 0  -- 远程职业按 30 码统计多目标

    -- 1) 荷枪实弹：爆炸射击无消耗连发，优先打完
    if lnl > 0 and U.known(SpellId.ExplosiveShot) and U.ready(SpellId.ExplosiveShot) then
        return SpellId.ExplosiveShot
    end
    -- 2) 毒蛇钉刺保持：剩余不足一跳才补
    if U.known(SpellId.SerpentSting) and ready(SpellId.SerpentSting)
        and U.dotRefresh(U.debuff(AuraId.SerpentSting), SS_DURATION, SS_TICKS, 0.3) then
        return SpellId.SerpentSting
    end
    -- 3) 爆炸射击卡CD
    if U.known(SpellId.ExplosiveShot) and U.ready(SpellId.ExplosiveShot) then
        return SpellId.ExplosiveShot
    end
    -- 4) 黑蚀箭DoT：剩余不足一跳才补(有CD, 不提前刷)
    if U.known(SpellId.BlackArrow) and ready(SpellId.BlackArrow)
        and U.dotRefresh(U.debuff(AuraId.BlackArrow), BA_DURATION, BA_TICKS, 0.3) then
        return SpellId.BlackArrow
    end
    -- 5) 杀戮射击 <20%（天赋）
    if hpPct < 20 and U.known(SpellId.KillShot) and ready(SpellId.KillShot) then
        return SpellId.KillShot
    end
    -- 6) 天赋CD
    if U.known(SpellId.AMurderCrows) and ready(SpellId.AMurderCrows) then
        return SpellId.AMurderCrows
    end
    if U.known(SpellId.GlaiveToss) and ready(SpellId.GlaiveToss) then
        return SpellId.GlaiveToss
    end
    -- 7) 5+ 目标：爆炸陷阱 + 多重射击倾泻
    if aoe >= AOE_HEAVY then
        if config.useAoE and U.known(SpellId.ExplosiveTrap) and ready(SpellId.ExplosiveTrap) then
            return SpellId.ExplosiveTrap
        end
        if focus >= MULTISHOT_COST and ready(SpellId.MultiShot) then
            return SpellId.MultiShot
        end
    end
    -- 8) 3~4 目标：多重射击顺劈
    if aoe >= AOE_CLEAVE and focus >= MULTISHOT_COST and ready(SpellId.MultiShot) then
        return SpellId.MultiShot
    end
    -- 9) 单体/2目标：集中值 >= 上限-20 泄奥术；不足不推荐
    if focus >= focusMax - FOCUS_DUMP_MARGIN and focus >= ARCANE_MIN_FOCUS
        and ready(SpellId.ArcaneShot) then
        return SpellId.ArcaneShot
    end
    -- 10) 兜底眼镜蛇回集中（延长毒蛇钉刺）
    return SpellId.CobraShot
end

HuaGuDuo.APL_SV = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_SV,
    Name = "生存猎人",
    config = config,
    Specials = {
        { 9000001, "爆发(急速射击)", "auto" },
    },
    debug = function()
        return string.format("集中=%d 荷枪实弹层=%d 黑箭=%.0fs 毒蛇=%.0fs 血量=%.0f%%",
            UnitPower("player", 2) or 0, buffStacks(AuraId.LockAndLoad),
            debuffRemain(AuraId.BlackArrow), debuffRemain(AuraId.SerpentSting),
            Engine.targetHpPct("target"))
    end,
}
HuaGuDuo.APL_SV.key = "HUNTER:SURVIVAL"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.SURVIVAL = HuaGuDuo.APL_SV
return HuaGuDuo.APL_SV
