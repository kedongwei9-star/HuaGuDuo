--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  战斗贼 Combat APL (MoP 5.5.4 / 循环来源: 社区熊猫人战斗 + 社区循环模板)
  循环来源: 5.5.4数据/ROGUE.md §二 + 社区模板/RogueCombat.lua
  优先级: 切割保持 -> 揭露打击易伤 -> 5星刺骨 -> 杀戮盛宴 -> 冲动 -> 剑刃乱舞AOE -> 影袭攒点
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Combat then return HuaGuDuo.APL_Combat end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst = true,        -- 冲动/杀戮盛宴爆发总开关
    useBladeFlurryAoE = true, -- AOE开剑刃乱舞
    useFanOfKnives = true,
}

local HGDParam = { config = config }

-- 技能ID (5.5.4数据/ROGUE.md §二 + hekili RogueCombat.lua)
local SpellId = {
    SinisterStrike   = 1752,  -- 影袭
    Eviscerate       = 2098,   -- 刺骨
    SliceAndDice     = 5171,  -- 切割
    RevealingStrike  = 84617, -- 揭露打击
    KillingSpree     = 51690, -- 杀戮盛宴
    AdrenalineRush   = 13750, -- 冲动
    BladeFlurry      = 13877, -- 剑刃乱舞
    FanOfKnives      = 51723, -- 刀扇
    Rupture          = 1943,  -- 割裂
}

local AuraId = {
    SliceAndDice     = 5171,  -- 切割 玩家Buff
    AdrenalineRush   = 13750, -- 冲动 玩家Buff
    BladeFlurry      = 13877, -- 剑刃乱舞 玩家Buff
    RevealingStrike  = 84617, -- 揭露打击 目标Debuff
}

-- ===== 阈值常量（不开放用户开关） =====
local SND_REFRESH          = 3   -- 切割剩余<3秒补
local REVEAL_REFRESH       = 3   -- 揭露打击debuff剩余<3秒补
local ENERGY_CAP_MARGIN    = 15  -- 能量>=上限-15 视为将溢出, 立即泄
local EVISCERATE_CP        = 5   -- 刺骨终结线
local BLADE_FLURRY_TARGETS = 2   -- 2+ 目标开剑刃乱舞
local AOE_CLEAVE           = 3   -- 3+ 目标刀扇
local AOE_HEAVY            = 5   -- 5+ 目标持续刀扇
local AR_OPEN_MAX_ENERGY   = 80  -- 冲动: 低于80能开, 避免开启瞬间溢出
local KS_OPEN_MAX_ENERGY   = 50  -- 杀戮盛宴: 先泄能到<=50再引导

-- 爆发宏 (§3 模板)
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 冲动\n/cast 杀戮盛宴\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("冲动") },
    { SpellId.AdrenalineRush, "spell", "冲动" },
    { SpellId.KillingSpree,    "spell", "杀戮盛宴" },
    { SpellId.BladeFlurry,    "spell", "剑刃乱舞" },
    { SpellId.SliceAndDice,    "spell", "切割" },
    { SpellId.RevealingStrike, "spell", "揭露打击" },
    { SpellId.Eviscerate,      "spell", "刺骨" },
    { SpellId.FanOfKnives,    "spell", "刀扇" },
    { SpellId.SinisterStrike, "spell", "影袭" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function buffRemain(id)
    local r = Engine.getBuff("player", id, "HELPFUL|PLAYER")
    return tonumber(r) or 0
end
local function debuffRemain(id)
    local r = Engine.getDebuff("target", id, "HARMFUL|PLAYER")
    return tonumber(r) or 0
end
local function comboPoints()
    if not UnitExists("target") then return 0 end
    return tonumber(UnitPower("player", 4)) or 0
end
-- [2026-11-03 资源规划] 能量
local function energy()    return tonumber(UnitPower("player", 3)) or 0 end
local function energyMax() return tonumber(UnitPowerMax("player", 3)) or 100 end
local function aoeCount()
    return tonumber(Engine.getAOECount()) or 0
end

local function APLCallback_Combat()
    if not U.targetValid() then return 6603 end

    local cp  = U.cp()
    local aoe = U.aoe()
    local e    = U.energy()
    local eMax = U.powerMax(3)
    if eMax <= 0 then eMax = 100 end
    -- 战斗贼无暴击给星被动, 影袭/揭露固定+1星: 终结线恒为5星
    local ar    = U.buff(AuraId.AdrenalineRush)   -- 冲动buff(回能翻倍)
    -- 能量防溢出余量: 冲动期回能翻倍, 高位必须动作
    local eCapping = e >= eMax - ENERGY_CAP_MARGIN

    -- 1) 切割保持: buff<3s 且 CP>=1
    if U.buff(AuraId.SliceAndDice) < SND_REFRESH and cp >= 1 and U.ready(SpellId.SliceAndDice) then
        return SpellId.SliceAndDice
    end

    -- 2) 冲动爆发: 低能量时开, 避免开启瞬间能量溢出
    if config.autoBurst and ar <= 0 and e < AR_OPEN_MAX_ENERGY
        and U.known(SpellId.AdrenalineRush) and U.ready(SpellId.AdrenalineRush) then
        return SpellId.AdrenalineRush
    end

    -- 3) 杀戮盛宴: 3.5s引导期回能, 先泄能(<=50)再开; 不覆盖冲动
    if config.autoBurst and ar <= 0 and e <= KS_OPEN_MAX_ENERGY
        and U.known(SpellId.KillingSpree) and U.ready(SpellId.KillingSpree) then
        return SpellId.KillingSpree
    end

    -- 4) 剑刃乱舞: 2+目标开启并保持
    if config.useBladeFlurryAoE and aoe >= BLADE_FLURRY_TARGETS
        and U.buff(AuraId.BladeFlurry) <= 0
        and U.known(SpellId.BladeFlurry) and U.ready(SpellId.BladeFlurry) then
        return SpellId.BladeFlurry
    end

    -- 5) 揭露打击debuff保持: 剩余<3s 且 CP<5 (5星先终结再补)
    if U.debuff(AuraId.RevealingStrike) < REVEAL_REFRESH and cp < EVISCERATE_CP
        and U.known(SpellId.RevealingStrike) and U.ready(SpellId.RevealingStrike) then
        return SpellId.RevealingStrike
    end

    -- 6) 刺骨: 5星终结, 不拖延(终结技刷冲动/杀戮CD)
    if cp >= EVISCERATE_CP and U.ready(SpellId.Eviscerate) then
        return SpellId.Eviscerate
    end
    -- 能量>=上限-15 且已4星: 提前刺骨防能量溢出
    if eCapping and cp >= 4 and U.ready(SpellId.Eviscerate) then
        return SpellId.Eviscerate
    end

    -- 7) 多目标: 3+ 刀扇; 5+ 持续刀扇倾泻
    if aoe >= AOE_CLEAVE and config.useFanOfKnives and U.ready(SpellId.FanOfKnives) then
        return SpellId.FanOfKnives
    end

    -- 8) 单体/2目标填充: 影袭(能量将满也必须打, 防溢出)
    return SpellId.SinisterStrike
end

HuaGuDuo.APL_Combat = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Combat),
    Name = "战斗潜行者",
    config = config,
    Specials = {
        { 9000001, "爆发(冲动/杀戮盛宴)", "auto" },
    },
    debug = function()
        return string.format("CP=%d | 能量=%d/%d | 切割=%.1fs | 揭露=%.1fs | 冲动CD=%.1fs | 杀戮CD=%.1fs | AOE=%d",
            comboPoints(),
            energy(), energyMax(),
            buffRemain(AuraId.SliceAndDice),
            debuffRemain(AuraId.RevealingStrike),
            Engine.getSpellCD(SpellId.AdrenalineRush),
            Engine.getSpellCD(SpellId.KillingSpree),
            aoeCount())
    end,
}
HuaGuDuo.APL_Combat.key = "ROGUE:COMBAT"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.ROGUE = HuaGuDuo.APLs.ROGUE or {}
HuaGuDuo.APLs.ROGUE.COMBAT = HuaGuDuo.APL_Combat
return HuaGuDuo.APL_Combat
