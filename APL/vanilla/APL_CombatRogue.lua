--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
--[[
  战斗贼 Combat APL (经典60 Era 1.15.9 / 循环来源: wowsims/classic 法术ID + NGA经典60标准循环)
  循环来源: research/hekili/era/fallback_wowsims/rogue + _raw/classic-master/sim/rogue/*.go
  核心(纯60特色): 切割常驻 -> 冲动(爆发) -> 剑刃乱舞(AOE/急速窗口) -> 5星刺骨终结 -> 影袭攒点。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Combat then return HuaGuDuo.APL_Combat end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,      -- 冲动/剑刃乱舞爆发总开关
    useBladeFlurry = true, -- 剑刃乱舞(AOE或急速窗口开启)
}

local WAParam = { config = config }

-- 技能ID表 (wowsims/classic era rogue/*.go 的 SpellID, 纯60最高rank)
local SpellId = {
    SinisterStrike = 11294, -- 影袭 (sinister_strike.go:22, 60级rank7)
    SliceAndDice   = 6774,  -- 切割 (slice_and_dice.go:21)
    Eviscerate     = 11300, -- 刺骨 (eviscerate.go:35, 60级非AQ)
    Rupture        = 11275, -- 割裂 (rupture.go:14)
    BladeFlurry    = 13877, -- 剑刃乱舞 (talents.go:306, 战斗天赋)
    AdrenalineRush = 13750, -- 冲动 (talents.go:374, 战斗天赋)
}

local AuraId = {
    SliceAndDice   = 6774,  -- 切割 玩家Buff
    BladeFlurry    = 13877, -- 剑刃乱舞 玩家Buff
    AdrenalineRush = 13750, -- 冲动 玩家Buff
}

-- 爆发宏 (§3 模板): 冲动 + 剑刃乱舞
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 冲动\n/cast 剑刃乱舞\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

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
local function comboPoints()
    if not UnitExists("target") then return 0 end
    --[2026-12-30 APL审计: 香草端连击点挂在目标上, 原读 UnitPower("player",4) 恒为 0
    -- → 切割/5星终结技永不被推荐. 改用 GetComboPoints(新旧签名均试, pcall 兜底).]
    if GetComboPoints then
        local ok, cp = pcall(GetComboPoints, "player", "target")
        if not ok or type(cp) ~= "number" then ok, cp = pcall(GetComboPoints) end
        if ok and type(cp) == "number" then return cp end
    end
    return tonumber(UnitPower("player", 4)) or 0
end
local function aoeCount()
    return tonumber(Engine.getAOECount()) or 0
end

local function APLCallback_Combat()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") then return NextSpellID end

    local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000

    for i = 1, 1 do
        -- 1. 冲动爆发: CD就绪 (AdrenalineRush MajorCooldown, 能量低谷开启)
        if config.autoBurst and Engine.getSpellCD(SpellId.AdrenalineRush) <= win then
            NextSpellID = SpellId.AdrenalineRush
            break
        end

        -- 2. 剑刃乱舞: AOE(>=2目标)或冲动窗口, CD就绪 (BladeFlurry, 2min CD)
        if config.useBladeFlurry and Engine.getSpellCD(SpellId.BladeFlurry) <= win
            and (aoeCount() >= 2 or buffRemain(AuraId.AdrenalineRush) > 0) then
            NextSpellID = SpellId.BladeFlurry
            break
        end

        -- 3. 切割保持: buff<3s 且 CP>=1 (SND续)
        if buffRemain(AuraId.SliceAndDice) < 3 and comboPoints() >= 1 then
            NextSpellID = SpellId.SliceAndDice
            break
        end

        -- 4. 5星刺骨: CP>=5 (终结技)
        if comboPoints() >= 5 then
            NextSpellID = SpellId.Eviscerate
            break
        end

        -- 5. 填充: 影袭攒点
        NextSpellID = SpellId.SinisterStrike
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Combat = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Combat,
    Name = "NGA经典60 战斗标准(冲动+剑刃乱舞)",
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
