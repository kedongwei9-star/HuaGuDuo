--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  暗影牧师 Shadow Priest APL (MoP 5.5.4)
  循环意图: 痛/触双DoT按跳刷新 -> 3宝珠泄噬灵疫病 -> <20%暗言术:灭斩杀(反伤前先看自身血)
             -> 心灵震爆攒珠 -> 90级天赋(光晕/瀑流/神圣之星, 只推荐已学的那个) -> 精神鞭笞填充;
             3+目标精神灼烧; 移动只打瞬发; 暗影魔/能量灌注对齐泄珠窗口.
  --[说明] "黑暗灵魂"为术士技能, 暗牧对应爆发急速CD为能量灌注(10060), 已在此实现.
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Shadow then return HuaGuDuo.APL_Shadow end

local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst = true,       -- 爆发总开关 (能量灌注 + 暗影魔/心灵幻灵)
    useMindSear = true,     -- 3+目标精神灼烧AOE
}

local HGDParam = { config = config }

-- 技能ID表 (MoP 5.5.4)
local S = {
    Shadowform       = 15473, -- 暗影形态
    ShadowWordPain   = 589,   -- 暗言术:痛
    VampiricTouch    = 34914, -- 吸血鬼之触
    DevouringPlague  = 2944,  -- 噬灵疫病
    MindBlast        = 8092,  -- 心灵震爆
    MindSpike        = 73510, -- 心灵尖刺
    ShadowWordDeath  = 32379, -- 暗言术:灭
    MindFlay         = 15407, -- 精神鞭笞
    MindSear         = 48045, -- 精神灼烧
    Shadowfiend      = 34433, -- 暗影魔
    Mindbender       = 123040, -- 心灵幻灵(天赋, 替换暗影魔)
    PowerInfusion    = 10060, -- 能量灌注
    Halo             = 120517, -- 光晕(90级天赋)
    Cascade          = 121135, -- 瀑流(90级天赋)
    DivineStar       = 110744, -- 神圣之星(90级天赋)
    InnerFocus       = 14751, -- 心灵专注
    InnerFire        = 48168, -- 心灵之火
    VampiricEmbrace  = 15286, -- 吸血鬼的拥抱
    Spirit           = 48073, -- 神圣之灵
    ShadowWordAbyss  = 1299469, -- 暗言术:渊(时光服自定义)
}

local AuraId = {
    ShadowOrbs     = 77487, -- 暗影宝珠 buff(部分客户端用power(13), 两者取高)
    Shadowform     = 15473,
    PainDot        = 589,
    TouchDot       = 34914,
    PlagueDot      = 2944,
}

local CLIP_OFFSET = 100000
local FOCUS_OFFSET = 200000

--[保留原有动作行: 自定义暗言术:渊与焦点/引导宏仍在ActionList内, 仅优先级不再推荐渊]
local ActionList = {
    -- 不用 [nochanneling] 宏: 预读队列在引导结束前需要能排入下一发, nochanneling 会让排队窗口内
    -- 的点击变成 "宏无效果"(mock 记为失败, 真机表现为引导末尾掉档)。引导保护由 Executor 负责。
    {S.MindFlay, "spell", "精神鞭笞", GetSpellTexture("精神鞭笞")},

    {S.VampiricTouch, "spell", "吸血鬼之触", GetSpellTexture("吸血鬼之触")},
    {S.DevouringPlague, "spell", "噬灵疫病", GetSpellTexture("噬灵疫病")},
    {S.MindBlast, "spell", "心灵震爆", GetSpellTexture("心灵震爆")},
    {S.InnerFocus, "spell", "心灵专注", GetSpellTexture("心灵专注")},
    --[2026-12-30 APL审计: Callback 在宝珠>=2/多目标时返回 S.PowerInfusion(10060), 但 ActionList 缺行,
    -- mapSpellToIndex 落空会清空推荐(HUD 熄灭) → 爆发窗口无法开启]
    {S.PowerInfusion, "spell", "能量灌注", GetSpellTexture("能量灌注")},
    {S.ShadowWordDeath, "spell", "暗言术：灭", GetSpellTexture("暗言术：灭")},
    {S.ShadowWordPain, "spell", "暗言术：痛", GetSpellTexture("暗言术：痛")},
    {S.Shadowfiend, "spell", "暗影魔", GetSpellTexture("暗影魔")},
    {S.MindSear, "spell", "精神灼烧", GetSpellTexture("精神灼烧")},
    {S.ShadowWordAbyss, "macro", "/cast [nochanneling] 暗言术：渊", GetSpellTexture("暗言术：渊")},
    {6603, "macro", "/targetenemy [dead][noharm]"},

    {-10000, "macro", "/target focus", GetSpellTexture(6603)},
    {-20000, "macro", "/targetlasttarget", GetSpellTexture(6603)},

    {S.VampiricTouch + CLIP_OFFSET, "macro", "/cast [nochanneling:暗言术：渊] 吸血鬼之触", GetSpellTexture("吸血鬼之触")},
    {S.DevouringPlague + CLIP_OFFSET, "macro", "/cqs\\n/cast [nochanneling:暗言术：渊] 噬灵疫病", GetSpellTexture("噬灵疫病")},
    {S.MindBlast + CLIP_OFFSET, "macro", "/cast [nochanneling:暗言术：渊] 心灵震爆", GetSpellTexture("心灵震爆")},
    {S.InnerFocus + CLIP_OFFSET, "macro", "/cqs\\n/cast [nochanneling:暗言术：渊] 心灵专注\\n/cast [nochanneling:暗言术：渊] 暗言术：灭", GetSpellTexture("心灵专注")},
    {S.ShadowWordDeath + CLIP_OFFSET, "macro", "/cqs\\n/cast [nochanneling:暗言术：渊] 暗言术：灭", GetSpellTexture("暗言术：灭")},
    {S.ShadowWordPain + CLIP_OFFSET, "macro", "/cast [nochanneling:暗言术：渊] 暗言术：痛", GetSpellTexture("暗言术：痛")},
    {S.Shadowfiend + CLIP_OFFSET, "macro", "/cast [nochanneling:暗言术：渊] 暗影魔", GetSpellTexture("暗影魔")},
    {S.ShadowWordAbyss + CLIP_OFFSET, "macro", "/cast 暗言术：渊", GetSpellTexture("暗言术：渊")},

    {S.MindFlay + FOCUS_OFFSET, "macro", "/cast [target=focus,nochanneling:暗言术：渊] 精神鞭笞", GetSpellTexture("精神鞭笞")},

    {S.ShadowWordPain + FOCUS_OFFSET, "macro", "/cast [target=focus,nochanneling] 暗言术：痛", GetSpellTexture("暗言术：痛")},

    {S.ShadowWordPain + FOCUS_OFFSET + CLIP_OFFSET, "macro", "/cast [target=focus,nochanneling:暗言术：渊] 暗言术：痛", GetSpellTexture("暗言术：痛")},

    {S.VampiricTouch + FOCUS_OFFSET, "macro", "/cast [target=focus,nochanneling] 吸血鬼之触", GetSpellTexture("吸血鬼之触")},

    {S.VampiricTouch + FOCUS_OFFSET + CLIP_OFFSET, "macro", "/cast [target=focus,nochanneling:暗言术：渊] 吸血鬼之触", GetSpellTexture("吸血鬼之触")},

    {-30000, "macro", "/cqs\\n/use [nochanneling] 10\\n/use [nochanneling] 13\\n/use [nochanneling] 14\\n/cast [nochanneling] 狮心\\n/cast [nochanneling] 狂暴\\n/cast [nochanneling] 血性狂怒\\n/cqs", 237566},

    {-30000 + CLIP_OFFSET, "macro", "/cqs\\n/use 10\\n/use 13\\n/use 14\\n/cast 狮心\\n/cast 狂暴\\n/cast 血性狂怒\\n/cqs", 237566},

    {S.Mindbender, "spell", "心灵幻灵"},
    {S.Halo, "spell", "光晕"},
    {S.Cascade, "spell", "瀑流"},
    {S.DivineStar, "spell", "神圣之星"},

    {S.Shadowform, "spell", "暗影形态"},
    {S.InnerFire, "spell", "心灵之火"},
    {S.VampiricEmbrace, "spell", "吸血鬼的拥抱"},
    {S.Spirit, "spell", "神圣之灵"},
}

-- 90级天赋三选一: 只取已学且就绪的第一个, 绝不三个同时推荐
local function talent90()
    -- CD 查询在旧客户端对未缓存技能可能返回 0, 用最近施放兜底防连推
    if U.known(S.Halo) and U.ready(S.Halo) and not U.recentCast(S.Halo, 10) then return S.Halo end
    if U.known(S.Cascade) and U.ready(S.Cascade) and not U.recentCast(S.Cascade, 10) then return S.Cascade end
    if U.known(S.DivineStar) and U.ready(S.DivineStar) and not U.recentCast(S.DivineStar, 8) then return S.DivineStar end
    return nil
end

-- 暗影魔/心灵幻灵: 已学优先(心灵幻灵替换暗影魔)
local function fiendSpell()
    -- 召唤物技能 CD 在旧客户端可能查不到, 用最近施放 20s 兜底防连推
    if U.known(S.Mindbender) and U.usable(S.Mindbender) and not U.recentCast(S.Mindbender, 20) then
        return S.Mindbender
    end
    if U.known(S.Shadowfiend) and U.usable(S.Shadowfiend) and not U.recentCast(S.Shadowfiend, 20) then
        return S.Shadowfiend
    end
    return nil
end

local function DecidePriority()
    local win = U.win()

    -- 暗影形态: 任何时候缺失都必须补(核心增伤/减伤形态)
    if U.buff(AuraId.Shadowform) <= 0 then return S.Shadowform end

    local inCombat = UnitAffectingCombat("player")
    if not inCombat then
        if U.buff(S.InnerFire) < 600 then return S.InnerFire end
        if U.buff(S.Spirit) < 600 then return S.Spirit end
    end

    -- 无有效目标: 回退自动选敌(6603)
    if not U.targetValid() then return 6603 end

    -- 法力门: 不足时不推荐耗蓝技能(靠魔杖/回蓝), 避免资源不足仍推荐
    if U.pct(0) < 5 then return 6603 end

    -- 暗影宝珠: power(13) 与宝珠buff取高(不同客户端表现不同)
    local orbs = U.orbs()
    if orbs < 3 then
        local _, st = U.buff(AuraId.ShadowOrbs)
        st = st or 0
        if st > orbs then orbs = st end
    end

    local hp = U.hpPct("target")
    local selfHp = U.hpPct("player")
    local adds = U.aoe(30)
    local moving = U.moving()
    local pain = U.debuff(AuraId.PainDot)
    local vt = U.debuff(AuraId.TouchDot)
    -- 名字兜底: 旧版客户端/不同 rank 下 rank 技能 ID 与光环 ID 不一致
    local painRecent = U.recentCast(S.ShadowWordPain, 18) or U.recentCastName("暗言术：痛", 18)
    local vtRecent = U.recentCast(S.VampiricTouch, 15) or U.recentCastName("吸血鬼之触", 15)

    -- 移动: 只打瞬发(痛/灭/疫病/90天赋), 不引导鞭笞/灼烧
    if moving then
        if U.dotRefresh(pain, 18, 6, win) and not painRecent then
            return S.ShadowWordPain
        end
        if hp <= 20 and selfHp > 25 and U.ready(S.ShadowWordDeath) then return S.ShadowWordDeath end
        if orbs >= 3 then return S.DevouringPlague end
        local t = talent90()
        if t then return t end
        return 6603
    end

    -- DoT: 剩余不足一跳+提前量才补, 避免提前刷;
    -- 已成功施放过且光环查询尚未刷新时按 DoT 时长抑制, 防止连推/白刷
    if U.dotRefresh(pain, 18, 6, win) and not painRecent then
        return S.ShadowWordPain
    end
    if U.dotRefresh(vt, 15, 5, 1.5) and not vtRecent then
        return S.VampiricTouch
    end

    -- 宝珠满3才泄噬灵疫病(<3 不推荐, 溢出不浪费)
    if orbs >= 3 then return S.DevouringPlague end

    -- 斩杀: <20% 且自身血量安全(避免暗言术:灭反伤致死)
    if hp <= 20 and selfHp > 25 and U.ready(S.ShadowWordDeath) then return S.ShadowWordDeath end

    -- 能量灌注: 对齐泄珠/多目标窗口, 抓到爆发窗口再开
    if config.autoBurst and U.known(S.PowerInfusion) and U.ready(S.PowerInfusion)
        and (orbs >= 2 or adds >= 3) then
        return S.PowerInfusion
    end

    -- 90级天赋: 只推荐已学的那一个
    local t = talent90()
    if t then return t end

    -- 心灵震爆: 宝珠未满且CD就绪即打(攒珠); 旧 rank 下 CD 查询可能落空, 名字兜底 6s
    if orbs < 3 and U.ready(S.MindBlast)
        and not U.recentCast(S.MindBlast, 6) and not U.recentCastName("心灵震爆", 6) then
        return S.MindBlast
    end

    -- 暗影魔/心灵幻灵: 战斗中CD就绪即用(回蓝+伤害)
    local fiend = fiendSpell()
    if config.autoBurst and fiend and U.ready(fiend) then return fiend end

    -- 3+目标: 精神灼烧(引导, 移动时已在上面拦截)
    if config.useMindSear and adds >= 3 and U.usable(S.MindSear) then return S.MindSear end

    -- 填充: 精神鞭笞
    if U.usable(S.MindFlay) then return S.MindFlay end
    return 6603
end

local function APLCallback_ShadowPriest()
    return DecidePriority()
end

HuaGuDuo.APL_Shadow = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_ShadowPriest,
    Name = "暗影牧师",
    config = config,
    Specials = {
        { 9000001, "爆发(能量灌注/暗影魔)", "auto" },
    },
    key = "PRIEST:SHADOW",
    debug = function()
        local orbs = U.orbs()
        if orbs < 3 then
            local _, st = U.buff(AuraId.ShadowOrbs)
            st = st or 0
            if st > orbs then orbs = st end
        end
        return string.format("宝珠=%d/3 | 痛=%.1fs | 触=%.1fs | 疫病=%.1fs | 震爆CD=%.1fs | 目标血=%.1f%% | AOE=%d",
            orbs,
            U.debuff(AuraId.PainDot),
            U.debuff(AuraId.TouchDot),
            U.debuff(AuraId.PlagueDot),
            Engine.getSpellCD(S.MindBlast),
            U.hpPct("target"),
            U.aoe(30))
    end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PRIEST = HuaGuDuo.APLs.PRIEST or {}
HuaGuDuo.APLs.PRIEST.SHADOW = HuaGuDuo.APL_Shadow
return HuaGuDuo.APL_Shadow
