--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  平衡德鲁伊 Balance Druid APL（燃烧的远征周年服 2.5.x / TBC）
  参考: wowsims/tbc druid balance + Hekili-TBC 鸟德；技能ID经 TalentEmuX/Data/bcc.lua 校验
  TBC 真实机制:
    - 主力星火术(26986)；法力紧张时改用愤怒(26985)省蓝；
    - 精灵之火(26993)、虫群(27013)、月火术(26988, 含12s DoT) 三个 upkeep；
    - 自然之力(33831, 41点平衡天赋, 3min) 召唤3只树人爆发；自然迅捷(17116)+愤怒 作为第二爆发；
    - 枭兽形态(24858) 常驻；激活(29166) 对自身施放回蓝(宏 [@player])；
    - 无星辰坠落/月蚀/太阳光束(WLK+机制)；
    - 飓风(27012) 是地面目标法术(TargetPoint)：TBC 宏无法自动选点, 故本 APL 不做自动化,
      避免 HUD 推荐一个按宏无法落点施放的技能(需要 AOE 时请手动施放)。
]]
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Balance then return HuaGuDuo.APL_Balance end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,        -- 自然之力 / 自然迅捷+愤怒
    keepMoonkinForm = true,  -- 自动保持枭兽形态
    maintainFaerieFire = true,
    useInnervate = true,     -- 低蓝激活
    innervateAt = 25,
}

local WAParam = { config = config }

local SpellId = {
    Wrath         = 26985, -- 愤怒 rank10
    Starfire      = 26986, -- 星火术 rank8
    Moonfire      = 26988, -- 月火术 rank12
    InsectSwarm   = 27013, -- 虫群 rank6
    FaerieFire    = 26993, -- 精灵之火(平衡版) rank5
    MoonkinForm   = 24858, -- 枭兽形态
    ForceOfNature = 33831, -- 自然之力(41点平衡)
    NaturesSwift  = 17116, -- 自然迅捷(恢复天赋, 可选)
    Innervate     = 29166, -- 激活(对自己施放)
}

local AuraId = {
    MoonkinForm = 24858,
    NaturesGrace = 16880, -- 自然之赐(暴击后加速)
    -- 精灵之火debuff各rank
    FaerieFire = { 770, 778, 9749, 9907, 26993 },
}

local burstDb = HuaGuDuoDB
local FoNMacro = ""
local NSMacroBody = ""
if not (burstDb and burstDb.autoBurst == false) then
    FoNMacro = FoNMacro .. "/cast 自然之力\n"
    NSMacroBody = "/cast 自然迅捷\n/cast 愤怒\n"
end
FoNMacro = FoNMacro .. Engine.getBurstDynamicPart() .. ""

local ActionList = {
    { 9000001, "macro", FoNMacro, GetSpellTexture(SpellId.ForceOfNature) },
    { 9000002, "macro", NSMacroBody, GetSpellTexture(SpellId.NaturesSwift) },
    { SpellId.MoonkinForm,   "spell", "枭兽形态" },
    { SpellId.FaerieFire,    "spell", "精灵之火" },
    { SpellId.InsectSwarm,   "spell", "虫群" },
    { SpellId.Moonfire,      "spell", "月火术" },
    { SpellId.Starfire,      "spell", "星火术" },
    { SpellId.Wrath,         "spell", "愤怒" },
    { SpellId.Innervate,     "macro", "/cast [@player] 激活", GetSpellTexture(SpellId.Innervate) },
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
local function debuffRemain(id)
    if type(id) == "table" then
        for i = 1, #id do
            local r = tonumber((Engine.getDebuff("target", id[i], "HARMFUL"))) or 0
            if r > 0 then return r end
        end
        return 0
    end
    return tonumber((Engine.getDebuff("target", id, "HARMFUL"))) or 0
end
local function manaPct()
    return tonumber(Engine.manaPct()) or 100
end
local function known(id)
    return Engine.isSpellKnown and Engine.isSpellKnown(id) or false
end

-- 目标剩余存活秒(无参); 999 = 无目标/无掉血速率(视为长期存活)
local function targetTimeToDie()
    return tonumber(Engine.getTargetDeadTime()) or 999
end

-- ===== 决策 =====
-- 本地节流: 爆发 120s(自然之力/饰品)
local lastBurst = 0

local function APLCallback_Balance()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end

    local win = winSec()
    local mana = manaPct()
    local now = GetTime()
    local ttd = targetTimeToDie()

    -- 0) 保持枭兽形态(未变身则先变身, 否则损失法伤/护甲/光环)
    if config.keepMoonkinForm and known(SpellId.MoonkinForm)
        and buffRemain(AuraId.MoonkinForm) <= 0 then
        -- 枭兽形态本身是变形, 不在枭兽形态时直接变身
        if Engine.isUsable(SpellId.MoonkinForm) then return SpellId.MoonkinForm end
    end

    -- 1) 自然之力爆发: 目标剩余存活>15s 且 (自然之力CD就绪 或 饰品就绪), 本地 120s 节流
    if config.autoBurst and known(SpellId.ForceOfNature) and ttd > 15
        and (cd(SpellId.ForceOfNature) <= win
            or (Engine.hasAnyBurstReady and Engine.hasAnyBurstReady()))
        and (now - lastBurst) >= 120 then
        lastBurst = now
        return 9000001
    end

    -- 2) 自然迅捷+愤怒(若点了恢复系NS)
    if config.autoBurst and known(SpellId.NaturesSwift)
        and cd(SpellId.NaturesSwift) <= win and ready(SpellId.Wrath) then
        return 9000002
    end

    -- 3) 低蓝激活(对自己) 
    if config.useInnervate and mana < (tonumber(config.innervateAt) or 25)
        and known(SpellId.Innervate) and cd(SpellId.Innervate) <= win then
        return SpellId.Innervate
    end

    -- 4) 精灵之火 maintenance (debuff <=5s 补, 目标剩余存活>8s 才值得补)
    if config.maintainFaerieFire and known(SpellId.FaerieFire) and ttd > 8
        and debuffRemain(AuraId.FaerieFire) <= 5 and ready(SpellId.FaerieFire) then
        return SpellId.FaerieFire
    end

    -- 5) 虫群 DoT
    if known(SpellId.InsectSwarm) and ttd > 8 and debuffRemain(SpellId.InsectSwarm) <= 2
        and ready(SpellId.InsectSwarm) then
        return SpellId.InsectSwarm
    end

    -- 6) 月火术 DoT(TBC月火带12s持续伤害)
    if known(SpellId.Moonfire) and ttd > 8 and debuffRemain(SpellId.Moonfire) <= 2
        and ready(SpellId.Moonfire) then
        return SpellId.Moonfire
    end

    -- 7) 填充: 蓝>45% 用星火术(伤害更高), 蓝<=45% 用愤怒(省蓝)
    if mana > 45 then
        if ready(SpellId.Starfire) then return SpellId.Starfire end
        if ready(SpellId.Wrath) then return SpellId.Wrath end
    else
        if ready(SpellId.Wrath) then return SpellId.Wrath end
        if ready(SpellId.Starfire) then return SpellId.Starfire end
    end

    return 6603
end

HuaGuDuo.APL_Balance = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Balance,
    Name = "wowsims/tbc 平衡标准(星火+三DoT)",
    config = config,
    Specials = {
        { 9000001, "爆发(自然之力+饰品)", "auto" },
        { 9000002, "自然迅捷+愤怒(可选天赋)", "auto" },
    },
    debug = function()
        return string.format("枭兽=%.0fs | 自然之力CD=%.1fs | 虫群=%.1fs | 月火=%.1fs | 精灵火=%.1fs | 法力=%.0f%%",
            buffRemain(AuraId.MoonkinForm), cd(SpellId.ForceOfNature),
            debuffRemain(SpellId.InsectSwarm), debuffRemain(SpellId.Moonfire),
            debuffRemain(AuraId.FaerieFire), manaPct())
    end,
}
HuaGuDuo.APL_Balance.key = "DRUID:BALANCE"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.BALANCE = HuaGuDuo.APL_Balance
return HuaGuDuo.APL_Balance
