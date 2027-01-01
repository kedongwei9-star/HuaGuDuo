--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  恢复萨满 Restoration Shaman APL（燃烧的远征周年服 2.5.x）
  参考: wowsims/tbc shaman/restoration 治疗优先级；TBC 法术等级表(TalentEmuX bcc.lua)
  核心: 治疗波主治疗 / 次级治疗波快速 / 治疗链群体 / 大地之盾常驻坦克 /
        自然迅捷+治疗波保命 / 法力之潮图腾回蓝 / 治疗之泉图腾 / 消毒术·祛病术驱散。
  说明: TBC 无激流(Riptide)、无净化灵魂(Cleanse Spirit)、无治疗之潮图腾(WotLK 技能已移除)。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_RestoShaman then return HuaGuDuo.APL_RestoShaman end

local Engine = HuaGuDuo.Engine
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

local config = {
    autoBurst = true,
    autoCleanse = true,
    autoEarthShield = true,
    autoManaTide = true,
    autoHealingStream = true,
    chainHeal = true,
    healingWavePct = 55,
    lesserWavePct = 80,
    chainHealPct = 75,
    nsPct = 25,               -- 自然迅捷+治疗波: 目标低于该血量
    manaTidePct = 40,         -- 法力之潮: 自身法力低于该值
}

local HGDParam = { config = config }

local Spell = {
    HealingWave = 25396,
    HealingWaveR8 = 10396,     -- 治疗波 r8(降级, lvl56)
    LesserHealingWave = 25420,
    LesserHealingWaveR6 = 10468, -- 次级治疗波 r6(降级, lvl60)
    ChainHeal = 25423,
    EarthShield = 32594,
    HealingStreamTotem = 25567,
    ManaTideTotem = 16190,
    NaturesSwiftness = 16188,
    CurePoison = 526,
    CureDisease = 2870,
    WaterShield = 33736,
}

local SName = {
    HealingWave = "治疗波",
    HealingWaveR8 = "治疗波(等级 8)",
    LesserHealingWave = "次级治疗波",
    LesserHealingWaveR6 = "次级治疗波(等级 6)",
    ChainHeal = "治疗链",
    EarthShield = "大地之盾",
    HealingStreamTotem = "治疗之泉图腾",
    ManaTideTotem = "法力之潮图腾",
    NaturesSwiftness = "自然迅捷",
    CurePoison = "消毒术",
    CureDisease = "祛病术",
    WaterShield = "水之护盾",
}

local ICON_FALLBACK = "Interface\\Icons\\INV_Misc_QuestionMark"
local NL = string.char(92) .. "n"

local idBase = 8380000
local actionIds = {}
local ActionList = {}

local function addUnitMacro(key, unit, spellName, preLine)
    actionIds[key] = actionIds[key] or {}
    local id = idBase + (#ActionList + 1)
    actionIds[key][unit] = id
    local text
    if preLine then
        text = preLine .. NL .. "/cast [@" .. unit .. ",help,nodead] " .. spellName
    else
        text = "/cast [@" .. unit .. ",help,nodead] " .. spellName
    end
    ActionList[#ActionList + 1] = { id, "macro", text, GetSpellTexture(spellName) or ICON_FALLBACK }
end

local units = { "player", "focus" }
for i = 1, 4 do units[#units + 1] = "party" .. i end
for i = 1, 40 do units[#units + 1] = "raid" .. i end
units[#units + 1] = "targettarget"

for _, u in ipairs(units) do
    addUnitMacro("HealingWave", u, SName.HealingWave)
    addUnitMacro("HealingWaveR8", u, SName.HealingWaveR8)
    addUnitMacro("LesserHealingWave", u, SName.LesserHealingWave)
    addUnitMacro("LesserHealingWaveR6", u, SName.LesserHealingWaveR6)
    addUnitMacro("ChainHeal", u, SName.ChainHeal)
    addUnitMacro("EarthShield", u, SName.EarthShield)
    addUnitMacro("NSHealingWave", u, SName.HealingWave, "/cast " .. SName.NaturesSwiftness)
    addUnitMacro("CurePoison", u, SName.CurePoison)
    addUnitMacro("CureDisease", u, SName.CureDisease)
end

local function addSelfMacro(key, spellName)
    actionIds[key] = actionIds[key] or {}
    local id = idBase + (#ActionList + 1)
    actionIds[key].self = id
    ActionList[#ActionList + 1] = { id, "macro", "/cast " .. spellName, GetSpellTexture(spellName) or ICON_FALLBACK }
end

addSelfMacro("HealingStreamTotem", SName.HealingStreamTotem)
addSelfMacro("ManaTideTotem", SName.ManaTideTotem)
addSelfMacro("WaterShield", SName.WaterShield)

local BurstBody = "" .. NL
BurstBody = BurstBody .. Engine.getBurstDynamicPart() .. ""

local BurstRowID = 9000001
ActionList[#ActionList + 1] = { BurstRowID, "macro", BurstBody, GetSpellTexture(SName.HealingStreamTotem) or ICON_FALLBACK }
ActionList[#ActionList + 1] = { 6603, "macro", "/startattack", GetSpellTexture("攻击") or ICON_FALLBACK }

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
local function tankUnit()
    if UnitExists("targettarget") and UnitIsFriend("player", "targettarget") then return "targettarget" end
    if UnitExists("focus") and UnitIsFriend("player", "focus") then return "focus" end
    return "player"
end
local function hasEarthShield(unit)
    return (Engine.getBuff(unit, Spell.EarthShield) or 0) > 0
end
local function waterTotemActive()
    if not GetTotemInfo then return true end
    local ok, have = pcall(GetTotemInfo, 3)
    return ok and have and true or false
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
    local mana = Engine.manaPct(0) or 100
    -- 保命: 自然迅捷 + 治疗波（一条宏两行，瞬发大治疗）
    if lowPct < config.nsPct and ready(Spell.NaturesSwiftness)
        and actionIds.NSHealingWave[lowUnit] then
        return actionIds.NSHealingWave[lowUnit]
    end
    -- 群体: 治疗链（自动跳转，锚点选最低单位；2人受伤且血量低也铺链）
    if config.chainHeal and (injured >= 3 or (injured >= 2 and lowPct < 55))
        and lowPct < config.chainHealPct
        and ready(Spell.ChainHeal) and actionIds.ChainHeal[lowUnit] then
        return actionIds.ChainHeal[lowUnit]
    end
    if lowPct < config.healingWavePct and ready(Spell.HealingWave) then
        if mana < 25 and Engine.isSpellKnown(Spell.HealingWaveR8) and actionIds.HealingWaveR8[lowUnit] then
            return actionIds.HealingWaveR8[lowUnit]
        end
        if actionIds.HealingWave[lowUnit] then return actionIds.HealingWave[lowUnit] end
    end
    if lowPct < config.lesserWavePct and ready(Spell.LesserHealingWave) then
        if mana < 20 and Engine.isSpellKnown(Spell.LesserHealingWaveR6) and actionIds.LesserHealingWaveR6[lowUnit] then
            return actionIds.LesserHealingWaveR6[lowUnit]
        end
        if actionIds.LesserHealingWave[lowUnit] then return actionIds.LesserHealingWave[lowUnit] end
    end
    return nil
end

local function APLCallback_RestoShaman()
    if select(2, UnitClass("player")) ~= "SHAMAN" then return 0 end

    local lowUnit, lowPct, injured = scan()

    -- 1) 治疗分级
    local heal = pickHeal(lowUnit, lowPct, injured)
    if heal then return heal end

    -- 2) 大地之盾常驻坦克
    if config.autoEarthShield and ready(Spell.EarthShield) then
        local tank = tankUnit()
        if actionIds.EarthShield[tank] and not hasEarthShield(tank) then
            return actionIds.EarthShield[tank]
        end
    end

    -- 3) 驱散（毒/病）
    local poisonUnit = findDispel("Poison")
    if poisonUnit and ready(Spell.CurePoison) and actionIds.CurePoison[poisonUnit] then
        return actionIds.CurePoison[poisonUnit]
    end
    local diseaseUnit = findDispel("Disease")
    if diseaseUnit and ready(Spell.CureDisease) and actionIds.CureDisease[diseaseUnit] then
        return actionIds.CureDisease[diseaseUnit]
    end

    -- 4) 回蓝/图腾
    local mana = Engine.manaPct(0) or 100
    if (Engine.getBuff("player", Spell.WaterShield) or 0) <= 0 and ready(Spell.WaterShield) then
        return actionIds.WaterShield.self
    end
    if config.autoManaTide and mana < config.manaTidePct and ready(Spell.ManaTideTotem) then
        return actionIds.ManaTideTotem.self
    end
    if config.autoHealingStream and not waterTotemActive() and ready(Spell.HealingStreamTotem) then
        return actionIds.HealingStreamTotem.self
    end

    -- 5) 爆发：饰品/药水（治疗压力窗口）
    if config.autoBurst and lowPct < 40 and injured >= 2
        and (Engine.hasAnyBurstReady and Engine.hasAnyBurstReady()) then
        return BurstRowID
    end

    return 6603
end

HuaGuDuo.APL_RestoShaman = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_RestoShaman,
    Name = "恢复萨(TBC 治疗波/治疗链/大地之盾)",
    config = config,
    Specials = {
        { BurstRowID, "爆发(饰品/药水)", "auto" },
    },
    debug = function()
        local u, p, n = scan()
        return string.format("最低单位=%s 血量=%.0f%% 受伤人数=%d 大地之盾=%s 法力=%.0f%%",
            tostring(u), p, n, tostring(hasEarthShield(tankUnit())), Engine.manaPct(0) or 0)
    end,
}

HuaGuDuo.APL_RestoShaman.key = "SHAMAN:RESTORATION"
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.RESTORATION = HuaGuDuo.APL_RestoShaman
return HuaGuDuo.APL_RestoShaman
