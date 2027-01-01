--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Ret then return HuaGuDuo.APL_Ret end

local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil

--[[
  惩戒骑 Retribution APL（MoP 5.5.4 / 社区5.4 + 社区循环模板）
  循环来源: 5.5.4数据/PALADIN.md 优先级 + 模板/PaladinRetribution.lua 法术ID核对
  资源: 神圣能量(圣能, SPELL_POWER=9, 上限5, 终结技耗3)。核心: 异端常驻(<6s且有3豆刷新)、
        5豆不溢出、翅膀/神圣复仇者/远古列王/处决宣判爆发对齐异端、愤怒之锤斩杀或翅膀期、
        3+ 目标神圣风暴替代裁决。
  注: 圣光之手为惩戒精通被动(伤害转神圣), 不产生可按技能, 由战争艺术/神圣意志 proc 覆盖。
]]

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst = true,   -- 专精爆发总开关（必含，与 Loader BurstDefs 绑定）
    useAoE = true,      -- AOE(>=3目标)自动切正义之锤/神圣风暴
}

local HGDParam = { config = config }

-- 技能ID表（全部来自 5.5.4数据/PALADIN.md 与 模板/PaladinRetribution.lua）
local SpellId = {
    CrusaderStrike     = 35395,  -- 十字军打击（攒豆）
    HammerRighteous    = 53595,  -- 公正之锤/正义之锤（AOE攒豆）
    Judgment           = 20271,  -- 审判（攒豆）
    Exorcism           = 879,    -- 驱邪术（战争艺术瞬发攒豆）
    TemplarVerdict     = 85256,  -- 圣殿骑士的裁决（3豆终结）
    DivineStorm        = 53385,  -- 神圣风暴（AOE终结）
    Inquisition        = 84963,  -- 异端审问（自身增伤buff）
    ExecutionSentence  = 114157, -- 处决宣判（90级天赋，吃异端快照）
    HammerOfWrath      = 24275,  -- 愤怒之锤（<20%或翅膀期攒豆）
    AvengingWrath      = 31884,  -- 复仇之怒（翅膀，专精爆发）
    HolyAvenger        = 105809, -- 神圣复仇者（75级天赋，2分钟，产生3豆）
    GuardianKings      = 86659,  -- 远古列王守卫（爆发/增伤）
}
-- 光环ID表
local AuraId = {
    Inquisition     = 84963,  -- 异端审问 buff
    AvengingWrath   = 31884,  -- 复仇之怒 buff
    DivinePurpose   = 86172,  -- 神圣意志 proc
    ArtOfWar        = 59578,  -- 战争艺术（驱邪瞬发 proc）
}

-- 阈值常量 (写死 + 注释)
local INQ_REFRESH = 6    -- 异端剩余 <6s 且 3 豆时刷新
local AOE_STORM   = 3    -- 神圣风暴替代裁决的目标数下限
local EXECUTE_PCT = 20   -- 愤怒之锤斩杀阈值(翅膀期无视)

-- 爆发宏（§3模板）: 复仇之怒 + 神圣复仇者 + 远古列王守卫 对齐
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 复仇之怒\n/cast 神圣复仇者\n/cast 远古列王守卫\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（§2契约：含6603平砍行与9000001爆发占位行）
local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("复仇之怒") },
    { SpellId.Inquisition,       "spell", "异端审问" },
    { SpellId.ExecutionSentence, "spell", "处决宣判" },
    { SpellId.TemplarVerdict,    "spell", "圣殿骑士的裁决" },
    { SpellId.DivineStorm,       "spell", "神圣风暴" },
    { SpellId.HammerOfWrath,     "spell", "愤怒之锤" },
    { SpellId.CrusaderStrike,    "spell", "十字军打击" },
    { SpellId.HammerRighteous,   "spell", "公正之锤" },
    { SpellId.Judgment,          "spell", "审判" },
    { SpellId.Exorcism,          "spell", "驱邪术" },
    { SpellId.HolyAvenger,       "spell", "神圣复仇者" },
    { SpellId.GuardianKings,     "spell", "远古列王守卫" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function cd(id)
    local c = Engine.getSpellCD(id) or 0
    local g = Engine.getGCD() or 0
    return math.max(0, c - g)
end
local function winSec()
    return Engine.getSpellQueueWindow and Engine.getSpellQueueWindow()
        or ((tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000)
end
local function ready(id)
    return Engine.isUsable(id) and (cd(id) <= winSec())
end

-- 爆发: 任一爆发技就绪即用统一宏(未就绪的技能在宏内静默失败)
local function burstReady()
    for _, id in ipairs({ SpellId.AvengingWrath, SpellId.HolyAvenger, SpellId.GuardianKings }) do
        -- 真机 CD 均 >=2 分钟; 旧客户端若因缓存缺失返回 CD=0, 用 20s 最近施放兜底防连推
        if U.known(id) and U.ready(id) and not U.recentCast(id, 20) then return true end
    end
    return false
end

-- ===== 决策 =====
local function APLCallback_Ret()
    if not U.targetValid() then return 6603 end

    local hpPct = U.hpPct("target")
    local holy = U.holyPower()                       -- 神圣能量
    local inqR = U.buff(AuraId.Inquisition)          -- 异端剩余
    local wings = U.buff(AuraId.AvengingWrath) > 0
    local dp = U.buff(AuraId.DivinePurpose) > 0
    local aow = U.buff(AuraId.ArtOfWar) > 0
    local aoe = U.aoe()                              -- 近战默认 9.9 码
    local aoeMode = config.useAoE and aoe >= AOE_STORM

    local function finisher()
        if aoeMode and ready(SpellId.DivineStorm) then return SpellId.DivineStorm end
        if ready(SpellId.TemplarVerdict) then return SpellId.TemplarVerdict end
        if ready(SpellId.DivineStorm) then return SpellId.DivineStorm end
        return nil
    end

    -- 1) 异端审问: 缺失或剩余<6s 且有 3 圣能时刷新(异端断=输出暴跌)
    if (inqR <= 0 or inqR < INQ_REFRESH) and holy >= 3 and ready(SpellId.Inquisition) then
        return SpellId.Inquisition
    end

    -- 2) 处决宣判: 只在异端激活时打(吃快照)
    if inqR > 0 and U.known(SpellId.ExecutionSentence)
        and ready(SpellId.ExecutionSentence) then
        return SpellId.ExecutionSentence
    end

    -- 3) 爆发: 复仇之怒/神圣复仇者/远古列王, 战斗中任一就绪即开(统一宏)
    if config.autoBurst and UnitAffectingCombat("player") and burstReady() then
        return 9000001
    end

    -- 4) 圣能 5 点(上限): 立即终结技泄豆, 不浪费溢出
    if holy >= 5 then
        local f = finisher()
        if f then return f end
    end

    -- 5) 神圣意志 proc: 免费终结技
    if dp then
        local f = finisher()
        if f then return f end
    end

    -- 6) 愤怒之锤: <20%斩杀 或 翅膀期(提到攒豆技之前)
    if (hpPct < EXECUTE_PCT or wings) and ready(SpellId.HammerOfWrath) then
        return SpellId.HammerOfWrath
    end

    -- 7) 攒豆技: 3+ 目标用正义之锤替换十字军打击
    if aoeMode then
        if ready(SpellId.HammerRighteous) then return SpellId.HammerRighteous end
    else
        if ready(SpellId.CrusaderStrike) and not U.recentCast(SpellId.CrusaderStrike, 2) then
            return SpellId.CrusaderStrike
        end
    end
    if ready(SpellId.Judgment) then return SpellId.Judgment end
    if aow and ready(SpellId.Exorcism) then return SpellId.Exorcism end

    -- 8) 兜底: 3 豆打终结技(圣能<5 但已够 3 豆时避免继续攒豆溢出)
    if holy >= 3 then
        local f = finisher()
        if f then return f end
    end

    -- 9) 脱战/无技能可打: 平砍兜底
    return 6603
end

-- ===== 注册（§6）=====
HuaGuDuo.APL_Ret = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Ret,
    Name = "惩戒圣骑士",
    config = config,
    Specials = {
        { 9000001, "爆发(复仇之怒/神圣复仇者/远古列王)", "auto" },
    },
    debug = function()
        return string.format("圣能=%d 异端=%.1fs 翅膀=%s 神意=%s AOW=%s 血量=%.0f%%",
            U.holyPower(), U.buff(AuraId.Inquisition),
            tostring(U.buff(AuraId.AvengingWrath) > 0), tostring(U.buff(AuraId.DivinePurpose) > 0),
            tostring(U.buff(AuraId.ArtOfWar) > 0), U.hpPct("target"))
    end,
}
HuaGuDuo.APL_Ret.key = "PALADIN:RETRIBUTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PALADIN = HuaGuDuo.APLs.PALADIN or {}
HuaGuDuo.APLs.PALADIN.RETRIBUTION = HuaGuDuo.APL_Ret
return HuaGuDuo.APL_Ret
