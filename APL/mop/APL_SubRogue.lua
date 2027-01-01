--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  敏锐贼 Subtlety APL (MoP 5.5.4 / 循环来源: 社区熊猫人敏锐 + 社区循环模板)
  循环来源: 5.5.4数据/ROGUE.md §三 + 社区模板/RogueSubtlety.lua
  优先级: 暗影之舞窗口 -> 暗影之刃爆发 -> 切割保持 -> 出血易伤 -> 5星刺骨 -> 5星割裂 -> 背刺攒点
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Sub then return HuaGuDuo.APL_Sub end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst = true,        -- 暗影之舞/暗影之刃爆发总开关
    useFanOfKnives = true,   -- AOE刀扇
}

local HGDParam = { config = config }

-- 技能ID (5.5.4数据/ROGUE.md §三 + hekili RogueSubtlety.lua)
local SpellId = {
    Backstab       = 53,    -- 背刺
    Ambush         = 8676,  -- 伏击 (影舞/潜行窗口攒星, 一次2星)
    ShadowDance    = 51713, -- 暗影之舞
    ShadowBlades   = 121471,-- 暗影之刃 (社区模板实证)
    Hemorrhage     = 16511, -- 出血
    Shadowstep     = 36554, -- 暗影步
    Eviscerate     = 2098,  -- 刺骨
    Rupture        = 1943,  -- 割裂
    SliceAndDice   = 5171,  -- 切割
    FanOfKnives    = 51723, -- 刀扇
    Garrote        = 703,   -- 锁喉 (潜行/影舞窗口, 补锁喉DoT)
    Premeditation  = 14183, -- 预谋 (潜行起手, +2星)
    Vanish         = 1856,  -- 消失 (重置潜行/找弱点窗口)
    Preparation    = 14185, -- 准备 (重置消失CD)
}

local AuraId = {
    ShadowDance    = 51713, -- 暗影之舞 玩家Buff
    ShadowBlades   = 121471,-- 暗影之刃 玩家Buff
    SliceAndDice   = 5171,  -- 切割 玩家Buff
    Hemorrhage     = 16511, -- 出血 目标Debuff
    RuptureDot     = 1943,  -- 割裂 目标DoT
    GarroteDot     = 703,   -- 锁喉 目标DoT
    FindWeakness   = 91021, -- 找弱点 目标Debuff(破甲窗口)
    Anticipation   = 115189,-- 预感 玩家Buff(暂存溢出星, 层数)
}

-- ===== 阈值常量（不开放用户开关） =====
local CP_FINISH_ANTICIPATION = 5   -- 有预感: 打满5星, 溢出星进预感层
local CP_FINISH_PLAIN        = 4   -- 无预感: 4星即终结, 防伏击2星溢出
local SND_REFRESH            = 3   -- 切割剩余<3秒补
local ENV_MIN_ENERGY         = 40  -- 终结技能量门: 低于40不推荐, 先回能
local ENERGY_CAP_MARGIN      = 15  -- 能量>=上限-15 视为将溢出, 立即泄
local RUPTURE_BASE_DUR       = 8   -- 割裂1星持续(秒)
local RUPTURE_PER_CP         = 4   -- 每额外1星增加持续(秒)
local GARROTE_DURATION       = 18  -- 锁喉DoT持续(秒)
local GARROTE_TICKS          = 6   -- 锁喉总跳数
local HEMO_DURATION          = 60  -- 出血DoT持续(秒)
local HEMO_TICKS             = 30  -- 出血总跳数(每2秒一跳)
local DANCE_MIN_ENERGY       = 70  -- 暗影之舞: 高能量进窗, 窗内伏击不浪费星
local VANISH_MIN_ENERGY      = 60  -- 消失后伏击需要能量
local AOE_CLEAVE             = 3   -- 3+ 目标刀扇
local AOE_HEAVY              = 5   -- 5+ 目标持续刀扇

-- [2026-11-03 资源规划] 预感(90天赋): 溢出星(伏击2星/盗亦有道随机星)转预感层暂存
local ANTICIPATE = 114015

-- 爆发宏 (§3 模板)
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 暗影之舞\n/cast 暗影之刃\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("暗影之舞") },
    { SpellId.ShadowDance,  "spell", "暗影之舞" },
    { SpellId.ShadowBlades, "spell", "暗影之刃" },
    { SpellId.Shadowstep,   "spell", "暗影步" },
    { SpellId.Vanish,       "spell", "消失" },
    { SpellId.Preparation,  "spell", "准备" },
    { SpellId.SliceAndDice, "spell", "切割" },
    { SpellId.Hemorrhage,   "spell", "出血" },
    { SpellId.Eviscerate,   "spell", "刺骨" },
    { SpellId.Rupture,      "spell", "割裂" },
    { SpellId.FanOfKnives,  "spell", "刀扇" },
    { SpellId.Garrote,      "spell", "锁喉" },
    { SpellId.Premeditation, "spell", "预谋" },
    { SpellId.Backstab,     "spell", "背刺" },
    { SpellId.Ambush,       "spell", "伏击" },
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

local function APLCallback_Sub()
    if not U.targetValid() then return 6603 end

    local cp  = U.cp()
    local aoe = U.aoe()
    local e    = U.energy()
    local eMax = U.powerMax(3)
    if eMax <= 0 then eMax = 100 end
    -- [资源规划] 敏锐星来源多且不可控: 伏击一次2星、盗亦有道随机给星、
    -- 暗影之刃期平砍给星 —— 无预感4星即终结防溢出; 有预感打满5星(溢出暂存)
    local hasAnticipation = U.known(ANTICIPATE)
    local finishCP = hasAnticipation and CP_FINISH_ANTICIPATION or CP_FINISH_PLAIN
    local dance = U.buff(AuraId.ShadowDance)
    local stealthed = IsStealthed()
    local fw = U.debuff(AuraId.FindWeakness)   -- 找弱点窗口剩余
    local inCombat = UnitAffectingCombat("player")
    -- 能量防溢出: 高位必须动作
    local eCapping = e >= eMax - ENERGY_CAP_MARGIN

    -- 1) 暗影之舞: 高能量低星且无找弱点窗口时开
    if config.autoBurst and dance <= 0 and cp <= 2 and e >= DANCE_MIN_ENERGY and fw <= 0
        and U.known(SpellId.ShadowDance) and U.ready(SpellId.ShadowDance) then
        return SpellId.ShadowDance
    end

    -- 2) 暗影之刃: 舞内优先; 舞CD>60s不空等
    if config.autoBurst and U.known(SpellId.ShadowBlades) and U.ready(SpellId.ShadowBlades)
        and (dance > 0 or Engine.getSpellCD(SpellId.ShadowDance) > 60) then
        return SpellId.ShadowBlades
    end

    -- 3) 消失: 战斗中无找弱点窗口且舞不可用时, 重新潜行开伏击窗口
    if config.autoBurst and inCombat and not stealthed and dance <= 0 and cp <= 2 and fw <= 0
        and e >= VANISH_MIN_ENERGY and U.known(SpellId.Vanish) and U.ready(SpellId.Vanish) then
        return SpellId.Vanish
    end

    -- 4) 准备重置: 消失CD>20s时重置消失(仅学会且CD就绪)
    if config.autoBurst and inCombat and U.known(SpellId.Preparation) and U.ready(SpellId.Preparation)
        and U.known(SpellId.Vanish) and Engine.getSpellCD(SpellId.Vanish) > 20 then
        return SpellId.Preparation
    end

    -- 5) 切割保持
    if U.buff(AuraId.SliceAndDice) < SND_REFRESH and cp >= 1 and U.ready(SpellId.SliceAndDice) then
        return SpellId.SliceAndDice
    end

    -- 6) 割裂DoT保持: 持续按星数(8+4/星), 剩余不足一跳才补
    local rupDur = RUPTURE_BASE_DUR + RUPTURE_PER_CP * (math.max(cp, 1) - 1)
    if cp >= finishCP and U.ready(SpellId.Rupture)
        and U.dotRefresh(U.debuff(AuraId.RuptureDot), rupDur, rupDur / 2, 0.3) then
        return SpellId.Rupture
    end

    -- 7) 预谋: 潜行/影舞窗口起手, +2星接伏击
    if (stealthed or dance > 0) and cp <= 2
        and U.known(SpellId.Premeditation) and U.ready(SpellId.Premeditation) then
        return SpellId.Premeditation
    end

    -- 8) 刺骨终结: 到星线且能量>=40(不足先等回能, 将溢出不等)
    if cp >= finishCP and (e >= ENV_MIN_ENERGY or eCapping) and U.ready(SpellId.Eviscerate) then
        return SpellId.Eviscerate
    end

    -- 9) 出血debuff保持: 1分钟DoT, 剩余不足一跳才补
    if cp < finishCP and U.known(SpellId.Hemorrhage) and U.ready(SpellId.Hemorrhage)
        and U.dotRefresh(U.debuff(AuraId.Hemorrhage), HEMO_DURATION, HEMO_TICKS, 0.3) then
        return SpellId.Hemorrhage
    end

    -- 10) 多目标: 3+ 刀扇; 5+ 持续刀扇倾泻
    if aoe >= AOE_CLEAVE and config.useFanOfKnives and U.ready(SpellId.FanOfKnives) then
        return SpellId.FanOfKnives
    end

    -- 11) 攒星: 影舞/潜行窗口伏击(2星高效), 缺锁喉先补; 否则背刺
    if dance > 0 or stealthed then
        if U.known(SpellId.Garrote) and U.ready(SpellId.Garrote)
            and U.dotRefresh(U.debuff(AuraId.GarroteDot), GARROTE_DURATION, GARROTE_TICKS, 0.3) then
            return SpellId.Garrote
        end
        return SpellId.Ambush
    end
    return SpellId.Backstab
end

HuaGuDuo.APL_Sub = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Sub),
    Name = "敏锐潜行者",
    config = config,
    Specials = {
        { 9000001, "爆发(暗影之舞/暗影之刃)", "auto" },
    },
    debug = function()
        return string.format("CP=%d | 能量=%d/%d | 舞=%.1fs | 刃=%.1fs | 切割=%.1fs | 出血=%.1fs | 割裂=%.1fs | AOE=%d",
            comboPoints(),
            energy(), energyMax(),
            buffRemain(AuraId.ShadowDance),
            buffRemain(AuraId.ShadowBlades),
            buffRemain(AuraId.SliceAndDice),
            debuffRemain(AuraId.Hemorrhage),
            debuffRemain(AuraId.RuptureDot),
            aoeCount())
    end,
}
HuaGuDuo.APL_Sub.key = "ROGUE:SUBTLETY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.ROGUE = HuaGuDuo.APLs.ROGUE or {}
HuaGuDuo.APLs.ROGUE.SUBTLETY = HuaGuDuo.APL_Sub
return HuaGuDuo.APL_Sub
