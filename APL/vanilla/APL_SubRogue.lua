--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.VANILLA)
--[[
  敏锐贼 Subtlety APL (经典60 Era 1.15.9 / 循环来源: wowsims/classic 法术ID + NGA经典60标准循环)
  循环来源: research/hekili/era/fallback_wowsims/rogue + _raw/classic-master/sim/rogue/*.go
  核心(纯60特色): 背刺(匕首)攒点 -> 切割常驻 -> 5星割裂(单目标)/刺骨终结 -> 预谋起手(2星) -> 冷血爆发;
        纯60无出血(SoD符文17348 / TBC正规16511均非纯60)、无暗影之舞/宿怨; 攒点技为背刺。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Sub then return HuaGuDuo.APL_Sub end

local Engine = HuaGuDuo.Engine

local config = {
    autoBurst = true,        -- 冷血爆发总开关
    useRupture = true,       -- 保持割裂DoT(单目标)
    usePremeditation = true,  -- 预谋起手(脱战/隐身时2星)
    useBackstab = true,      -- 背刺攒点(匕首专精; 非匕首武器可由调用方关闭)
}

local WAParam = { config = config }

-- 技能ID表 (wowsims/classic era rogue/*.go 的 SpellID; 预谋经warcrafttavern证实Classic存在)
local SpellId = {
    Backstab       = 11281, -- 背刺 (backstab.go:21, 60级非AQ rank; 纯60敏锐匕首攒点)
    SinisterStrike = 11294, -- 影袭 (sinister_strike.go:22, 非匕首时回退攒点)
    SliceAndDice   = 6774,  -- 切割 (slice_and_dice.go:21)
    Eviscerate     = 11300, -- 刺骨 (eviscerate.go:35, 60级非AQ)
    Rupture        = 11275, -- 割裂 (rupture.go:14)
    ColdBlood      = 14177, -- 冷血 (talents.go:100)
    Premeditation  = 14183, -- 预谋 (premeditation.go:17, Classic存在天赋, 起手2星)
}

local AuraId = {
    SliceAndDice = 6774,  -- 切割 玩家Buff
    RuptureDot   = 11275, -- 割裂 目标DoT
    ColdBlood    = 14177, -- 冷血 玩家Buff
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
    { SpellId.Premeditation,   "spell", "预谋" },
    { SpellId.ColdBlood,       "spell", "冷血" },
    { SpellId.SliceAndDice,    "spell", "切割" },
    { SpellId.Rupture,         "spell", "割裂" },
    { SpellId.Eviscerate,      "spell", "刺骨" },
    { SpellId.Backstab,        "spell", "背刺" },
    { SpellId.SinisterStrike,  "spell", "影袭" },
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
    --[2026-12-30 APL审计: 香草端连击点挂在目标上, 原读 UnitPower("player",4) 恒为 0
    -- → 切割/5星终结技永不被推荐. 改用 GetComboPoints(新旧签名均试, pcall 兜底).]
    if GetComboPoints then
        local ok, cp = pcall(GetComboPoints, "player", "target")
        if not ok or type(cp) ~= "number" then ok, cp = pcall(GetComboPoints) end
        if ok and type(cp) == "number" then return cp end
    end
    return tonumber(UnitPower("player", 4)) or 0
end

local function APLCallback_Sub()
    local NextSpellID = 6603

    if not UnitExists("target") or UnitIsDead("target") then return NextSpellID end

    local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000

    for i = 1, 1 do
        -- 1. 预谋起手: 脱战且无连击点时 (需隐身, 仅开怪用; 战斗中不可用)
        if config.usePremeditation and Engine.getSpellCD(SpellId.Premeditation) <= win
            and not UnitAffectingCombat("player") and comboPoints() == 0 then
            NextSpellID = SpellId.Premeditation
            break
        end

        -- 2. 冷血爆发: CD就绪 (敏锐无冲动/剑刃乱舞, 以冷血为暴击爆发)
        if config.autoBurst and Engine.getSpellCD(SpellId.ColdBlood) <= win then
            NextSpellID = SpellId.ColdBlood
            break
        end

        -- 3. 切割保持: buff<3s 且 CP>=1
        if buffRemain(AuraId.SliceAndDice) < 3 and comboPoints() >= 1 then
            NextSpellID = SpellId.SliceAndDice
            break
        end

        -- 4. 割裂保持: 目标无割裂DoT 且 CP>=5 (单目标)
        if config.useRupture and debuffRemain(AuraId.RuptureDot) <= 0 and comboPoints() >= 5 then
            NextSpellID = SpellId.Rupture
            break
        end

        -- 5. 5星刺骨: CP>=5
        if comboPoints() >= 5 then
            NextSpellID = SpellId.Eviscerate
            break
        end

        -- 6. 填充: 背刺攒点(匕首) / 影袭回退
        if config.useBackstab then
            NextSpellID = SpellId.Backstab
        else
            NextSpellID = SpellId.SinisterStrike
        end
        break
    end

    return NextSpellID
end

HuaGuDuo.APL_Sub = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_Sub,
    Name = "NGA经典60 敏锐背刺标准",
    config = config,
    Specials = {
        { 9000001, "爆发(冷血)", "auto" },
    },
    debug = function()
        return string.format("CP=%d | 切割=%.1fs | 割裂DoT=%.1fs | 冷血CD=%.1fs | 预谋CD=%.1fs",
            comboPoints(),
            buffRemain(AuraId.SliceAndDice),
            debuffRemain(AuraId.RuptureDot),
            Engine.getSpellCD(SpellId.ColdBlood),
            Engine.getSpellCD(SpellId.Premeditation))
    end,
}
HuaGuDuo.APL_Sub.key = "ROGUE:SUBTLETY"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.ROGUE = HuaGuDuo.APLs.ROGUE or {}
HuaGuDuo.APLs.ROGUE.SUBTLETY = HuaGuDuo.APL_Sub
return HuaGuDuo.APL_Sub
