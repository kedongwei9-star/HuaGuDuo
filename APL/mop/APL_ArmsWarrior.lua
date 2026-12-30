--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil     -- 公共判定层(HGD_APLUtil.lua, TOC 已先加载)
--[[
  武器战 Arms APL（MoP 5.5.4 / 社区5.4 + 社区循环模板）
  循环来源: 5.5.4数据/WARRIOR.md 优先级 + 模板/WarriorArms.lua 法术ID核对
  资源: 怒气(SPELL_POWER=1, 上限100)。核心: 巨人打击破甲窗口(86346)内外分流、
        致死打击卡CD、撕裂按剩余跳数保持、斩杀期怒全给斩杀、压制靠鲜血体味(60503)层数。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Arms then return HuaGuDuo.APL_Arms end

local config = {
    autoBurst = true,   -- 专精爆发总开关（必含）
    useAoE = true,      -- AOE(>=2目标)自动用横扫/旋风
}

local HGDParam = { config = config }

-- 阈值常量(中文注释)
local REND_DUR      = 15   -- 撕裂持续(秒)
local REND_TICKS    = 5    -- 撕裂总跳数(3秒一跳)
local EXECUTE_PCT   = 20   -- 斩杀线
local HS_RAGE       = 90   -- 英勇打击泄怒线
local AOE_SWEEP     = 2    -- 横扫攻击目标数
local AOE_STORM     = 3    -- 剑刃风暴/旋风目标数

local SpellId = {
    ColossusSmash = 86346,  -- 巨人打击（破甲debuff核心，MoP施放ID）
    MortalStrike  = 12294,  -- 致死打击（标志技，产怒）
    Overpower     = 7384,   -- 压制（鲜血体味层数）
    Execute       = 5308,   -- 斩杀（<20%，怒>=30）
    Slam          = 1464,   -- 猛击（窗口内/高怒 filler）
    Rend          = 772,    -- 撕裂（DoT保持）
    HeroicStrike  = 78,     -- 英勇打击（满怒泄怒，off-GCD）
    BattleShout   = 6673,   -- 战斗怒吼（AP buff保持）
    Whirlwind     = 1680,   -- 旋风（AOE）
    SweepingStrike= 12328,  -- 横扫攻击（AOE/2目标）
    Bladestorm    = 46924,  -- 剑刃风暴（天赋爆发）
    DragonRoar    = 118000, -- 巨龙怒吼（天赋爆发）
    SkullBanner   = 114206, -- 骷髅旗（团队爆发对齐；A2: 114203 不是骷髅旗）
    DeadlyCalm    = 85730,  -- 致命平静（天赋, 爆发窗口免怒气）
}
local AuraId = {
    ColossusSmash = 86346,  -- 巨人打击 目标破甲debuff(6s)
    Rend          = 94009,  -- 撕裂 目标DoT
    BattleShout   = 6673,   -- 战斗怒吼 自身AP buff
    TasteForBlood = 60503,  -- 鲜血体味（压制层数）
    SuddenDeath   = 52437,  -- 猝死（免费斩杀proc）
    Recklessness  = 1719,   -- 鲁莽(BUFF)
    SweepingStrike= 12328,  -- 横扫攻击(BUFF)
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
    { SpellId.MortalStrike,  "spell", "致死打击" },
    { SpellId.Execute,       "spell", "斩杀" },
    { SpellId.Overpower,     "spell", "压制" },
    { SpellId.Slam,          "spell", "猛击" },
    { SpellId.Rend,          "spell", "撕裂" },
    { SpellId.HeroicStrike,  "spell", "英勇打击" },
    { SpellId.Whirlwind,     "spell", "旋风" },
    { SpellId.SweepingStrike,"spell", "横扫攻击" },
    { SpellId.Bladestorm,    "spell", "剑刃风暴" },
    { SpellId.DragonRoar,    "spell", "巨龙怒吼" },
    { SpellId.SkullBanner,   "spell", "骷髅旗" },
    { SpellId.DeadlyCalm,    "spell", "致命平静" },
    { 6603, "macro", "/startattack" },
}

--[A4 2026-12-30 数据审计: 85730(致命平静)是天赋法术, 只有"已学(known)"不够 ——
--客户端解析不到(不同rank/未学/无此ID)时, HUD 会指向一个按不出来、也取不到图标/名字的行.
--改为 known + Engine.resolveID 双门: 两道都通过才允许进入推荐.
--注意: 只加门不删行 —— 行留在 ActionList, 命中时由上面两道门拦下;
--删行会让"已学但解析不到"的分支退化成静默跳过, 反而更难排查]
local function talentCastable(id)
    if not U.known(id) then return false end
    if not (Engine.resolveID and Engine.resolveID(id)) then return false end
    return true
end

local function APLCallback_Arms()
    -- 无目标兜底(协议)
    if not U.targetValid() then return 6603 end

    local tHp = U.hpPct()
    local rage = U.rage()                       -- 怒气
    local csRem = U.debuff(AuraId.ColossusSmash)
    local csUp = csRem > 0
    local sudden = U.buff(AuraId.SuddenDeath) > 0
    local tb = select(2, U.buff(AuraId.TasteForBlood))   -- 压制可用层数
    local aoe = (config.useAoE and U.aoe()) or 0          -- 近战默认 9.9 码

    --[2026-11-03 资源规划: 巨人打击CD<=6s且窗口未开时预存怒气, 不提前泄怒]
    local csCd = Engine.getSpellCD(SpellId.ColossusSmash) or 0
    local pooling = (not csUp) and csCd > 0 and csCd <= 6 and tHp >= EXECUTE_PCT

    -- 1) 战斗怒吼 buff 断则补
    if U.buff(AuraId.BattleShout) < 1 and U.ready(SpellId.BattleShout) then
        return SpellId.BattleShout
    end

    -- 2) 巨人打击: 目标无破甲debuff时立即开窗口(最高优先)
    if csRem <= 0 and U.ready(SpellId.ColossusSmash) then
        return SpellId.ColossusSmash
    end

    -- 3) 斩杀期(<20%): 怒气全给斩杀; 猝死proc免费斩杀无视血量(窗口内更优先)
    if tHp < EXECUTE_PCT and rage >= 30 and U.ready(SpellId.Execute) then
        return SpellId.Execute
    end
    if sudden and U.ready(SpellId.Execute) then
        return SpellId.Execute
    end

    -- 4) 撕裂DoT: 按剩余跳数刷新(剩余不足一跳才补, 不提前刷不漏刷)
    local rendRem = U.debuff(AuraId.Rend)
    if rage >= 10 and U.ready(SpellId.Rend)
       and (rendRem <= 0 or U.dotRefresh(rendRem, REND_DUR, REND_TICKS)) then
        return SpellId.Rend
    end

    -- 5) 压制: 鲜血体味有层数即打(proc优先, 不浪费)
    if tb > 0 and U.ready(SpellId.Overpower) then
        return SpellId.Overpower
    end

    -- 6) 致死打击卡CD(窗口内主要伤害)
    if U.ready(SpellId.MortalStrike) then
        return SpellId.MortalStrike
    end

    -- 7) 猛击: 巨人窗口内全力泄怒; 非预存期怒>=70填充; 怒气>=90无视预存强泄防溢出
    if csUp and rage >= 25 and U.ready(SpellId.Slam) then
        return SpellId.Slam
    end
    if (not pooling and rage >= 70) or rage >= 90 then
        if U.ready(SpellId.Slam) then return SpellId.Slam end
    end

    -- 8) 天赋爆发: 剑刃风暴(3+目标或窗口内) / 巨龙怒吼(窗口内或3+目标)
    if U.known(SpellId.Bladestorm) and U.ready(SpellId.Bladestorm)
       and (aoe >= AOE_STORM or csUp or U.buff(AuraId.Recklessness) > 0) then
        return SpellId.Bladestorm
    end
    if U.known(SpellId.DragonRoar) and U.ready(SpellId.DragonRoar)
       and (csUp or aoe >= AOE_STORM) then
        return SpellId.DragonRoar
    end

    -- 9) 横扫攻击: 2+目标保持(断buff才补, 不重复)
    if aoe >= AOE_SWEEP and U.buff(AuraId.SweepingStrike) <= 0 and U.ready(SpellId.SweepingStrike) then
        return SpellId.SweepingStrike
    end

    -- 10) 多目标 3+: 旋风填充
    if aoe >= AOE_STORM and U.ready(SpellId.Whirlwind) then
        return SpellId.Whirlwind
    end

    -- 11) 爆发对齐: 骷髅旗(团队) / 致命平静(天赋, 免怒气) 仅在窗口内交
    if U.known(SpellId.SkullBanner) and U.ready(SpellId.SkullBanner)
       and (csUp or U.buff(AuraId.Recklessness) > 0) then
        return SpellId.SkullBanner
    end
    if talentCastable(SpellId.DeadlyCalm) and U.ready(SpellId.DeadlyCalm) and csUp then
        return SpellId.DeadlyCalm
    end

    -- 12) 英勇打击泄怒(off-GCD): 预存期不泄; 怒>=90防溢出
    if not pooling and rage >= HS_RAGE and U.ready(SpellId.HeroicStrike) then
        return SpellId.HeroicStrike
    end

    return 6603
end

HuaGuDuo.APL_Arms = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Arms),
    Name = "武器战士",
    config = config,
    Specials = {
        { 9000001, "爆发(鲁莽)", "auto" },
    },
    debug = function()
        return string.format("怒气=%d 巨人窗口=%s 撕裂=%.0fs 体味层=%d 猝死=%s 血量=%.0f%%",
            U.rage(), tostring(U.debuff(AuraId.ColossusSmash) > 0),
            U.debuff(AuraId.Rend), select(2, U.buff(AuraId.TasteForBlood)),
            tostring(U.buff(AuraId.SuddenDeath) > 0), U.hpPct())
    end,
}
HuaGuDuo.APL_Arms.key = "WARRIOR:ARMS"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARRIOR = HuaGuDuo.APLs.WARRIOR or {}
HuaGuDuo.APLs.WARRIOR.ARMS = HuaGuDuo.APL_Arms
return HuaGuDuo.APL_Arms
