--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  冰霜法师 Frost APL (MoP 5.5.4)
  循环来源:
    [1] wowsims MoP 冰法默认循环 (Frostbolt 填充 / FoF 连锁 / Frozen Orb / Icy Veins 对齐)
    [2] SimulationCraft MoP Mage_Frost actions (单体 + 多目标分支、DoT/炸弹窗口)
    [3] Icy Veins / Wowhead 熊猫人怀旧服冰法指南 (起手、90 级天赋炸弹、移动)
    [4] 本地适配: 本服"寒冰指 2+1"连锁规则 (见下方红线说明)

  ★ 红线: 寒冰指触发后锁定"两读条 + 一瞬发"
     - 触发当拍进入连锁, 依次推荐 寒冰箭 -> 寒冰箭 -> 瞬发
     - 第二发寒冰箭"开始读条"当拍立即切换为瞬发并全程保持 (预读机制会把瞬发排进队列)
     - 瞬发优先级: 深度冻结 > 瞬发霜火之箭 > 冰枪术
     - 不得晚推、短持续、中途换技能

  非连锁期: 水元素常驻 -> 冰冷血脉爆发(含饰品/药水动态段) -> 深冻之球 -> 炸弹 -> 寒冰箭;
  3+ 目标补暴风雪, 5+ 目标优先深冻之球。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Frost then return HuaGuDuo.APL_Frost end

local Engine = HuaGuDuo.Engine
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst = true,             -- 冰冷血脉爆发总开关
    summonWaterElemental = true,   -- 水元素常驻
    useFrostfire = true,           -- 深度冻结(Brain Freeze) 瞬发霜火之箭
}

local HGDParam = { config = config }

-- 技能ID (5.5.4 权威 ID; 与 wowsims/SimC MoP 同名技能交叉核对)
local SpellId = {
    Frostbolt        = 116,    -- 寒冰箭
    FrostfireBolt    = 44614,  -- 霜火之箭 (深度冻结 proc 后瞬发)
    IceLance         = 30455,  -- 冰枪术
    DeepFreeze       = 44572,  -- 深度冻结 (寒冰指下瞬发)
    IcyVeins         = 12472,  -- 冰冷血脉
    FrozenOrb        = 84714,  -- 深冻之球
    SummonWaterEle   = 31687,  -- 召唤水元素
    ColdSnap         = 11958,  -- 急速冷却
    IceBarrier       = 11426,  -- 寒冰护体
    Blizzard         = 10,     -- 暴风雪
    NetherTempest    = 114923, -- 虚空风暴 (90 级天赋, 单体/顺劈)
    LivingBomb       = 44457,  -- 活体炸弹 (90 级天赋, 多目标)
    AlterTime        = 108978, -- 时光倒流
}

local AuraId = {
    FingersOfFrost   = 44544, -- 寒冰指 (玩家 Buff)
    BrainFreeze      = 57761, -- 深度冻结 proc (下一霜火瞬发)
    IcyVeins         = 12472, -- 冰冷血脉
    NetherTempest    = 114923,
    LivingBomb       = 44457,
}

-- 爆发宏: 冰冷血脉 + 种族/饰品/药水动态段(引擎按实际装备生成)
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 冰冷血脉\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("冰冷血脉") },
    { SpellId.IcyVeins,      "spell", "冰冷血脉" },
    { SpellId.FrozenOrb,     "macro", "/cast [@cursor] " .. (GetSpellInfo(SpellId.FrozenOrb) or "深冻之球") },
    { SpellId.DeepFreeze,    "spell", "深度冻结" },
    { SpellId.FrostfireBolt, "spell", "霜火之箭" },
    { SpellId.IceLance,      "spell", "冰枪术" },
    { SpellId.Blizzard,      "macro", "/cast [@cursor] " .. (GetSpellInfo(SpellId.Blizzard) or "暴风雪") },
    { SpellId.NetherTempest, "spell", "虚空风暴" },
    { SpellId.LivingBomb,    "spell", "活体炸弹" },
    { SpellId.SummonWaterEle, "spell", "召唤水元素" },
    { SpellId.ColdSnap,      "spell", "急速冷却" },
    { SpellId.AlterTime,     "spell", "时光倒流" },
    { SpellId.Frostbolt,     "spell", "寒冰箭" },
    { 6603, "macro", "/startattack" },
}

-- ===== 寒冰指 2+1 状态机 =====
-- phase: 0=待触发 1=首读条 2=次读条 3=瞬发窗口
local CHAIN = { phase = 0, lastStacks = 0, lastProcAt = 0, castingFTB = false }

local function resetChain()
    CHAIN.phase = 0
    CHAIN.lastProcAt = 0
end

local function chainUpdate(foStacks)
    local curID = U.castID()
    local castingFTB = (curID == SpellId.Frostbolt)

    -- 寒冰指新触发: 立即进入连锁; 若触发时正在读寒冰箭, 该发计入第一读条
    if foStacks > 0 and CHAIN.phase == 0 then
        CHAIN.phase = castingFTB and 2 or 1
        CHAIN.lastProcAt = GetTime()
    end

    -- 读条开始沿: 第一发 -> 2, 第二发 -> 3(当拍即出瞬发推荐)
    if castingFTB and not CHAIN.castingFTB then
        if CHAIN.phase == 1 then
            CHAIN.phase = 2
        elseif CHAIN.phase == 2 then
            CHAIN.phase = 3
        end
    end
    CHAIN.castingFTB = castingFTB

    -- 寒冰指耗尽且已不在读条: 连锁失效
    if CHAIN.phase > 0 and CHAIN.phase < 3 and foStacks <= 0 and not castingFTB
        and (GetTime() - CHAIN.lastProcAt) > 1.0 then
        resetChain()
    end
end

-- 瞬发落地后: 寒冰指仍在则重新进入下一轮 2+1, 否则结束
local castF = CreateFrame("Frame")
castF:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
castF:SetScript("OnEvent", function(self, event, unit, a2, a3, a4, a5)
    if unit ~= "player" then return end
    local id = a3
    if HuaGuDuo.Expansion and HuaGuDuo.Expansion.ParseSpellcastArgs then
        id = HuaGuDuo.Expansion.ParseSpellcastArgs(unit, a2, a3, a4, a5)
    end
    if type(id) ~= "number" then id = tonumber(id) end
    if not id then return end
    if id == SpellId.DeepFreeze or id == SpellId.FrostfireBolt or id == SpellId.IceLance then
        if CHAIN.phase >= 3 then
            local foStacks = select(2, U.buff(AuraId.FingersOfFrost))
            CHAIN.phase = (foStacks > 0) and 1 or 0
            CHAIN.castingFTB = false
            CHAIN.lastProcAt = GetTime()
        end
    end
end)

-- ===== 辅助 =====
local function burstOK()
    return config.autoBurst and U.ready(SpellId.IcyVeins) and U.buff(AuraId.IcyVeins) <= 0
end

-- 瞬发选择: 深度冻结 > 瞬发霜火之箭 > 冰枪术
local function instantSpell()
    if U.ready(SpellId.DeepFreeze) and U.usable(SpellId.DeepFreeze) then
        return SpellId.DeepFreeze
    end
    if config.useFrostfire and U.buff(AuraId.BrainFreeze) > 0 then
        return SpellId.FrostfireBolt
    end
    return SpellId.IceLance
end

local function APLCallback_Frost()
    if not U.targetValid() then
        resetChain()
        return 6603
    end

    local foRemain, foStacks = U.buff(AuraId.FingersOfFrost)
    local bfRemain = U.buff(AuraId.BrainFreeze)
    local aoe = U.aoe(30)

    chainUpdate(foStacks)

    -- 1) 2+1 连锁优先: 状态机高于一切填充
    if CHAIN.phase == 3 then
        return instantSpell()
    end
    if CHAIN.phase == 1 or CHAIN.phase == 2 then
        return SpellId.Frostbolt
    end

    -- 2) 水元素常驻
    if config.summonWaterElemental and not UnitExists("pet") and U.ready(SpellId.SummonWaterEle) then
        return SpellId.SummonWaterEle
    end

    -- 3) 冰冷血脉: 与深冻之球/寒冰指对齐; CD 好且未激活立即开
    if burstOK() then
        return 9000001
    end

    -- 4) 深度冻结 proc: 瞬发霜火之箭(不浪费)
    if config.useFrostfire and bfRemain > 0 and U.buff(AuraId.BrainFreeze) > 0 then
        return SpellId.FrostfireBolt
    end

    -- 5) 深冻之球: CD 好即放(产寒冰指); 5+ 目标提到最高
    if U.ready(SpellId.FrozenOrb) and U.usable(SpellId.FrozenOrb) then
        if aoe >= 5 or foStacks <= 0 then
            return SpellId.FrozenOrb
        end
    end

    -- 6) 90 级天赋炸弹: 单体虚空风暴(按剩余跳数刷新), 3+ 活体炸弹
    if aoe >= 3 then
        if U.known(SpellId.LivingBomb) and U.dotRefresh(U.debuff(AuraId.LivingBomb), 12, 4, 0.5) then
            return SpellId.LivingBomb
        end
    elseif U.known(SpellId.NetherTempest)
        and U.dotRefresh(U.debuff(AuraId.NetherTempest), 12, 4, 0.5) then
        return SpellId.NetherTempest
    end

    -- 7) 多目标: 3+ 暴风雪(深冻之球 CD 中)
    if aoe >= 3 and U.usable(SpellId.Blizzard) then
        return SpellId.Blizzard
    end

    -- 8) 移动中且无瞬发: 冰枪(可移动施放)过渡
    if U.moving() then
        return SpellId.IceLance
    end

    -- 9) 填充寒冰箭
    return SpellId.Frostbolt
end

HuaGuDuo.APL_Frost = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Frost,
    Name = "冰霜法师",
    config = config,
    Specials = {
        { 9000001, "爆发(冰冷血脉)", "auto" },
    },
    debug = function()
        local foR, foS = U.buff(AuraId.FingersOfFrost)
        local bfR = U.buff(AuraId.BrainFreeze)
        return string.format("寒冰指=%d层(%.1fs) | 霜火proc=%.1fs | 连锁phase=%d | 深结CD=%.1fs | 冰球CD=%.1fs | 血脉CD=%.1fs",
            foS, foR, bfR, CHAIN.phase,
            Engine.getSpellCD(SpellId.DeepFreeze),
            Engine.getSpellCD(SpellId.FrozenOrb),
            Engine.getSpellCD(SpellId.IcyVeins))
    end,
}
HuaGuDuo.APL_Frost.key = "MAGE:FROST"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.MAGE = HuaGuDuo.APLs.MAGE or {}
HuaGuDuo.APLs.MAGE.FROST = HuaGuDuo.APL_Frost
return HuaGuDuo.APL_Frost
