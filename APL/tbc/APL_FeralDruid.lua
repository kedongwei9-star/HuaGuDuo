--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  野性德(猫/熊) Feral Druid APL (TBC 2.5.x / 循环来源: wowsims/tbc + Hekili-TBC)
  形态自动判定: 熊形态(5487)/巨熊形态(9634) → 熊坦循环; 否则 → 猫(豹)输出循环。
  猫循环(TBC特色): 裂伤(debuff)卡补 -> 斜掠DoT保持 -> 5星割裂 / 凶猛撕咬 ->
        撕碎填充(背后); 猛虎之怒(9846) 能量>=80 且无buff时开(TBC 有, 回复60能量);
        无野蛮咆哮(WLK才有)。
  熊循环(TBC特色): 裂伤(熊)卡CD -> 割伤叠5层/续2s -> 横扫多目标 -> 重殴泄怒;
        挑战咆哮(仇恨不足)、挫志咆哮/精灵之火(野性) debuff维持、狂暴回复/树皮术自保。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_Feral then return HuaGuDuo.APL_Feral end

local Engine = HuaGuDuo.Engine
local rangeGuard = (HuaGuDuo.APLUtil and HuaGuDuo.APLUtil.rangeGuard) or function(f) return f end
--[2026-12-30 射程门: 目标超距时不推荐按不出来的技能(降级 6603), 见 APL/HGD_APLUtil.lua rangeGuard]

local config = {
    autoBurst = true,          -- 爆发总开关 (猫/熊均无专属爆发, 仅挂饰品/种族动态部分)
    useRip = true,             -- 5星割裂终结技
    useBite = true,            -- 割裂活跃时5星凶猛撕咬
}

local WAParam = { config = config }

-- 技能ID表 (全部来自 wowsims/tbc druid/*.go + 本机 bcc 法术等级表校验)
local SpellId = {
    CatForm       = 768,     -- 猎豹形态
    BearForm      = 5487,    -- 熊形态
    DireBearForm  = 9634,    -- 巨熊形态
    Mangle        = 33983,   -- 裂伤(豹) 最高rank
    MangleBear    = 33987,   -- 裂伤(熊) 最高rank
    Shred         = 27002,   -- 撕碎 (shred.go:20, 背后)
    Rake          = 27003,   -- 斜掠 (rake.go:12)
    Rip           = 27008,   -- 割裂 (rip.go:13)
    FerociousBite = 24248,   -- 凶猛撕咬 (ferocious_bite.go:12)
    Swipe         = 26997,   -- 横扫 (豹/熊同ID, swipe.go)
    FaerieFire    = 27011,   -- 精灵之火(野性) 最高rank, 0蓝6sCD (双形态可用)
    TigersFury    = 9846,    -- 猛虎之怒 rank4 (TBC 存在, 回复60能量)
    ChallengingRoar = 5209,  -- 挑战咆哮(群体嘲讽)
    Lacerate      = 33745,   -- 割伤(流血DoT, 可叠5层)
    Maul          = 26996,   -- 重殴(APL 旧称"槌击")
    DemoralizingRoar = 26998, -- 挫志咆哮
    FrenziedRegen = 26999,   -- 狂暴回复(怒气转血)
    Barkskin      = 22812,   -- 树皮术
}

local AuraId = {
    RipDot        = 27008,   -- 割裂 目标DoT
    RakeDot       = 27003,   -- 斜掠 目标DoT
    Lacerate      = 33745,   -- 割伤 目标DoT(第二返回值为层数)
    TigersFury    = 9846,    -- 猛虎之怒 玩家buff
    -- 裂伤debuff: 任一rank(豹/熊)都提供"流血伤害+30%", 逐rank全列避免队友低级rank漏判
    MangleDebuff  = { 33876, 33982, 33983, 33878, 33986, 33987 },
    -- 挫志咆哮debuff各rank
    DemoralizingRoar = { 99, 1735, 9490, 9747, 9898, 26998 },
    Clearcasting  = 16870,   -- 清晰预兆(Omen of Clarity) 玩家buff (talents.go:276)
}

-- 爆发宏 (§3 模板): TBC 猫/熊均无专属爆发技能(猛虎之怒属常规循环), 仅动态部分(饰品/种族)
local burstDb = HuaGuDuoDB
local BurstMacroBody = "\n"
if not (burstDb and burstDb.autoBurst == false) then
    -- 留空: 猫/熊循环内无"爆发技", 只保留饰品/药水/种族动态段
end
BurstMacroBody = BurstMacroBody .. HuaGuDuo.Engine.getBurstDynamicPart() .. ""

local ActionList = {
    { 9000001, "macro", BurstMacroBody, GetSpellTexture(SpellId.Mangle) },
    { SpellId.CatForm,       "spell", "猎豹形态" },
    { SpellId.BearForm,      "spell", "熊形态" },
    { SpellId.FaerieFire,   "spell", "精灵之火（野性）" },
    { SpellId.Mangle,        "spell", "裂伤（豹）" },
    { SpellId.Rake,          "spell", "斜掠" },
    { SpellId.Rip,           "spell", "割裂" },
    { SpellId.FerociousBite, "spell", "凶猛撕咬" },
    { SpellId.Shred,         "spell", "撕碎" },
    { SpellId.Swipe,         "spell", "横扫" },
    { SpellId.TigersFury,    "spell", "猛虎之怒" },
    -- 熊坦循环
    { SpellId.ChallengingRoar,   "spell", "挑战咆哮" },
    { SpellId.MangleBear,        "spell", "裂伤（熊）" },
    { SpellId.Lacerate,          "spell", "割伤" },
    { SpellId.Maul,              "spell", "重殴" },
    { SpellId.DemoralizingRoar,  "spell", "挫志咆哮" },
    { SpellId.FrenziedRegen,     "spell", "狂暴回复" },
    { SpellId.Barkskin,          "spell", "树皮术" },
    { 6603, "macro", "/startattack" },
}

-- ===== 辅助 =====
local function debuffRemain(id)
    if type(id) == "table" then
        local best = 0
        for i = 1, #id do
            -- 注意: Engine.getDebuff 返回 (剩余, 层数), 必须先落地变量再 tonumber, 否则第二返回值会被当成进制参数
            local r = tonumber((Engine.getDebuff("target", id[i], "HARMFUL|PLAYER"))) or 0
            if r > best then best = r end
        end
        return best
    end
    local r = Engine.getDebuff("target", id, "HARMFUL|PLAYER")
    return tonumber(r) or 0
end
local function buffRemain(id)
    local r = Engine.getBuff("player", id, "HELPFUL|PLAYER")
    return tonumber(r) or 0
end
local function comboPoints()
    --[2026-11-02 TBC移植: 连击点挂在目标上(GetComboPoints), 不是玩家的 COMBO_POINTS 能量]
    local HE = HuaGuDuo.Expansion
    if HE and HE.GetComboPoints then return tonumber(HE.GetComboPoints()) or 0 end
    if GetComboPoints then return tonumber(GetComboPoints("player", "target")) or 0 end
    return 0
end
local function energy()
    return tonumber(UnitPower("player", 3)) or 0
end
local function rageValue()
    return tonumber(UnitPower("player", 1)) or 0
end
local function hpPct(unit)
    if not UnitExists(unit) then return 100 end
    if UnitIsDead and UnitIsDead(unit) then return 100 end
    local max = UnitHealthMax(unit)
    if not max or max <= 0 then return 100 end
    local p = UnitHealth(unit) / max * 100
    if p < 0 then return 0 end
    if p > 100 then return 100 end
    return p
end
local function cd(id)
    return Engine.getSpellCD(id) or 0
end
local function winSec()
    return Engine.getSpellQueueWindow and Engine.getSpellQueueWindow()
        or ((tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000)
end
local function ready(id)
    return Engine.isSpellKnown(id) and Engine.isUsable(id) and cd(id) <= winSec()
end
-- 离线/模拟台 UnitThreatSituation 可能不存在或返回 nil → 必须 nil 判断后再比较
local function threatSituation()
    if not UnitThreatSituation then return nil end
    local ok, v = pcall(UnitThreatSituation, "player", "target")
    if not ok then return nil end
    return tonumber(v)
end
-- 目标debuff: 返回 (剩余秒, 层数)
local function debuffState(id)
    local r, n = Engine.getDebuff("target", id, "HARMFUL|PLAYER")
    return tonumber(r) or 0, tonumber(n) or 0
end
-- 本地节流: 树皮术 60s
local lastBarkskin = 0

-- ===== 猫(豹)循环 =====
local function pickCat(cp, en)
    -- 0. 非猫形态: 切回猫 (wowsims: !InForm(Cat) -> CatForm)
    -- 猎豹形态 buff 以此 shapeshift 法术ID 挂在自己身上(768), 不依赖 UnitBuff 全局
    if buffRemain(SpellId.CatForm) <= 0 then return SpellId.CatForm end

    -- 1. 精灵之火(野性): 目标无(护甲debuff), 任一rank都算
    if debuffRemain({ 16857, 17390, 17391, 17392, 27011 }) <= 0 then return SpellId.FaerieFire end

    -- 2. 猛虎之怒: 能量>=80 且身上无该buff(TBC 真实技能, 不是 Cata 专属)
    if en >= 80 and buffRemain(AuraId.TigersFury) <= 0 and ready(SpellId.TigersFury) then
        return SpellId.TigersFury
    end

    -- 3. 割裂: 5星且剩余<=2s(含无DoT) 才刷新
    if config.useRip and cp >= 5 and debuffRemain(AuraId.RipDot) <= 2 and en >= 30 then
        return SpellId.Rip
    end

    -- 4. 凶猛撕咬: 5星且割裂剩余>2s 时倾泻星星 (wowsims: biteBeforeRip)
    if config.useBite and cp >= 5 and debuffRemain(AuraId.RipDot) > 2 and en >= 35 then
        return SpellId.FerociousBite
    end

    -- 5. 裂伤: debuff断则补 (wowsims: mangleNow = !mangleDebuff)
    if debuffRemain(AuraId.MangleDebuff) <= 0 and en >= 35 then return SpellId.Mangle end

    -- 6. 斜掠: DoT断则补 (wowsims: rakeTrick/rakeDebuff)
    if debuffRemain(AuraId.RakeDot) <= 0 and en >= 35 then return SpellId.Rake end

    -- 7. 填充: 撕碎 (背后, 42能量; 清晰预兆免费时优先)
    if buffRemain(AuraId.Clearcasting) > 0 or en >= 42 then return SpellId.Shred end

    -- 8. 兜底: 平砍等能量
    return 6603
end

-- ===== 熊坦循环 =====
local function pickBear()
    local rg = rageValue()
    local hp = hpPct("player")
    local now = GetTime()

    -- 自保1: 树皮术(HP<50%, 本地 60s 节流)
    if hp < 50 and (now - lastBarkskin) >= 60 and ready(SpellId.Barkskin) then
        lastBarkskin = now
        return SpellId.Barkskin
    end
    -- 自保2: 狂暴回复(HP<40%, 需10怒气)
    if hp < 40 and rg >= 10 and ready(SpellId.FrenziedRegen) then
        return SpellId.FrenziedRegen
    end
    -- 1. 精灵之火(野性): 目标无护甲debuff则补(双形态共用)
    if debuffRemain({ 16857, 17390, 17391, 17392, 27011 }) <= 0 then return SpellId.FaerieFire end
    -- 2. 挑战咆哮: 仇恨不足(非坦克状态, 离线台可能为 nil → 跳过)时群体嘲讽
    local ts = threatSituation()
    if ts and ts < 2 and ready(SpellId.ChallengingRoar) then return SpellId.ChallengingRoar end
    -- 3. 裂伤(熊): CD就绪优先
    if rg >= 20 and ready(SpellId.MangleBear) then return SpellId.MangleBear end
    -- 4. 割伤: 层数<5 或 剩余<=2s 时刷新
    local lacRemain, lacStacks = debuffState(AuraId.Lacerate)
    if rg >= 15 and (lacStacks < 5 or lacRemain <= 2) then return SpellId.Lacerate end
    -- 5. 横扫: 多目标
    local aoe = (Engine.getAOECount and Engine.getAOECount()) or 1
    if aoe >= 2 and rg >= 20 and ready(SpellId.Swipe) then return SpellId.Swipe end
    -- 6. 挫志咆哮: 目标无该debuff
    if rg >= 10 and debuffRemain(AuraId.DemoralizingRoar) <= 0 and ready(SpellId.DemoralizingRoar) then
        return SpellId.DemoralizingRoar
    end
    -- 7. 重殴(槌击): 怒气充裕时作为泄怒仇恨
    if rg >= 50 then return SpellId.Maul end

    -- 8. 怒气不足: 平砍
    return 6603
end

local function APLCallback_Feral()
    if not UnitExists("target") or UnitIsDead("target") then return 6603 end

    -- 形态自动判定: 熊/巨熊形态 → 熊坦; 其余 → 猫输出(内部会自动切猫)
    local isBear = buffRemain(SpellId.BearForm) > 0 or buffRemain(SpellId.DireBearForm) > 0
    if isBear then return pickBear() end
    return pickCat(comboPoints(), energy())
end

HuaGuDuo.APL_Feral = {
    enabled = true,
    ActionList = ActionList,
    Callback = rangeGuard(APLCallback_Feral),
    Name = "wowsims/tbc 野性(猫/熊坦)标准",
    config = config,
    Specials = {
        { 9000001, "爆发(饰品/种族动态)", "auto" },
    },
    debug = function()
        return string.format("割裂DoT=%.1fs | 斜掠DoT=%.1fs | 裂伤debuff=%.1fs | 连击点=%d | 能量=%d | 清晰预兆=%.0fs",
            debuffRemain(AuraId.RipDot),
            debuffRemain(AuraId.RakeDot),
            debuffRemain(AuraId.MangleDebuff),
            comboPoints(),
            energy(),
            buffRemain(AuraId.Clearcasting))
    end,
}
HuaGuDuo.APL_Feral.key = "DRUID:FERAL"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.FERAL = HuaGuDuo.APL_Feral
return HuaGuDuo.APL_Feral
