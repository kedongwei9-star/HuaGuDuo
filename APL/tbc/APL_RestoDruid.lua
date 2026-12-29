--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TBC)
--[[
  恢复德鲁伊 Restoration Druid APL（燃烧的远征周年服 2.5.x）
  参考: wowsims/tbc druid/restoration 治疗优先级；TBC 法术等级表(TalentEmuX bcc.lua)
  核心: 生命绽放3层维持坦克 / 回春术持续 / 愈合 / 迅捷治愈救急 / 治疗之触主治疗 /
        自然迅捷+治疗之触保命 / 宁静团补 / 激活回蓝 / 解除诅咒·驱毒术。
  说明: TBC 无野性成长、无滋养、无生命之种主动(WotLK 技能已移除)；迅捷治愈需目标身上有回春/愈合。
]]

HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_RestoDruid then return HuaGuDuo.APL_RestoDruid end

local Engine = HuaGuDuo.Engine
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end

local config = {
    autoBurst = true,
    autoCleanse = true,
    autoMarkOfWild = true,
    autoInnervate = true,
    lifebloomStacks = 3,
    rejuvenationPct = 90,
    regrowthPct = 65,
    swiftmendPct = 45,
    healingTouchPct = 50,
    nsPct = 20,
    tranquilityPct = 50,
    tranquilityCount = 6,
    innervateManaPct = 25,
}

local HGDParam = { config = config }

local Spell = {
    HealingTouch = 26979,
    Rejuvenation = 26982,
    Regrowth = 26980,
    Lifebloom = 33763,
    Swiftmend = 18562,
    NaturesSwiftness = 17116,
    Tranquility = 26983,
    Innervate = 29166,
    RemoveCurse = 2782,
    AbolishPoison = 2893,
    MarkOfTheWild = 26990,
}

local SName = {
    HealingTouch = "治疗之触",
    Rejuvenation = "回春术",
    Regrowth = "愈合",
    Lifebloom = "生命绽放",
    Swiftmend = "迅捷治愈",
    NaturesSwiftness = "自然迅捷",
    Tranquility = "宁静",
    Innervate = "激活",
    RemoveCurse = "解除诅咒",
    AbolishPoison = "驱毒术",
    MarkOfTheWild = "野性印记",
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
    addUnitMacro("HealingTouch", u, SName.HealingTouch)
    addUnitMacro("Rejuvenation", u, SName.Rejuvenation)
    addUnitMacro("Regrowth", u, SName.Regrowth)
    addUnitMacro("Lifebloom", u, SName.Lifebloom)
    addUnitMacro("Swiftmend", u, SName.Swiftmend)
    addUnitMacro("NSHealingTouch", u, SName.HealingTouch, "/cast " .. SName.NaturesSwiftness)
    addUnitMacro("RemoveCurse", u, SName.RemoveCurse)
    addUnitMacro("AbolishPoison", u, SName.AbolishPoison)
end

local function addSelfMacro(key, spellName)
    actionIds[key] = actionIds[key] or {}
    local id = idBase + (#ActionList + 1)
    actionIds[key].self = id
    ActionList[#ActionList + 1] = { id, "macro", "/cast " .. spellName, GetSpellTexture(spellName) or ICON_FALLBACK }
end

addSelfMacro("Tranquility", SName.Tranquility)
addSelfMacro("Innervate", SName.Innervate)
addSelfMacro("MarkOfTheWild", SName.MarkOfTheWild)

-- 爆发宏: TBC 恢复德无爆发技, 仅保留饰品/药水动态段(激活已由低蓝逻辑单独处理, 不放这里避免重复)
local BurstBody = "" .. NL
BurstBody = BurstBody .. Engine.getBurstDynamicPart() .. ""
local BurstHasDynamic = (Engine.getBurstDynamicPart() or "") ~= ""

local BurstRowID = 9000001
ActionList[#ActionList + 1] = { BurstRowID, "macro", BurstBody, GetSpellTexture(SName.Innervate) or ICON_FALLBACK }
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
-- 生命绽放状态: 返回 (剩余秒, 层数); 无buff返回 0,0
local function lifebloomState(unit)
    local remain, count = Engine.getBuff(unit, Spell.Lifebloom)
    remain = tonumber(remain) or 0
    count = tonumber(count) or 0
    if remain <= 0 then return 0, 0 end
    if count <= 0 then count = 1 end
    return remain, count
end
local function hasAura(unit, id)
    return (Engine.getBuff(unit, id) or 0) > 0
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
    -- 保命: 自然迅捷 + 治疗之触
    if lowPct < config.nsPct and ready(Spell.NaturesSwiftness)
        and actionIds.NSHealingTouch[lowUnit] then
        return actionIds.NSHealingTouch[lowUnit]
    end
    -- 迅捷治愈: 需目标身上有回春或愈合
    if lowPct < config.swiftmendPct and ready(Spell.Swiftmend)
        and (hasAura(lowUnit, Spell.Rejuvenation) or hasAura(lowUnit, Spell.Regrowth))
        and actionIds.Swiftmend[lowUnit] then
        return actionIds.Swiftmend[lowUnit]
    end
    -- 生命绽放: 坦克维持 — 层数不足 或 已3层且<=2s(到期前刷新, 让花开时给坦克回一口)
    local tank = tankUnit()
    local lbRemain, lbStacks = lifebloomState(tank)
    if lowPct < 85 and ready(Spell.Lifebloom)
        and (lbStacks < config.lifebloomStacks
            or (lbStacks >= config.lifebloomStacks and lbRemain <= 2))
        and actionIds.Lifebloom[tank] then
        return actionIds.Lifebloom[tank]
    end
    -- 回春术: 低血量单位常驻
    if lowPct < config.rejuvenationPct and ready(Spell.Rejuvenation)
        and not hasAura(lowUnit, Spell.Rejuvenation)
        and actionIds.Rejuvenation[lowUnit] then
        return actionIds.Rejuvenation[lowUnit]
    end
    -- 愈合: 中低血量补hot(顺带护甲增益)
    if lowPct < config.regrowthPct and ready(Spell.Regrowth)
        and not hasAura(lowUnit, Spell.Regrowth)
        and actionIds.Regrowth[lowUnit] then
        return actionIds.Regrowth[lowUnit]
    end
    -- 治疗之触: 大治疗
    if lowPct < config.healingTouchPct and ready(Spell.HealingTouch)
        and actionIds.HealingTouch[lowUnit] then
        return actionIds.HealingTouch[lowUnit]
    end
    -- 宁静: 团补
    if injured >= config.tranquilityCount and lowPct < config.tranquilityPct
        and ready(Spell.Tranquility) and not (Engine.isMoving and Engine.isMoving()) then
        return actionIds.Tranquility.self
    end
    return nil
end

local function APLCallback_RestoDruid()
    if select(2, UnitClass("player")) ~= "DRUID" then return 6603 end

    local lowUnit, lowPct, injured = scan()

    local heal = pickHeal(lowUnit, lowPct, injured)
    if heal then return heal end

    -- 驱散：诅咒优先，其次毒
    local curseUnit = findDispel("Curse")
    if curseUnit and ready(Spell.RemoveCurse) and actionIds.RemoveCurse[curseUnit] then
        return actionIds.RemoveCurse[curseUnit]
    end
    local poisonUnit = findDispel("Poison")
    if poisonUnit and ready(Spell.AbolishPoison) and actionIds.AbolishPoison[poisonUnit] then
        return actionIds.AbolishPoison[poisonUnit]
    end

    -- 激活：自身回蓝
    local mana = Engine.manaPct(0) or 100
    if config.autoInnervate and mana < config.innervateManaPct and ready(Spell.Innervate) then
        return actionIds.Innervate.self
    end

    -- 野性印记维持
    if config.autoMarkOfWild and (Engine.getBuff("player", Spell.MarkOfTheWild) or 0) <= 0
        and ready(Spell.MarkOfTheWild) then
        return actionIds.MarkOfTheWild.self
    end

    -- 爆发(饰品/药水动态段): 有动态段且就绪、多人受伤时才触发(激活不再放进爆发宏)
    if config.autoBurst and BurstHasDynamic and injured >= 2
        and Engine.hasAnyBurstReady and Engine.hasAnyBurstReady() then
        return BurstRowID
    end

    return 6603
end

HuaGuDuo.APL_RestoDruid = {
    enabled = true,
    ActionList = ActionList,
    Callback = APLCallback_RestoDruid,
    Name = "恢复德(TBC 生命绽放/回春/迅捷治愈)",
    config = config,
    Specials = {
        { BurstRowID, "爆发(饰品/药水)", "auto" },
    },
    debug = function()
        local u, p, n = scan()
        return string.format("最低单位=%s 血量=%.0f%% 受伤人数=%d 坦克绽放=%d层 法力=%.0f%%",
            tostring(u), p, n, select(2, lifebloomState(tankUnit())), Engine.manaPct(0) or 0)
    end,
}
HuaGuDuo.APL_RestoDruid.key = "DRUID:RESTORATION"

HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.RESTORATION = HuaGuDuo.APL_RestoDruid
return HuaGuDuo.APL_RestoDruid
