--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  刺杀贼 Assassination APL (TBC 2.5.6 / 循环来源: wowsims/tbc fallback)
  循环来源: research/hekili/tbc/fallback_wowsims/rogue/rotation.go + mutilate.go/talents.go
  核心(TBC特色): 切割常驻 -> 割裂常驻 -> 冷血(爆发) -> 5星刺骨/割裂终结 -> 毁伤攒点;
        TBC无毒伤(Envenom为WLK), 终结技用刺骨/割裂; 刺杀树无剑刃乱舞(以wowsims preset为准)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Ass then return HuaGuDuo.APL_Ass end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]

local config = {
    autoBurst = true,   -- 冷血爆发总开关
    useRupture = true,  -- 保持割裂DoT(单目标)
}

local WAParam = { config = config }

-- 技能ID表 (全部来自 wowsims/tbc rogue/*.go 的 SpellID)
local SpellId = {
    Mutilate     = 34413, -- 毁伤 (mutilate.go:74, 施放ActionID; MH/OH命中为34419/34418)
    SliceAndDice = 6774,  -- 切割 (slice_and_dice.go:10)
    Rupture      = 26867, -- 割裂 (rupture.go:19)
    Eviscerate   = 26865, -- 刺骨 (eviscerate.go:21)
    ColdBlood    = 14177, -- 冷血 (talents.go:138)
}

local AuraId = {
    SliceAndDice = 6774,  -- 切割 玩家Buff
    RuptureDot   = 26867, -- 割裂 目标DoT
    ColdBlood    = 14177, -- 冷血 玩家Buff(下次暴击)
}

-- 爆发宏 (§3 模板): 冷血
local burstDb = HuaGuDuoDB
local BurstMacroBody = "\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 冷血\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. ""

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("冷血") },
    { SpellId.ColdBlood,     "spell", "冷血" },
    { SpellId.SliceAndDice,  "spell", "切割" },
    { SpellId.Rupture,       "spell", "割裂" },
    { SpellId.Eviscerate,    "spell", "刺骨" },
    { SpellId.Mutilate,      "spell", "毁伤" },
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
    --[2026-11-02 TBC移植: 连击点挂在目标上(GetComboPoints), 不是玩家的 COMBO_POINTS 能量]
    local HE = HuaGuDuo.Expansion
    if HE and HE.GetComboPoints then return tonumber(HE.GetComboPoints()) or 0 end
    if GetComboPoints then return tonumber(GetComboPoints("player", "target")) or 0 end
    return 0
end

local function energy()
    return tonumber(UnitPower("player", 3)) or 0
end

-- 冷血本地节流: 冷血是无GCD的自身buff, CD读不到(0)时每帧开无害, 但加节流避免重复推荐
local lastColdBlood = -999
local COLD_BLOOD_THROTTLE = 5

local function APLCallback_Ass()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") then return NextSpellID end

    local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
    local en = energy()

    for i = 1, 1 do
        -- 1. 冷血: CP>=5(配合刺骨终结)才开, 本地5s节流
        if config.autoBurst and comboPoints() >= 5
            and Engine.getSpellCD(SpellId.ColdBlood) <= win
            and GetTime() - lastColdBlood >= COLD_BLOOD_THROTTLE then
            lastColdBlood = GetTime()
            NextSpellID = SpellId.ColdBlood
            break
        end

        -- 2. 切割保持: buff<3s 且 CP>=1 (wowsims: SND续)
        if buffRemain(AuraId.SliceAndDice) < 3 and comboPoints() >= 1 and en >= 25 then
            NextSpellID = SpellId.SliceAndDice
            break
        end

        -- 3. 割裂保持/刷新: 无DoT(<=0) 或 剩余<=2s, CP>=5 且能量>=25 (单目标)
        if config.useRupture and comboPoints() >= 5 and en >= 25
            and debuffRemain(AuraId.RuptureDot) <= 2 then
            NextSpellID = SpellId.Rupture
            break
        end

        -- 4. 5星刺骨: CP>=5 (wowsims: tryUseDamageFinisher -> Eviscerate)
        if comboPoints() >= 5 and en >= 35 then
            NextSpellID = SpellId.Eviscerate
            break
        end

        -- 5. 填充: 毁伤攒点 (能量不足时回平砍等能量, 避免推荐不可施放技能)
        if en >= 60 then
            NextSpellID = SpellId.Mutilate
        end
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Ass = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Ass),
    Name = "wowsims/tbc 刺杀标准",
    config = config,
    Specials = {
        { 9000001, "爆发(冷血)", "auto" },
    },
    debug = function()
        return string.format("CP=%d | 切割=%.1fs | 割裂DoT=%.1fs | 冷血CD=%.1fs | 冷血Buff=%.1fs",
            comboPoints(),
            buffRemain(AuraId.SliceAndDice),
            debuffRemain(AuraId.RuptureDot),
            Engine.getSpellCD(SpellId.ColdBlood),
            buffRemain(AuraId.ColdBlood))
    end,
}
HuaGuDuo.APL_Ass.key = "ROGUE:ASSASSINATION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.ROGUE = HuaGuDuo.APLs.ROGUE or {}
HuaGuDuo.APLs.ROGUE.ASSASSINATION = HuaGuDuo.APL_Ass
return HuaGuDuo.APL_Ass
