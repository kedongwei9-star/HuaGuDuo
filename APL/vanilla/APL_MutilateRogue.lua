--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
--[[
  刺杀贼 Assassination APL (经典60 Era 1.15.9 / 循环来源: wowsims/classic 法术ID + NGA经典60标准循环)
  循环来源: research/hekili/era/fallback_wowsims/rogue + _raw/classic-master/sim/rogue/*.go
  核心(纯60特色): 切割常驻 -> 冷血(爆发) -> 5星割裂(单目标DoT) -> 5星刺骨终结 -> 影袭攒点;
        纯60无毁伤/毒伤(TBC/SoD符文才有), 攒点技统一为影袭(11294); 终结技刺骨/割裂。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Ass then return HuaGuDuo.APL_Ass end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,   -- 冷血爆发总开关
    useRupture = true,  -- 保持割裂DoT(单目标)
}

local WAParam = { config = config }

-- 技能ID表 (全部来自 wowsims/classic era rogue/*.go 的 SpellID, 纯60最高rank, 剔除符文/TBC技能)
local SpellId = {
    SinisterStrike = 11294, -- 影袭 (sinister_strike.go:22, 60级rank7; 纯60攒点技, 无毁伤)
    SliceAndDice   = 6774,  -- 切割 (slice_and_dice.go:21, 60级)
    Rupture        = 11275, -- 割裂 (rupture.go:14, 60级rank)
    Eviscerate     = 11300, -- 刺骨 (eviscerate.go:35, 60级非AQ rank)
    ColdBlood      = 14177, -- 冷血 (talents.go:100, 刺杀天赋)
}

local AuraId = {
    SliceAndDice = 6774,  -- 切割 玩家Buff
    RuptureDot   = 11275, -- 割裂 目标DoT
    ColdBlood    = 14177, -- 冷血 玩家Buff(下次暴击)
}

-- 爆发宏 (§3 模板): 冷血
local burstDb = HuaGuDuoDB
local BurstMacroBody = "/cqs\n"
if not (burstDb and burstDb.autoBurst == false) then
    BurstMacroBody = BurstMacroBody .. "/cast 冷血\n"
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. "/cqs"

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture("冷血") },
    { SpellId.ColdBlood,     "spell", "冷血" },
    { SpellId.SliceAndDice,  "spell", "切割" },
    { SpellId.Rupture,       "spell", "割裂" },
    { SpellId.Eviscerate,    "spell", "刺骨" },
    { SpellId.SinisterStrike,"spell", "影袭" },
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
    --[2026-12-30 APL审计: 香草端连击点挂在目标上, 原读 UnitPower("player",4)(COMBO_POINTS) 恒为 0
    -- → 切割/5星终结技永不被推荐. 改用 GetComboPoints(新旧签名均试, pcall 兜底).]
    if GetComboPoints then
        local ok, cp = pcall(GetComboPoints, "player", "target")
        if not ok or type(cp) ~= "number" then ok, cp = pcall(GetComboPoints) end
        if ok and type(cp) == "number" then return cp end
    end
    return tonumber(UnitPower("player", 4)) or 0
end

local function APLCallback_Ass()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") then return NextSpellID end

    local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000

    for i = 1, 1 do
        -- 1. 冷血爆发: CD就绪, 即将打终结技时开启 (talents.go: ColdBlood MajorCooldown, 3min)
        if config.autoBurst and Engine.getSpellCD(SpellId.ColdBlood) <= win then
            NextSpellID = SpellId.ColdBlood
            break
        end

        -- 2. 切割保持: buff<3s 且 CP>=1 (SND续)
        if buffRemain(AuraId.SliceAndDice) < 3 and comboPoints() >= 1 then
            NextSpellID = SpellId.SliceAndDice
            break
        end

        -- 3. 割裂保持: 目标无割裂DoT 且 CP>=5 (单目标)
        if config.useRupture and debuffRemain(AuraId.RuptureDot) <= 0 and comboPoints() >= 5 then
            NextSpellID = SpellId.Rupture
            break
        end

        -- 4. 5星刺骨: CP>=5 (终结技)
        if comboPoints() >= 5 then
            NextSpellID = SpellId.Eviscerate
            break
        end

        -- 5. 填充: 影袭攒点 (纯60无毁伤)
        NextSpellID = SpellId.SinisterStrike
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Ass = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Ass,
    Name = "NGA经典60 刺杀标准(影袭攒点)",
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
