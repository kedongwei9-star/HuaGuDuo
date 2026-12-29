--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  恶魔术 Demonology APL（MoP 5.5.4 / 深调优: 统一走公共判定层 HGD_APLUtil）
  循环来源: 5.5.4数据/WARLOCK.md 恶魔学识系优先级（主推变身流）+ 社区模板/WarlockDemonology.lua
  人形态: 腐蚀术保持 -> 末日守卫 -> 古尔丹之手(暗影烈焰刷新) -> 熔火之心灵魂之火
          -> <25% 灵魂之火斩杀 -> 恶魔之怒>=阈值进恶魔变身 -> 地狱烈焰(3+) -> 暗影箭攒怒
  恶魔形态: 黑暗灵魂:知识 -> 末日保持 -> 熔火之心灵魂之火 -> 献祭光环(3+)
            -> 混乱之触泄怒; 变身中绝不推荐普通形态技能(腐蚀术/古尔丹之手/暗影箭)
  纠偏落实: 恶魔之怒>=900 进 Metamorphosis=103958(恶魔变身), 变身态 Touch of Chaos=112089(混乱之触)泄怒;
            MoP 无 Demon Soul, 爆发为 Dark Soul: Knowledge=113861(黑暗灵魂:知识)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Demo then return HuaGuDuo.APL_Demo end

local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil

-- 本地配置
local config = {
    autoBurst = true,    -- 专精爆发总开关（恶魔变身 + 黑暗灵魂:知识 + 种族/药水/饰品）
    autoCurse = false,    -- 元素诅咒（仅在团队由你负责时开启）
    enterMetaAt = 900,    -- 恶魔之怒阈值进变身（0-1000）
}

local HGDParam = { config = config }

-- 阈值常量(文件内常量, 不新增用户开关)
local CORRUPT_LEAD   = 0.3   -- 腐蚀术(瞬发)刷新提前量
local DOOM_LEAD      = 1.0   -- 末日(瞬发)刷新提前量
local SHADOWFLAME_LEAD = 0.5 -- 暗影烈焰刷新提前量
local EXECUTE_HP     = 25    -- 灵魂之火斩杀线
local MANA_TAP       = 25    -- 生命分流的法力下限
local FURY_TOUCH     = 30    -- 混乱之触的恶魔之怒消耗

-- 技能ID表（全部来自 5.5.4数据/WARLOCK.md 恶魔学识系 + 社区模板 包核对）
local SpellId = {
    Metamorphosis    = 103958, -- 恶魔变身（进恶魔形态，半恶魔）
    TouchOfChaos     = 112089, -- 混乱之触（变身态泄恶魔之怒核心技；社区模板记 103964，待核）
    HandOfGuldan     = 105174, -- 古尔丹之手（人形态攒怒+上暗影烈焰；社区模板记 71521，待核）
    Doom             = 603,    -- 末日浩劫（DoT，暴击召野生小鬼）
    Corruption       = 172,    -- 腐蚀术
    ShadowBolt       = 686,    -- 暗影箭（人形态攒恶魔之怒填充）
    SoulFire         = 6353,   -- 灵魂之火（熔火之心 proc / <25% 斩杀加速）
    ImmolationAura   = 109797, -- 献祭光环（变身态 AOE 泄怒；社区模板记 104025，待核）
    Hellfire         = 1949,   -- 地狱烈焰（人形态 AOE）
    DarkSoulKnowledge= 113861, -- 黑暗灵魂:知识（+精通30%/20s，专精爆发）
    SummonDoomguard  = 18540,  -- 召唤末日守卫
    CurseElements    = 1490,   -- 元素诅咒
    LifeTap          = 1454,   -- 生命分流
}

-- 光环ID表
local AuraId = {
    Doom            = 603,    -- 末日浩劫 DoT（目标）
    Corruption      = 172,    -- 腐蚀术 DoT（目标）
    Shadowflame     = 37377, -- 暗影烈焰（古尔丹之手 DoT，可叠层；社区模板记 47960，待核）
    MoltenCore      = 122351, -- 熔火之心 proc（玩家，触发打灵魂之火；社区模板记 122355，待核）
    Metamorphosis   = 103958, -- 恶魔变身 BUFF（玩家，恶魔形态）
    DarkSoulKnowledge = 113861, -- 黑暗灵魂:知识 BUFF（玩家）
    DemonicFury     = 104315, -- 恶魔之怒资源（玩家，power type 15；社区模板记 109145，待核）
}

-- 爆发宏（§3 模板；BurstDefs_MOP 中 WARLOCK:DEMONOLOGY autoBurst = 恶魔变身）
local burstDb = HuaGuDuoDB
local burstMacroOn = not (burstDb and burstDb.autoBurst == false)
local BurstMacroBody = "/cqs\n"
if burstMacroOn then
    BurstMacroBody = BurstMacroBody .. "/cast 恶魔变身\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.Doom, "spell", "末日浩劫" },
    { SpellId.Corruption, "spell", "腐蚀术" },
    { SpellId.CurseElements, "spell", "元素诅咒" },
    { SpellId.HandOfGuldan, "spell", "古尔丹之手" },
    { SpellId.SoulFire, "spell", "灵魂之火" },
    { SpellId.ShadowBolt, "spell", "暗影箭" },
    { SpellId.Metamorphosis, "spell", "恶魔变身" },
    { SpellId.TouchOfChaos, "spell", "混乱之触" },
    { SpellId.ImmolationAura, "spell", "献祭光环" },
    { SpellId.Hellfire, "spell", "地狱烈焰" },
    { SpellId.DarkSoulKnowledge, "spell", "黑暗灵魂：知识" },
    { SpellId.SummonDoomguard, "spell", "召唤末日守卫" },
    { SpellId.LifeTap, "spell", "生命分流" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("恶魔变身") },
}

local function demonicFury()
    return U.power(15)
end

local function APLCallback_Demo()
    if not U.targetValid() then return 6603 end

    local inMeta   = U.buff(AuraId.Metamorphosis) > 0
    local fury     = demonicFury()
    local aoe      = U.aoe(30)
    local hpPct    = U.hpPct()
    local inCombat = UnitAffectingCombat("player")

    -- ===== 恶魔形态（变身中不推荐任何普通形态技能） =====
    if inMeta then
        -- 1) 黑暗灵魂:知识对齐变身窗口(变身中精通收益最高)
        if config.autoBurst and U.ready(SpellId.DarkSoulKnowledge) then
            return SpellId.DarkSoulKnowledge
        end

        -- 2) 末日守卫对齐黑暗灵魂
        if inCombat and U.ready(SpellId.SummonDoomguard)
           and U.buff(AuraId.DarkSoulKnowledge) > 0 then
            return SpellId.SummonDoomguard
        end

        -- 3) 末日保持(60s / 每秒一跳)
        if U.usable(SpellId.Doom)
           and U.dotRefresh(U.debuff(AuraId.Doom), 60, 60, DOOM_LEAD) then
            return SpellId.Doom
        end

        -- 4) 熔火之心 proc: 灵魂之火(变身中仍可施放; 不可用时不强推)
        if U.buff(AuraId.MoltenCore) > 0 and U.usable(SpellId.SoulFire) then
            return SpellId.SoulFire
        end

        -- 5) 3+ 目标: 献祭光环(变身态泄怒 AOE)
        if aoe >= 3 and U.ready(SpellId.ImmolationAura) and U.usable(SpellId.ImmolationAura) then
            return SpellId.ImmolationAura
        end

        -- 6) 泄怒填充: 混乱之触(怒不足时仍为变身态唯一填充技; 不可用则退回灵魂之火)
        if U.usable(SpellId.TouchOfChaos) then
            return SpellId.TouchOfChaos
        end
        if U.usable(SpellId.SoulFire) then
            return SpellId.SoulFire
        end
        return 6603
    end

    -- ===== 人形态：攒怒循环 =====
    -- 1) 腐蚀术保持(18s / 6 跳)
    if U.dotRefresh(U.debuff(AuraId.Corruption), 18, 6, CORRUPT_LEAD) then
        return SpellId.Corruption
    end

    -- 2) 元素诅咒（团队负责才开）
    if config.autoCurse and U.debuff(AuraId.CurseElements) <= 0 then
        return SpellId.CurseElements
    end

    -- 3) 古尔丹之手: 就绪且暗影烈焰将断(攒怒 + 补 DoT)
    if U.ready(SpellId.HandOfGuldan) and U.usable(SpellId.HandOfGuldan)
       and U.dotRefresh(U.debuff(AuraId.Shadowflame), 6, 3, SHADOWFLAME_LEAD) then
        return SpellId.HandOfGuldan
    end

    -- 4) 熔火之心 proc: 灵魂之火
    if U.buff(AuraId.MoltenCore) > 0 and U.usable(SpellId.SoulFire) then
        return SpellId.SoulFire
    end

    -- 5) <25% 斩杀: 灵魂之火
    if hpPct <= EXECUTE_HP and U.usable(SpellId.SoulFire) then
        return SpellId.SoulFire
    end

    -- 6) 恶魔之怒达标: 进变身(爆发宏含种族/饰品/药水; 关闭 autoBurst 时只放变身)
    if fury >= (config.enterMetaAt or 900) and U.ready(SpellId.Metamorphosis) then
        if config.autoBurst and burstMacroOn then
            return 9000001
        end
        return SpellId.Metamorphosis
    end

    -- 7) 3+ 目标: 人形态地狱烈焰
    if aoe >= 3 then
        return SpellId.Hellfire
    end

    -- 8) 法力过低且血线安全: 生命分流
    if U.pct(0) < MANA_TAP and (UnitHealth("player") / (UnitHealthMax("player") or 1)) > 0.5 then
        return SpellId.LifeTap
    end

    -- 9) 填充: 暗影箭攒恶魔之怒
    return SpellId.ShadowBolt
end

-- ===== 注册 =====
HuaGuDuo.APL_Demo = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Demo,
    Name = "恶魔学识术士",
    config = config,
    Specials = {
        { 9000001, "爆发(恶魔变身)", "auto" },
    },
    debug = function()
        return string.format("恶魔之怒=%d/%d 变身=%s 末日余=%.1fs 腐蚀余=%.1fs 黑暗知识=%s",
            demonicFury(), U.powerMax(15),
            U.buff(AuraId.Metamorphosis) > 0 and "ON" or "off",
            U.debuff(AuraId.Doom),
            U.debuff(AuraId.Corruption),
            U.buff(AuraId.DarkSoulKnowledge) > 0 and "ON" or "cd")
    end,
}
HuaGuDuo.APL_Demo.key = "WARLOCK:DEMONOLOGY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.DEMONOLOGY = HuaGuDuo.APL_Demo
return HuaGuDuo.APL_Demo
