--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  戒律牧师 Discipline Priest APL（燃烧的远征周年服 2.5.x）
  参考: wowsims/tbc priest/discipline 治疗优先级；TBC 法术等级表(TalentEmuX bcc.lua)
  核心: 真言术：盾吸收(注意虚弱灵魂debuff) / 恢复hot / 快速治疗填充 / 强效治疗术大治疗 /
        痛苦压制保命 / 心灵专注+强效 / 治疗祷言团补 / 驱散魔法·祛病术。
  说明: TBC 无苦修(Penance)、无神圣庇护、无福音(WotLK 技能已移除)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_DiscPriest then return HuaGuDuo.APL_DiscPriest end

local Engine = HuaGuDuo.Engine
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

local config = {
    autoBurst = true,
    autoCleanse = true,
    autoFortitude = true,
    autoShield = true,
    prayerOfHealing = true,
    shieldPct = 70,
    renewPct = 90,
    flashHealPct = 55,
    greaterHealPct = 35,
    painSuppressionPct = 30,
    prayerCount = 3,
    useBindingHeal = true,
    bindingHealPct = 80,
    useHolyNova = true,
    holyNovaCount = 3,
    holyNovaMana = 40,
}

local HGDParam = { config = config }

local Spell = {
    PowerWordShield = 25218,
    Renew = 25222,
    FlashHeal = 25235,
    GreaterHeal = 25213,
    GreaterHealR2 = 10963,   -- 强效治疗术 rank2(lvl46) 降级用
    GreaterHealR1 = 2060,    -- 强效治疗术 rank1(lvl40) 降级用
    BindingHeal = 32546,     -- 联结治疗(同时治疗目标与自身)
    HolyNova = 25331,        -- 神圣新星 rank7
    PrayerOfHealing = 25308,
    PowerWordFortitude = 25389,
    InnerFocus = 14751,
    PowerInfusion = 10060,
    PainSuppression = 33206,
    DispelMagic = 988,
    AbolishDisease = 528,
}

local SName = {
    PowerWordShield = "真言术：盾",
    Renew = "恢复",
    FlashHeal = "快速治疗",
    GreaterHeal = "强效治疗术",
    GreaterHealR2 = "强效治疗术(等级 2)",
    GreaterHealR1 = "强效治疗术(等级 1)",
    BindingHeal = "联结治疗",
    HolyNova = "神圣新星",
    PrayerOfHealing = "治疗祷言",
    PowerWordFortitude = "真言术：韧",
    InnerFocus = "专注",
    PowerInfusion = "能量灌注",
    PainSuppression = "痛苦压制",
    DispelMagic = "驱散魔法",
    AbolishDisease = "祛病术",
}

local WEAKENED_SOUL = 6788

local ICON_FALLBACK = "Interface\\Icons\\INV_Misc_QuestionMark"
local NL = string.char(92) .. "n"

local idBase = 8380000
local actionIds = {}
local ActionList = {}

local function addUnitMacro(key, unit, spellName, preLine, iconName)
    actionIds[key] = actionIds[key] or {}
    local id = idBase + (#ActionList + 1)
    actionIds[key][unit] = id
    local text
    if preLine then
        text = preLine .. NL .. "/cast [@" .. unit .. ",help,nodead] " .. spellName
    else
        text = "/cast [@" .. unit .. ",help,nodead] " .. spellName
    end
    local icon = GetSpellTexture(spellName)
    if not icon and iconName then icon = GetSpellTexture(iconName) end
    ActionList[#ActionList + 1] = { id, "macro", text, icon or ICON_FALLBACK }
end

local units = { "player", "focus" }
for i = 1, 4 do units[#units + 1] = "party" .. i end
for i = 1, 40 do units[#units + 1] = "raid" .. i end
units[#units + 1] = "targettarget"

for _, u in ipairs(units) do
    addUnitMacro("PowerWordShield", u, SName.PowerWordShield)
    addUnitMacro("Renew", u, SName.Renew)
    addUnitMacro("FlashHeal", u, SName.FlashHeal)
    addUnitMacro("GreaterHeal", u, SName.GreaterHeal)
    addUnitMacro("GreaterHealR2", u, SName.GreaterHealR2, nil, SName.GreaterHeal)
    addUnitMacro("GreaterHealR1", u, SName.GreaterHealR1, nil, SName.GreaterHeal)
    addUnitMacro("BindingHeal", u, SName.BindingHeal)
    addUnitMacro("PainSuppression", u, SName.PainSuppression)
    addUnitMacro("IFGreaterHeal", u, SName.GreaterHeal, "/cast " .. SName.InnerFocus)
    addUnitMacro("DispelMagic", u, SName.DispelMagic)
    addUnitMacro("AbolishDisease", u, SName.AbolishDisease)
end

local function addSelfMacro(key, spellName)
    actionIds[key] = actionIds[key] or {}
    local id = idBase + (#ActionList + 1)
    actionIds[key].self = id
    ActionList[#ActionList + 1] = { id, "macro", "/cast " .. spellName, GetSpellTexture(spellName) or ICON_FALLBACK }
end

addSelfMacro("PrayerOfHealing", SName.PrayerOfHealing)
addSelfMacro("Fortitude", SName.PowerWordFortitude)
addSelfMacro("HolyNova", SName.HolyNova)

local BurstBody = "" .. NL
if not (HuaGuDuoDB and HuaGuDuoDB.autoBurst == false) then
    BurstBody = BurstBody .. "/cast " .. SName.PowerInfusion .. NL
end
BurstBody = BurstBody .. Engine.getBurstDynamicPart() .. ""

local BurstRowID = 9000001
ActionList[#ActionList + 1] = { BurstRowID, "macro", BurstBody, GetSpellTexture(SName.PowerInfusion) or ICON_FALLBACK }
ActionList[#ActionList + 1] = { 6603, "macro", "/startattack" }

-- ===== 辅助 =====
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
-- 任一 rank 学会且可用即可(避免只学会降级 rank 时高 rank 门控把治疗分支整段卡死)
local function readyAny(ids)
    for i = 1, #ids do
        local id = ids[i]
        if Engine.isSpellKnown(id) and Engine.isUsable(id) and cd(id) <= winSec() then return true end
    end
    return false
end
local function manaPct()
    return tonumber(Engine.manaPct(0)) or 100
end
-- 强效治疗术可用的 rank 清单(满级 rank 可能尚未学会, 不能只用它做门控)
local GreaterHealRanks = { Spell.GreaterHeal, Spell.GreaterHealR2, Spell.GreaterHealR1 }
-- 本地节流: 痛苦压制 120s / 神圣新星 2s(避免 mock 环境 CD 读取失败时洪泛)
local lastPainSuppression = 0
local lastHolyNova = 0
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
local function inRange(unit)
    if UnitIsUnit(unit, "player") then return true end
    if UnitInRange then return UnitInRange(unit) and true or false end
    return true
end
local function beingHealed(unit)
    if not (Engine.isTargetBeingHealed and UnitGUID) then return false end
    return Engine.isTargetBeingHealed(UnitGUID(unit))
end
local function groupUnits()
    local t = { "player" }
    if IsInRaid and IsInRaid() then
        local n = (GetNumRaidMembers and GetNumRaidMembers()) or 0
        for i = 1, n do t[#t + 1] = "raid" .. i end
    elseif IsInGroup and IsInGroup() then
        local n = (GetNumPartyMembers and GetNumPartyMembers()) or 0
        for i = 1, n do t[#t + 1] = "party" .. i end
    end
    if UnitExists("targettarget") and UnitIsFriend("player", "targettarget") then
        t[#t + 1] = "targettarget"
    end
    return t
end
local function scan()
    local lowUnit, lowPct, injured = nil, 101, 0
    for _, u in ipairs(groupUnits()) do
        if UnitExists(u) and inRange(u) and not beingHealed(u) then
            local p = hpPct(u)
            if p < 100 then injured = injured + 1 end
            if p < lowPct then lowUnit, lowPct = u, p end
        end
    end
    return lowUnit, lowPct, injured
end
local function hasAura(unit, id)
    return (Engine.getBuff(unit, id) or 0) > 0
end
local function weakenedSoul(unit)
    return (Engine.getDebuff(unit, WEAKENED_SOUL) or 0) > 0
end
local function inPartyOnly()
    return not (IsInRaid and IsInRaid())
end
-- 坦克判定: 当前目标的目标是友方(即我们正被该单位坦克/或它就是坦克)
local function isTankUnit(unit)
    return unit == "targettarget" and UnitExists(unit) and UnitIsFriend("player", unit)
end
-- 强效治疗术降级: 蓝<35% 用 r2, 蓝<25% 用 r1; 仅该 rank 已学才用
local function pickGreaterHeal(unit, mana)
    if mana < 25 then
        if Engine.isSpellKnown(Spell.GreaterHealR1) and actionIds.GreaterHealR1 and actionIds.GreaterHealR1[unit] then
            return actionIds.GreaterHealR1[unit]
        end
        if Engine.isSpellKnown(Spell.GreaterHealR2) and actionIds.GreaterHealR2 and actionIds.GreaterHealR2[unit] then
            return actionIds.GreaterHealR2[unit]
        end
    elseif mana < 35 then
        if Engine.isSpellKnown(Spell.GreaterHealR2) and actionIds.GreaterHealR2 and actionIds.GreaterHealR2[unit] then
            return actionIds.GreaterHealR2[unit]
        end
    end
    return actionIds.GreaterHeal[unit]
end
local function findDispel(typeName)
    if not (config.autoCleanse and Engine.hasDispellableDebuff) then return nil end
    for _, u in ipairs(groupUnits()) do
        if UnitExists(u) and inRange(u) and Engine.hasDispellableDebuff(u, { typeName }) then
            return u
        end
    end
    return nil
end

local function pickHeal(lowUnit, lowPct, injured)
    if not lowUnit or lowPct >= 100 then return nil end
    local mana = manaPct()
    -- 1) 真言术：盾（无虚弱灵魂时）
    if config.autoShield and lowPct < config.shieldPct and ready(Spell.PowerWordShield)
        and not weakenedSoul(lowUnit) and actionIds.PowerWordShield[lowUnit] then
        return actionIds.PowerWordShield[lowUnit]
    end
    -- 3) 恢复 hot
    if lowPct < config.renewPct and ready(Spell.Renew)
        and not hasAura(lowUnit, Spell.Renew) and actionIds.Renew[lowUnit] then
        return actionIds.Renew[lowUnit]
    end
    -- 3.5) 联结治疗：自身与目标都受伤时一次治两个, 效率最高
    if config.useBindingHeal and lowPct < config.bindingHealPct and hpPct("player") < config.bindingHealPct
        and ready(Spell.BindingHeal) and actionIds.BindingHeal[lowUnit] then
        return actionIds.BindingHeal[lowUnit]
    end
    -- 4) 心灵专注 + 强效治疗术（省蓝且必暴）
    if lowPct < config.greaterHealPct and readyAny(GreaterHealRanks)
        and ready(Spell.InnerFocus) and actionIds.IFGreaterHeal[lowUnit] then
        return actionIds.IFGreaterHeal[lowUnit]
    end
    -- 5) 快速治疗
    if lowPct < config.flashHealPct and ready(Spell.FlashHeal)
        and actionIds.FlashHeal[lowUnit] then
        return actionIds.FlashHeal[lowUnit]
    end
    -- 6) 强效治疗术（无心灵专注时）: 蓝<35% 降 r2, 蓝<25% 降 r1
    if lowPct < config.greaterHealPct and readyAny(GreaterHealRanks)
        and pickGreaterHeal(lowUnit, mana) then
        return pickGreaterHeal(lowUnit, mana)
    end
    -- 7) 治疗祷言（仅小队；团队中只补本小队）
    if config.prayerOfHealing and injured >= config.prayerCount and lowPct < 75
        and inPartyOnly() and ready(Spell.PrayerOfHealing) then
        return actionIds.PrayerOfHealing.self
    end
    return nil
end

local function APLCallback_DiscPriest()
    if select(2, UnitClass("player")) ~= "PRIEST" then return 6603 end

    -- 痛苦压制: 仅坦克(目标的目标为友方)血量<30% 时保命, 本地 120s 节流
    local tankPct = hpPct("targettarget")
    if isTankUnit("targettarget") and tankPct < (tonumber(config.painSuppressionPct) or 30)
        and ready(Spell.PainSuppression) and (GetTime() - lastPainSuppression) >= 120
        and actionIds.PainSuppression["targettarget"] then
        lastPainSuppression = GetTime()
        return actionIds.PainSuppression["targettarget"]
    end

    local lowUnit, lowPct, injured = scan()

    local heal = pickHeal(lowUnit, lowPct, injured)
    if heal then return heal end

    -- 神圣新星：3人以上受伤且蓝>40% 时群体小治疗(自身为圆心), 本地 2s 节流
    local now = GetTime()
    if config.useHolyNova and injured >= config.holyNovaCount and manaPct() > config.holyNovaMana
        and ready(Spell.HolyNova) and (now - lastHolyNova) >= 2 then
        lastHolyNova = now
        return actionIds.HolyNova.self
    end

    -- 驱散魔法 / 祛病术
    local magicUnit = findDispel("Magic")
    if magicUnit and ready(Spell.DispelMagic) and actionIds.DispelMagic[magicUnit] then
        return actionIds.DispelMagic[magicUnit]
    end
    local diseaseUnit = findDispel("Disease")
    if diseaseUnit and ready(Spell.AbolishDisease) and actionIds.AbolishDisease[diseaseUnit] then
        return actionIds.AbolishDisease[diseaseUnit]
    end

    -- 真言术：韧维持
    if config.autoFortitude and (Engine.getBuff("player", Spell.PowerWordFortitude) or 0) <= 0
        and ready(Spell.PowerWordFortitude) then
        return actionIds.Fortitude.self
    end

    -- 爆发: 能量灌注（给自身加速治疗）
    if config.autoBurst and injured >= 2 and lowPct < 60 and ready(Spell.PowerInfusion) then
        return BurstRowID
    end

    return 6603
end

HuaGuDuo.APL_DiscPriest = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_DiscPriest,
    Name = "戒律牧(TBC 盾/恢复/快疗/强效/痛苦压制)",
    config = config,
    Specials = {
        { BurstRowID, "爆发(能量灌注)", "auto" },
    },
    debug = function()
        local u, p, n = scan()
        return string.format("最低单位=%s 血量=%.0f%% 受伤人数=%d 法力=%.0f%%",
            tostring(u), p, n, Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_DiscPriest.key = "PRIEST:DISCIPLINE"

HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PRIEST = HuaGuDuo.APLs.PRIEST or {}
HuaGuDuo.APLs.PRIEST.DISCIPLINE = HuaGuDuo.APL_DiscPriest
return HuaGuDuo.APL_DiscPriest
