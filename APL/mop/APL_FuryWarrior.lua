--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil     -- 公共判定层(HGD_APLUtil.lua, TOC 已先加载)
--[[
  狂暴战 Fury APL（MoP 5.5.4 / 社区5.4 + 社区循环模板）
  循环来源: 5.5.4数据/WARRIOR.md 优先级 + 模板/WarriorFury.lua 法术ID核对
  资源: 怒气(SPELL_POWER=1)。核心: 嗜血卡CD触发激怒(12880)、怒击(85288/层数buff131116)
        留层给巨人窗口、血之气息(46916)免费狂风打击、巨人打击(86346)破甲窗口爆发、斩杀期怒全给斩杀。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Fury then return HuaGuDuo.APL_Fury end

local config = {
    autoBurst = true,   -- 专精爆发总开关（必含）
    useAoE = true,      -- AOE(>=2目标)自动用旋风斩叠血肉劈开
}

local HGDParam = { config = config }

-- 阈值常量(中文注释)
local EXECUTE_PCT = 20   -- 斩杀线
local HS_RAGE     = 90   -- 英勇打击泄怒线
local AOE_WHIRL   = 2    -- 旋风(AOE)目标数
local AOE_STORM   = 3    -- 剑刃风暴/风暴之锤目标数

local SpellId = {
    Bloodthirst   = 23881,  -- 嗜血（标志技，产怒/触发激怒）
    RagingBlow    = 85288,  -- 怒击（激怒期间可用，最多2层）
    WildStrike    = 100130, -- 狂风打击（filler，血之气息免费）
    ColossusSmash = 86346,  -- 巨人打击（破甲窗口）
    Execute       = 5308,    -- 斩杀（<20%）
    Whirlwind     = 1680,   -- 旋风（AOE叠血肉劈开）
    HeroicStrike  = 78,      -- 英勇打击（满怒泄怒）
    BattleShout   = 6673,    -- 战斗怒吼（AP buff）
    Bladestorm    = 46924,   -- 剑刃风暴（天赋爆发）
    DragonRoar    = 118000,  -- 巨龙怒吼（天赋爆发）
    Bloodbath     = 12292,   -- 浴血奋战（天赋爆发）
    StormBolt     = 107570,  -- 风暴之锤（天赋）
    SkullBanner   = 114206,  -- 骷髅旗（团队爆发对齐；A2: 114203 不是骷髅旗）
}
local AuraId = {
    ColossusSmash    = 86346,  -- 巨人打击 目标破甲debuff
    RagingBlowStacks = 131116, -- 怒击层数buff（激怒触发，最多2层）
    Enrage           = 12880,  -- 激怒（自身物理增伤）
    Bloodsurge       = 46916,  -- 血之气息（下次狂风免费）
    BattleShout      = 6673,   -- 战斗怒吼buff
    Recklessness     = 1719,   -- 鲁莽(BUFF)
}

local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 鲁莽\n"
end
BurstMacroBody = BurstMacroBody .. Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("鲁莽") },
    { SpellId.BattleShout,   "spell", "战斗怒吼" },
    { SpellId.ColossusSmash, "spell", "巨人打击" },
    { SpellId.Bloodthirst,   "spell", "嗜血" },
    { SpellId.RagingBlow,    "spell", "怒击" },
    { SpellId.WildStrike,    "spell", "狂风打击" },
    { SpellId.Execute,       "spell", "斩杀" },
    { SpellId.Whirlwind,     "spell", "旋风" },
    { SpellId.HeroicStrike,  "spell", "英勇打击" },
    { SpellId.Bladestorm,    "spell", "剑刃风暴" },
    { SpellId.DragonRoar,    "spell", "巨龙怒吼" },
    { SpellId.Bloodbath,     "spell", "浴血奋战" },
    { SpellId.StormBolt,     "spell", "风暴之锤" },
    { SpellId.SkullBanner,   "spell", "骷髅旗" },
    { 6603, "macro", "/startattack" },
}

local function APLCallback_Fury()
    -- 无目标兜底(协议)
    if not U.targetValid() then return 6603 end

    local tHp = U.hpPct()
    local rage = U.rage()
    local csRem = U.debuff(AuraId.ColossusSmash)
    local csUp = csRem > 0
    local rb = select(2, U.buff(AuraId.RagingBlowStacks))   -- 怒击可用层数
    local surge = U.buff(AuraId.Bloodsurge) > 0
    local aoe = (config.useAoE and U.aoe()) or 0            -- 近战默认 9.9 码

    --[2026-11-03 资源规划: 巨人打击CD<=6s且窗口未开时预存怒气, 不提前泄怒]
    local csCd = Engine.getSpellCD(SpellId.ColossusSmash) or 0
    local pooling = (not csUp) and csCd > 0 and csCd <= 6 and tHp >= EXECUTE_PCT

    -- 1) 战斗怒吼buff断则补
    if U.buff(AuraId.BattleShout) < 1 and U.ready(SpellId.BattleShout) then
        return SpellId.BattleShout
    end

    -- 2) 巨人打击: 目标无破甲时开窗口(最高优先)
    if csRem <= 0 and U.ready(SpellId.ColossusSmash) then
        return SpellId.ColossusSmash
    end

    -- 3) 斩杀期(<20%): 怒气全给斩杀
    if tHp < EXECUTE_PCT and rage >= 30 and U.ready(SpellId.Execute) then
        return SpellId.Execute
    end

    -- 4) 嗜血卡CD（产怒/触发激怒与怒击层数）
    if U.ready(SpellId.Bloodthirst) then
        return SpellId.Bloodthirst
    end

    -- 5) 怒击: 巨人窗口内有层数即打; 窗口外攒到2层才打(留1层给巨人窗口)
    if csUp and rb >= 1 and U.ready(SpellId.RagingBlow) then
        return SpellId.RagingBlow
    end
    if rb >= 2 and U.ready(SpellId.RagingBlow) then
        return SpellId.RagingBlow
    end

    -- 6) 血之气息proc: 免费狂风打击优先, 不浪费proc
    if surge and U.ready(SpellId.WildStrike) then
        return SpellId.WildStrike
    end

    -- 7) 天赋爆发: 浴血奋战(窗口/鲁莽) / 风暴之锤(窗口或3+目标)
    if U.known(SpellId.Bloodbath) and U.ready(SpellId.Bloodbath)
       and (csUp or U.buff(AuraId.Recklessness) > 0) then
        return SpellId.Bloodbath
    end
    if U.known(SpellId.StormBolt) and U.ready(SpellId.StormBolt)
       and (csUp or aoe >= AOE_STORM) then
        return SpellId.StormBolt
    end

    -- 8) 多目标 2+: 旋风叠血肉劈开
    if aoe >= AOE_WHIRL and U.ready(SpellId.Whirlwind) then
        return SpellId.Whirlwind
    end

    -- 9) 窗口内狂风填充
    if csUp and rage >= 20 and U.ready(SpellId.WildStrike) then
        return SpellId.WildStrike
    end

    -- 10) 天赋爆发: 剑刃风暴(3+目标或窗口内) / 巨龙怒吼(窗口内或3+目标)
    if U.known(SpellId.Bladestorm) and U.ready(SpellId.Bladestorm)
       and (aoe >= AOE_STORM or csUp or U.buff(AuraId.Recklessness) > 0) then
        return SpellId.Bladestorm
    end
    if U.known(SpellId.DragonRoar) and U.ready(SpellId.DragonRoar) and (csUp or aoe >= AOE_STORM) then
        return SpellId.DragonRoar
    end

    -- 11) 骷髅旗: 与巨人窗口/鲁莽对齐
    if U.known(SpellId.SkullBanner) and U.ready(SpellId.SkullBanner)
       and (csUp or U.buff(AuraId.Recklessness) > 0) then
        return SpellId.SkullBanner
    end

    -- 12) 狂风打击filler: 预存期不打; 怒气逼近上限(>=90)无视预存强泄防溢出
    if (not pooling and rage >= 45) or rage >= 90 then
        if U.ready(SpellId.WildStrike) then return SpellId.WildStrike end
    end

    -- 13) 英勇打击泄怒(off-GCD): 预存期不泄; 怒>=90防溢出
    if not pooling and rage >= HS_RAGE and U.ready(SpellId.HeroicStrike) then
        return SpellId.HeroicStrike
    end

    return 6603
end

HuaGuDuo.APL_Fury = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Fury),
    Name = "狂怒战士",
    config = config,
    Specials = {
        { 9000001, "爆发(鲁莽)", "auto" },
    },
    debug = function()
        return string.format("怒气=%d 巨人窗口=%s 怒击层=%d 激怒=%s 血之气息=%s 血量=%.0f%%",
            U.rage(), tostring(U.debuff(AuraId.ColossusSmash) > 0),
            select(2, U.buff(AuraId.RagingBlowStacks)), tostring(U.buff(AuraId.Enrage) > 0),
            tostring(U.buff(AuraId.Bloodsurge) > 0), U.hpPct())
    end,
}
HuaGuDuo.APL_Fury.key = "WARRIOR:FURY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.FURY = HuaGuDuo.APL_Fury
return HuaGuDuo.APL_Fury
