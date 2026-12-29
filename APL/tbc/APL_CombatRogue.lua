--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  战斗贼 Combat APL (TBC 2.5.6 / 循环来源: wowsims/tbc fallback)
  循环来源: research/hekili/tbc/fallback_wowsims/rogue/rotation.go + sinister_strike.go/talents.go
  核心(TBC特色): 切割常驻 -> 冲动+剑刃乱舞爆发宏(TTD>15) -> 5星刺骨终结 -> 影袭攒点。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Combat then return HuaGuDuo.APL_Combat end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]

local config = {
    autoBurst = true,     -- 冲动/剑刃乱舞爆发总开关
    useBladeFlurry = true, -- 剑刃乱舞(AOE或急速窗口开启)
}

local WAParam = { config = config }

-- 技能ID表 (全部来自 wowsims/tbc rogue/*.go 的 SpellID)
local SpellId = {
    SinisterStrike = 26862, -- 影袭 (sinister_strike.go:19, 满级rank)
    SliceAndDice   = 6774,  -- 切割 (slice_and_dice.go:10)
    Eviscerate     = 26865, -- 刺骨 (eviscerate.go:21)
    Rupture        = 26867, -- 割裂 (rupture.go:19)
    BladeFlurry    = 13877, -- 剑刃乱舞 (talents.go:316)
    AdrenalineRush = 13750, -- 冲动 (talents.go:427)
}

local AuraId = {
    SliceAndDice   = 6774,  -- 切割 玩家Buff
    BladeFlurry    = 13877, -- 剑刃乱舞 玩家Buff
    AdrenalineRush = 13750, -- 冲动 玩家Buff
}

-- 爆发宏 (§3 模板): 冲动 + 剑刃乱舞
local burstDb = HuaGuDuoDB
local BurstMacroBody = "\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 冲动\n/cast 剑刃乱舞\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. ""

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("冲动") },
    { SpellId.AdrenalineRush, "spell", "冲动" },
    { SpellId.BladeFlurry,    "spell", "剑刃乱舞" },
    { SpellId.SliceAndDice,   "spell", "切割" },
    { SpellId.Eviscerate,     "spell", "刺骨" },
    { SpellId.Rupture,        "spell", "割裂" },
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
    --[2026-11-02 TBC移植: 连击点挂在目标上(GetComboPoints), 不是玩家的 COMBO_POINTS 能量]
    local HE = HuaGuDuo.Expansion
    if HE and HE.GetComboPoints then return tonumber(HE.GetComboPoints()) or 0 end
    if GetComboPoints then return tonumber(GetComboPoints("player", "target")) or 0 end
    return 0
end
local function aoeCount()
    return tonumber(Engine.getAOECount()) or 0
end
local function energy()
    return tonumber(UnitPower("player", 3)) or 0
end

-- 爆发本地节流: TBC 客户端/mock 的 CD 可能读作0 → 无节流会每帧推荐 9000001 洪泛
local lastBurst = -999
local BURST_THROTTLE = 60

local function APLCallback_Combat()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") then return NextSpellID end

    local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
    local en = energy()
    local ttd = tonumber(Engine.getTargetDeadTime()) or 999

    for i = 1, 1 do
        -- 1. 爆发: 剑刃乱舞(+20%攻速)是自身DPS技能, 不再要求AOE>=2;
        --    与冲动合并为爆发宏9000001, 任一CD就绪且TTD>15即开, 本地60s节流
        if config.autoBurst and ttd > 15 and GetTime() - lastBurst >= BURST_THROTTLE then
            local arReady = Engine.getSpellCD(SpellId.AdrenalineRush) <= win
            local bfReady = config.useBladeFlurry and Engine.getSpellCD(SpellId.BladeFlurry) <= win
            local otherReady = Engine.hasAnyBurstReady and Engine.hasAnyBurstReady() or false
            if arReady or bfReady or otherReady then
                lastBurst = GetTime()
                NextSpellID = 9000001
                break
            end
        end

        -- 2. 切割保持: buff<3s 且 CP>=1 (wowsims: SND续)
        if buffRemain(AuraId.SliceAndDice) < 3 and comboPoints() >= 1 and en >= 25 then
            NextSpellID = SpellId.SliceAndDice
            break
        end

        -- 3. 5星切割补覆盖: CP>=5 且剩余<10s, 用5星切割拉长覆盖(置于刺骨之前)
        if comboPoints() >= 5 and buffRemain(AuraId.SliceAndDice) < 10 and en >= 25 then
            NextSpellID = SpellId.SliceAndDice
            break
        end

        -- 4. 5星刺骨: CP>=5 (wowsims: Eviscerate finisher)
        if comboPoints() >= 5 and en >= 35 then
            NextSpellID = SpellId.Eviscerate
            break
        end

        -- 5. 填充: 影袭攒点 (影袭耗能40, 能量不足回平砍)
        if en >= 40 then
            NextSpellID = SpellId.SinisterStrike
        end
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Combat = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Combat),
    Name = "wowsims/tbc 战斗标准",
    config = config,
    Specials = {
        { 9000001, "爆发(冲动/剑刃乱舞)", "auto" },
    },
    debug = function()
        return string.format("CP=%d | 切割=%.1fs | 冲动CD=%.1fs | 剑刃乱舞CD=%.1fs | AOE=%d",
            comboPoints(),
            buffRemain(AuraId.SliceAndDice),
            Engine.getSpellCD(SpellId.AdrenalineRush),
            Engine.getSpellCD(SpellId.BladeFlurry),
            aoeCount())
    end,
}
HuaGuDuo.APL_Combat.key = "ROGUE:COMBAT"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.ROGUE = HuaGuDuo.APLs.ROGUE or {}
HuaGuDuo.APLs.ROGUE.COMBAT = HuaGuDuo.APL_Combat
return HuaGuDuo.APL_Combat
