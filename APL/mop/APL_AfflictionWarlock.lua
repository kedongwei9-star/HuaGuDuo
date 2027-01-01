--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  痛苦术 Affliction APL（MoP 5.5.4 / 深调优: 统一走公共判定层 HGD_APLUtil）
  循环来源: 5.5.4数据/WARLOCK.md 痛苦系优先级 + 社区模板/WarlockAffliction.lua
  优先级: 黑暗灵魂:苦难爆发 -> 末日守卫 -> 鬼影缠身(碎片>=1) -> 痛苦无常/腐蚀术/痛楚按跳刷新
          -> 3+ 腐蚀之种扩散 -> 碎片溢出泄 -> 吸取灵魂(<=20%) -> 移动邪焰 -> 灾难之握填充
  纠偏落实: 填充为 Malefic Grasp=103103(灾难之握), 斩杀填充 Drain Soul=1120(吸取灵魂);
            MoP 无 Demon Soul, 爆发为 Dark Soul: Misery=113860(黑暗灵魂:苦难)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Aff then return HuaGuDuo.APL_Aff end

local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil

-- 本地配置（APL 自定义开关）
local config = {
    autoBurst = true,   -- 专精爆发总开关（黑暗灵魂:苦难 + 种族/药水/饰品）
    autoCurse = false,   -- 元素诅咒（仅在团队由你负责时开启）
    autoSoulBurn = true, -- 灵魂燃烧快照三 DoT
}

local HGDParam = { config = config }

-- 阈值常量(文件内常量, 不新增用户开关)
local SHARD_MAX      = 4     -- 灵魂碎片上限
local SHARD_OVERFLOW = 3.5   -- 碎片溢出阈值(>=3.5 提前泄)
local HAUNT_LEAD     = 1.5   -- 鬼影缠身读条提前量
local UA_LEAD        = 1.5   -- 痛苦无常读条提前量
local EXECUTE_HP     = 20    -- 吸取灵魂斩杀线
local MANA_TAP       = 25    -- 生命分流的法力下限

-- 技能ID表（全部来自 5.5.4数据/WARLOCK.md 痛苦系 + 社区模板 包核对）
local SpellId = {
    Haunt           = 48181,  -- 鬼影缠身
    Agony           = 980,    -- 痛楚
    Corruption      = 172,    -- 腐蚀术
    UnstableAffliction = 30108, -- 痛苦无常
    MaleficGrasp    = 103103, -- 灾难之握（人形态填充，MoP 专有）
    DrainSoul       = 1120,   -- 吸取灵魂（<=20% 斩杀填充）
    FelFlame        = 77799,  -- 邪焰（移动填充；A1: 77779 不是邪焰，全树统一 77799）
    CurseElements   = 1490,   -- 元素诅咒
    Soulburn        = 74434,   -- 灵魂燃烧
    SoulSwap        = 86121,   -- 灵魂交换
    DarkSoulMisery  = 113860, -- 黑暗灵魂:苦难（+30%急速20s，专精爆发）
    SummonDoomguard = 18540,  -- 召唤末日守卫
    LifeTap         = 1454,   -- 生命分流
    SeedOfCorruption= 27243,  -- 腐蚀之种（AOE）
    ShadowBolt      = 686,    -- 暗影箭（夜幕瞬发 proc；proc buff ID 待核，暂不进循环）
}

-- 光环ID表
local AuraId = {
    Agony          = 980,    -- 痛楚 DoT（目标）
    Corruption     = 172,    -- 腐蚀术 DoT（目标）
    UnstableAffliction = 30108, -- 痛苦无常 DoT（目标）
    Haunt          = 48181,  -- 鬼影缠身易伤（目标）
    CurseElements  = 1490,   -- 元素诅咒（目标）
    ShadowEmbrace  = 32385,  -- 暗影拥抱 3 层（目标，具体层数 aura 待核）
    DarkSoulMisery = 113860, -- 黑暗灵魂:苦难 BUFF（玩家）
    Soulburn       = 74434,   -- 灵魂燃烧 BUFF（玩家）
}

-- DoT 参数: 持续 / 总跳数 / 刷新提前量(读条)
local Dot = {
    Agony      = { id = 980,   duration = 24, ticks = 12, lead = 0.4 }, -- 2s 一跳
    Corruption = { id = 172,   duration = 18, ticks = 6,  lead = 0.3 }, -- 3s 一跳
    UA         = { id = 30108, duration = 14, ticks = 7,  lead = UA_LEAD }, -- 2s 一跳
    Haunt      = { id = 48181, duration = 8,  ticks = 4,  lead = HAUNT_LEAD },
}

-- 爆发宏（§3 模板：config.autoBurst 控制专精爆发技能）
local burstDb = HuaGuDuoDB
local burstMacroOn = not (burstDb and burstDb.autoBurst == false)
local BurstMacroBody = "/cqs\n"
if burstMacroOn then
    BurstMacroBody = BurstMacroBody .. "/cast 黑暗灵魂：苦难\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

-- ActionList（含 6603 平砍兜底行 + 9000001 爆发占位行）
local ActionList = {
    { SpellId.SeedOfCorruption, "spell", "腐蚀之种" },
    { SpellId.Haunt, "spell", "鬼影缠身" },
    { SpellId.Agony, "spell", "痛楚" },
    { SpellId.Corruption, "spell", "腐蚀术" },
    { SpellId.UnstableAffliction, "spell", "痛苦无常" },
    { SpellId.CurseElements, "spell", "元素诅咒" },
    { SpellId.Soulburn, "spell", "灵魂燃烧" },
    { SpellId.MaleficGrasp, "spell", "灾难之握" },
    { SpellId.DrainSoul, "spell", "吸取灵魂" },
    { SpellId.FelFlame, "spell", "邪焰" },
    { SpellId.LifeTap, "spell", "生命分流" },
    { SpellId.SummonDoomguard, "spell", "召唤末日守卫" },
    { SpellId.ShadowBolt, "spell", "暗影箭" },
    --[A5 2026-12-30 数据审计: autoBurst 关闭时 Callback 返回的是真实技能 113860(黑暗灵魂:苦难),
    --原 ActionList 里只有 9000001 爆发宏行, 映射不到 → Executor 清空推荐(HUD 熄灭).
    --补真实技能行, 保证 Callback 的两种返回(宏/技能)都可映射; 宏行保留不动]
    { SpellId.DarkSoulMisery, "spell", "黑暗灵魂：苦难" },
    { 6603, "macro", "/startattack" },
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("黑暗灵魂：苦难") },
}

local function APLCallback_Aff()
    if not U.targetValid() then return 6603 end

    local shards     = U.shards()
    local hpPct      = U.hpPct()
    local aoe        = U.aoe(30)
    local inCombat   = UnitAffectingCombat("player")
    local soulburnUp = U.buff(AuraId.Soulburn)
    local hauntRemain = U.debuff(AuraId.Haunt)
    local uaRemain    = U.debuff(AuraId.UnstableAffliction)

    -- 1) 爆发: 苦难 CD 就绪且已有 DoT 落地 -> 走爆发宏(种族/药水/饰品)
    if config.autoBurst and inCombat and U.ready(SpellId.DarkSoulMisery)
       and (hauntRemain > 0 or uaRemain > 0) then
        return burstMacroOn and 9000001 or SpellId.DarkSoulMisery
    end

    -- 2) 末日守卫对齐苦难窗口
    if inCombat and U.ready(SpellId.SummonDoomguard) and U.buff(AuraId.DarkSoulMisery) > 0 then
        return SpellId.SummonDoomguard
    end

    -- 3) 元素诅咒（团队负责才开）
    if config.autoCurse and U.debuff(AuraId.CurseElements) <= 0 then
        return SpellId.CurseElements
    end

    -- 4) 鬼影缠身: 易伤将断、且碎片 >=1 才用(碎片不足不推荐)
    if U.ready(SpellId.Haunt) and shards >= 1
       and U.dotRefresh(hauntRemain, Dot.Haunt.duration, Dot.Haunt.ticks, Dot.Haunt.lead) then
        return SpellId.Haunt
    end

    -- 5) 碎片溢出: 溢出前用灵魂燃烧给痛苦无常做瞬时快照, 不浪费碎片(提前 10s 预判)
    if config.autoSoulBurn and shards >= SHARD_OVERFLOW and soulburnUp <= 0
       and U.ready(SpellId.Soulburn)
       and U.dotRefresh(uaRemain, Dot.UA.duration, Dot.UA.ticks, 10.0) then
        return SpellId.Soulburn
    end

    -- 6) 痛苦无常: 按剩余跳数刷新(读条提前量含 1.5s 施法; 无常本身不耗碎片)
    if U.dotRefresh(uaRemain, Dot.UA.duration, Dot.UA.ticks, Dot.UA.lead) then
        return SpellId.UnstableAffliction
    end

    -- 7) 腐蚀术: 18s / 6 跳, 只补最后一跳窗口
    if U.dotRefresh(U.debuff(Dot.Corruption.id), Dot.Corruption.duration, Dot.Corruption.ticks, Dot.Corruption.lead) then
        return SpellId.Corruption
    end

    -- 8) 痛楚: 24s / 12 跳(伤害渐强, 不可早刷)
    if U.dotRefresh(U.debuff(Dot.Agony.id), Dot.Agony.duration, Dot.Agony.ticks, Dot.Agony.lead) then
        return SpellId.Agony
    end

    -- 9) 3+ 目标: 灵魂燃烧 + 腐蚀之种扩散(碎片 >=2 才开瞬时版, 否则普通种子)
    if aoe >= 3 then
        if config.autoSoulBurn and shards >= 2 and soulburnUp <= 0 and U.ready(SpellId.Soulburn) then
            return SpellId.Soulburn
        end
        if shards >= 1 then
            return SpellId.SeedOfCorruption
        end
        -- 碎片不足: 不推荐种子, 回落到单体填充
    end

    -- 10) 斩杀: <=20% 吸取灵魂(其引导会刷新三 DoT)
    if hpPct <= EXECUTE_HP and U.usable(SpellId.DrainSoul) then
        return SpellId.DrainSoul
    end

    -- 11) 移动: 邪焰(瞬发, 可移动施放)
    if U.moving() then
        return SpellId.FelFlame
    end

    -- 12) 法力过低且血线安全: 生命分流
    if U.pct(0) < MANA_TAP and (UnitHealth("player") / (UnitHealthMax("player") or 1)) > 0.5 then
        return SpellId.LifeTap
    end

    -- 13) 填充: 灾难之握
    return SpellId.MaleficGrasp
end

-- ===== 注册 =====
HuaGuDuo.APL_Aff = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Aff,
    Name = "痛苦术士",
    config = config,
    Specials = {
        { 9000001, "爆发(黑暗灵魂：苦难)", "auto" },
    },
    debug = function()
        return string.format("碎片=%d/%d 目标血=%.1f%% 痛楚余=%.1fs 无常余=%.1fs 鬼影余=%.1fs 黑暗灵魂=%s",
            U.shards(), SHARD_MAX, U.hpPct(),
            U.debuff(Dot.Agony.id),
            U.debuff(Dot.UA.id),
            U.debuff(AuraId.Haunt),
            U.buff(AuraId.DarkSoulMisery) > 0 and "ON" or "cd")
    end,
}
HuaGuDuo.APL_Aff.key = "WARLOCK:AFFLICTION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.AFFLICTION = HuaGuDuo.APL_Aff
return HuaGuDuo.APL_Aff
