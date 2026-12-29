--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.MOP)
--[[
  刺杀贼 Assassination APL (MoP 5.5.4 / 循环来源: 社区熊猫人刺杀 + 社区循环模板)
  循环来源: 5.5.4数据/ROGUE.md §一 + 社区模板/RogueAssassination.lua
  优先级: 宿怨爆发 -> 切割保持 -> 5星割裂 -> 5星毒伤(不clip) -> 锁喉起手 -> 毁伤攒点; AOE刀扇
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Ass then return HuaGuDuo.APL_Ass end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]
local U = HuaGuDuo.APLUtil

local config = {
    autoBurst = true,   -- 宿怨爆发总开关
    useFanOfKnives = true, -- AOE(>=3目标)时刀扇替代毁伤
}

local HGDParam = { config = config }

-- 技能ID表 (全部来自 5.5.4数据/ROGUE.md + hekili mists/RogueAssassination.lua)
local SpellId = {
    Mutilate        = 1329,   -- 毁伤
    Rupture         = 1943,  -- 割裂
    Envenom         = 32645,  -- 毒伤
    SliceAndDice    = 5171,  -- 切割
    Garrote         = 703,   -- 锁喉
    Vendetta        = 79140, -- 宿怨 (社区模板实证)
    FanOfKnives     = 51723, -- 刀扇 (社区模板实证)
    DeadlyPoison    = 2823,  -- 致命毒药
    Dispatch        = 111240,-- 斩击 (35%斩杀手位/盲侧触发)
    ColdBlood       = 14177, -- 冷血 (下一发毒伤必暴)
}

local AuraId = {
    SliceAndDice    = 5171,  -- 切割 玩家Buff
    EnvenomBuff     = 32645, -- 毒伤 玩家Buff(致命毒触发率提高)
    RuptureDot      = 1943,  -- 割裂 目标DoT
    GarroteDot      = 703,   -- 锁喉 目标DoT
    VendettaDebuff  = 79140, -- 宿怨 目标Debuff
    Blindside       = 121153,-- 盲侧 玩家Buff(免费斩击)
    Anticipation    = 115189,-- 预感 玩家Buff(暂存溢出星, 层数)
}

-- [2026-11-03 资源规划] 关键被动/天赋ID
local SEAL_FATE   = 14190   -- 封印命运: 攒星技暴击额外+1星(刺杀被动)
local ANTICIPATE  = 114015  -- 预感(90天赋): 溢出星转为预感层暂存

-- ===== 阈值常量（不开放用户开关） =====
local CP_FINISH_ANTICIPATION = 5   -- 有预感: 打满5星, 溢出星进预感层
local CP_FINISH_PLAIN        = 4   -- 无预感: 4星即终结, 防毁伤+2星溢出
local SND_REFRESH            = 3   -- 切割剩余<3秒补
local ENV_MIN_ENERGY         = 40  -- 毒伤能量门: 低于40不推荐, 先池化回能
local ENERGY_CAP_MARGIN      = 15  -- 能量>=上限-15 视为将溢出, 立即泄
local RUPTURE_BASE_DUR       = 8   -- 割裂1星持续(秒)
local RUPTURE_PER_CP         = 4   -- 每额外1星增加持续(秒)
local GARROTE_DURATION       = 18  -- 锁喉DoT持续(秒)
local GARROTE_TICKS          = 6   -- 锁喉总跳数
local DISPATCH_HP            = 30  -- 斩杀期(<30%)用斩击替代毁伤
local AOE_CLEAVE             = 3   -- 3+ 目标刀扇
local AOE_HEAVY              = 5   -- 5+ 目标持续刀扇

-- 爆发宏 (§3 模板)
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 宿怨\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("宿怨") },
    { SpellId.Vendetta,       "spell", "宿怨" },
    { SpellId.ColdBlood,      "spell", "冷血" },
    { SpellId.SliceAndDice,   "spell", "切割" },
    { SpellId.Rupture,        "spell", "割裂" },
    { SpellId.Envenom,        "spell", "毒伤" },
    { SpellId.Garrote,        "spell", "锁喉" },
    { SpellId.FanOfKnives,   "spell", "刀扇" },
    { SpellId.Mutilate,      "spell", "毁伤" },
    { SpellId.Dispatch,      "spell", "斩击" },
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
    return tonumber(UnitPower("player", 4)) or 0  -- 4 = COMBO_POINTS
end
-- [2026-11-03 资源规划] 能量与预感层数
local function energy()    return tonumber(UnitPower("player", 3)) or 0 end
local function energyMax() return tonumber(UnitPowerMax("player", 3)) or 100 end
local function anticipationStacks()
    local _, n = Engine.getBuff("player", AuraId.Anticipation, "HELPFUL|PLAYER")
    return tonumber(n) or 0
end
local function aoeCount()
    return tonumber(Engine.getAOECount()) or 0
end

local function APLCallback_Ass()
    if not U.targetValid() then return 6603 end

    local cp   = U.cp()
    local aoe  = U.aoe()
    local e    = U.energy()
    local eMax = U.powerMax(3)
    if eMax <= 0 then eMax = 100 end
    local hp   = U.hpPct("target")
    -- [资源规划] 被动/天赋探测 + 瞬时状态
    local hasAnticipation = U.known(ANTICIPATE)   -- 预感: 溢出星暂存
    local blindside       = U.buff(AuraId.Blindside) > 0  -- 盲侧: 免费斩击

    local snd = U.buff(AuraId.SliceAndDice)
    local rup = U.debuff(AuraId.RuptureDot)
    local env = U.buff(AuraId.EnvenomBuff)

    -- [资源规划] 终结线: 有预感5星(溢出进预感层), 无预感4星防溢出
    local finishCP = hasAnticipation and CP_FINISH_ANTICIPATION or CP_FINISH_PLAIN
    -- 能量防溢出余量: 一个GCD约回12-15能, 距上限15以内必须动作
    local eCapping = e >= eMax - ENERGY_CAP_MARGIN

    -- 1) 宿怨爆发: 卡CD (config.autoBurst 控制是否拼进爆发宏)
    if config.autoBurst and U.known(SpellId.Vendetta) and U.ready(SpellId.Vendetta) then
        return SpellId.Vendetta
    end

    -- 2) 切割保持: buff<3s 且 CP>=1
    if snd < SND_REFRESH and cp >= 1 and U.ready(SpellId.SliceAndDice) then
        return SpellId.SliceAndDice
    end

    -- 3) 割裂DoT保持: 持续按星数(8+4/星), 剩余不足一跳才补
    local rupDur = RUPTURE_BASE_DUR + RUPTURE_PER_CP * (math.max(cp, 1) - 1)
    if cp >= finishCP and U.ready(SpellId.Rupture)
        and U.dotRefresh(rup, rupDur, rupDur / 2, 0.3) then
        return SpellId.Rupture
    end
    -- 无预感时4星救急: 剩余不足一跳立即补, 防断档
    if cp >= 4 and not hasAnticipation and U.ready(SpellId.Rupture) then
        local dur4 = RUPTURE_BASE_DUR + RUPTURE_PER_CP * 3
        if U.dotRefresh(rup, dur4, dur4 / 2, 0) then
            return SpellId.Rupture
        end
    end

    -- 4) 冷血配毒伤: 5星且能量够, 让下一发毒伤必暴
    if cp >= finishCP and env < 1.5 and e >= ENV_MIN_ENERGY
        and U.known(SpellId.ColdBlood) and U.ready(SpellId.ColdBlood) then
        return SpellId.ColdBlood
    end

    -- 5) 毒伤终结: 能量门40, 不足则池化等待; 将溢出/割裂快断不等
    if cp >= finishCP and U.ready(SpellId.Envenom) then
        if env < 1.5 then
            if e >= ENV_MIN_ENERGY or eCapping or rup < 3 then
                return SpellId.Envenom
            end
            return 6603   -- 能量<40, 等平砍回能
        elseif eCapping then
            return SpellId.Envenom  -- buff未走完但能量将溢出, 提前毒
        end
        return 6603       -- 星满且buff还长: 不攒星防封印命运暴击溢出
    end

    -- 6) 锁喉起手/补: DoT剩余不足一跳才补(仅可用时, 战斗中通常需潜行)
    if U.known(SpellId.Garrote) and U.ready(SpellId.Garrote)
        and U.dotRefresh(U.debuff(AuraId.GarroteDot), GARROTE_DURATION, GARROTE_TICKS, 0.3) then
        return SpellId.Garrote
    end

    -- 7) 多目标: 3+ 刀扇; 5+ 持续刀扇倾泻
    if aoe >= AOE_CLEAVE and config.useFanOfKnives and U.ready(SpellId.FanOfKnives) then
        return SpellId.FanOfKnives
    end

    -- 8) 攒星: <30%斩杀期/盲侧用斩击, 否则毁伤; 5星绝不攒星
    if cp < finishCP or eCapping then
        if hp < DISPATCH_HP or blindside then
            return SpellId.Dispatch
        end
        return SpellId.Mutilate
    end

    return 6603
end

HuaGuDuo.APL_Ass = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Ass),
    Name = "刺杀潜行者",
    config = config,
    Specials = {
        { 9000001, "爆发(宿怨)", "auto" },
    },
    debug = function()
        return string.format("CP=%d(预感%d) | 能量=%d/%d | 切割=%.1fs | 毒伤buff=%.1fs | 割裂=%.1fs | 宿怨CD=%.1fs | AOE=%d",
            comboPoints(),
            anticipationStacks(),
            energy(), energyMax(),
            buffRemain(AuraId.SliceAndDice),
            buffRemain(AuraId.EnvenomBuff),
            debuffRemain(AuraId.RuptureDot),
            Engine.getSpellCD(SpellId.Vendetta),
            aoeCount())
    end,
}
HuaGuDuo.APL_Ass.key = "ROGUE:ASSASSINATION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.ROGUE = HuaGuDuo.APLs.ROGUE or {}
HuaGuDuo.APLs.ROGUE.ASSASSINATION = HuaGuDuo.APL_Ass
return HuaGuDuo.APL_Ass
