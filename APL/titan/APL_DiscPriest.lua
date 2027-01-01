--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_DiscPriest then return HuaGuDuo.APL_DiscPriest end
local Engine = HuaGuDuo.Engine
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end
local config = { }
local hgd_env = { config = config }
local HGDParam = hgd_env

local function getAdaptiveAOEThreshold(base)
    local haste = Engine.getHastePercent() or 0
    local gearScore = Engine.getGearScore() or 0
    local reduction = haste / 100 * 0.2
    if gearScore > 250 then reduction = reduction + 0.1 end
    return math.max(2, math.floor(base * (1 - reduction)))
end

local function getAdaptiveManaThreshold(base)
    local gearScore = Engine.getGearScore() or 0
    if gearScore > 250 then return base - 10 end
    if gearScore > 225 then return base - 5 end
    return base
end

local S = {
PWS = 48066,
PENANCE = 53007,
FLASH = 48071,
GREATER = 48063,
POM = 48113,
--[2026-11-04 清单对齐: 补充治疗祷言(WotLK满级48072), 小队群抬缺失修复]
PRAYER = 48072,
GUARD = 33206,
DISPEL = 527,
SHADOWFIEND = 34433,
INNERFOCUS = 14751,
INNERFIRE = 48168,
BARRIER = 62618,
FEARWARD = 6346,
}

local SKey = {
PWS = "PWS",
PENANCE = "PENANCE",
FLASH = "FLASH",
GREATER = "GREATER",
POM = "POM",
PRAYER = "PRAYER",
GUARD = "GUARD",
DISPEL = "DISPEL",
SHADOWFIEND = "SHADOWFIEND",
INNERFOCUS = "INNERFOCUS",
INNERFIRE = "INNERFIRE",
BARRIER = "BARRIER",
FEARWARD = "FEARWARD",
}

local C = {
penanceHealthPercent = 50,
shieldHealthPercent = 85,
pomHealthPercent = 50,
flashHealHealthPercent = 50,
penanceHealthAdd = 12000,
flashHealHealthAdd = 5000,
tankHealth = 40000,
healerSupport40Battleground = false,
supportSpecialDebuff = false,

autoGuard = false,
autoGuardHealthPercent = 25,
autoDispel = false,
autoShadowfiend = true,
autoShadowfiendManaPercent = 40,
autoInnerFire = true,
autoBarrier = false,
autoBarrierHealthPercent = 50,
autoFearWard = false,
greaterHealHealthPercent = 65,
--[2026-11-04 清单对齐: 治疗祷言受伤判定阈值(仿神牧circleHealthPercent=70语义)]
prayerHealthPercent = 70,
--[2026-11-04 治疗坦克改造: 准备阶段(Prep)配置. 无掉血目标时先补焦点盾/愈合祷言]
enablePrepPhase = true,
autoPrecastOnTank = true,
prepBuffRemainThreshold = 8,
prepManaLimit = 30,
}

if hgd_env.config then
for k, v in pairs(hgd_env.config) do
C[k] = v
end
end
--[2026-11-04 治疗坦克改造: config与C同一张表, 面板开关写入apl.config后即时生效]
config = C

--[2026-10-08 v2.0 配置系统: 从SavedVariables读取血量阈值配置]
--[2026-10-21 修复: 本文件先于UI.lua加载, 加载期HuaGuDuoDB尚未由SavedVariables回填,
-- 原`local db = HuaGuDuoDB`恒捕获nil, `if db then`静默跳过, 阈值配置从未生效.
-- 改为applyThresholds函数: 加载期尝试一次, PLAYER_LOGIN时(SV已回填)再应用一次,
-- 并挂载到APL表供UI滑块改动后即时回灌]
local function applyThresholds(db)
if type(db) ~= "table" then return end
if db.healThreshold_penance then C.penanceHealthPercent = db.healThreshold_penance end
if db.healThreshold_shield then C.shieldHealthPercent = db.healThreshold_shield end
if db.healThreshold_flash then C.flashHealHealthPercent = db.healThreshold_flash end
if db.healThreshold_pom then C.pomHealthPercent = db.healThreshold_pom end
if db.healThreshold_tank then C.tankHealth = db.healThreshold_tank end
end
applyThresholds(_G.HuaGuDuoDB)
do
local threshF = CreateFrame("Frame")
threshF:RegisterEvent("PLAYER_LOGIN")
threshF:SetScript("OnEvent", function(self)
self:UnregisterEvent("PLAYER_LOGIN")
applyThresholds(_G.HuaGuDuoDB)
end)
end

local DebuffTable = {
[66331] = true,
[66406] = true,
[66320] = true,
[66823] = true,
[66869] = true,
[66689] = true,

[66334] = true,
[66197] = true,
[66199] = true,
[66283] = true,
[66001] = true,
[65950] = true,
[66013] = true,
[66012] = true,
[65775] = true,

[69065] = true,
[72385] = true,
[72293] = true,

[69240] = true,
[69290] = true,
[69674] = true,
[69789] = true,
[69778] = true,
[71278] = true,
[72451] = true,

[70447] = true,
[71807] = true,
[71265] = true,
[71623] = true,
[71304] = true,
[70744] = true,
[70633] = true,
[72963] = true,
[69766] = true,
[70126] = true,
[70106] = true,

[72546] = true,
[69409] = true,
[69242] = true,
[68980] = true,
[72754] = true
}

local function spellName(id, fallback)
local name = GetSpellInfo(id)
return name or fallback
end

--[2026-10-21 B06整改: 追踪表local化消除裸全局; 仅本文件使用, Executor经registerLastCast寄存引用读写, 不依赖全局名]
local ShioriPriestLastCastUnits = {
LastCastPenanceUnitName = "",
LastCastFlashUnitName = ""
}

do
local regFrame = CreateFrame("Frame")
regFrame:RegisterEvent("PLAYER_LOGIN")
regFrame:SetScript("OnEvent", function(self)
self:UnregisterEvent("PLAYER_LOGIN")
local Ex = HuaGuDuo and HuaGuDuo.Executor
if Ex and Ex.registerLastCast then
Ex.registerLastCast(S.PENANCE, ShioriPriestLastCastUnits, "LastCastPenanceUnitName")
Ex.registerLastCast(S.FLASH, ShioriPriestLastCastUnits, "LastCastFlashUnitName")
end
end)
end

local spellNames = {}
spellNames.PWS = spellName(S.PWS, "真言术：盾")
spellNames.PENANCE = spellName(S.PENANCE, "苦修")
spellNames.FLASH = spellName(S.FLASH, "快速治疗")
spellNames.POM = spellName(S.POM, "愈合祷言")

local units = {"player"}
for i = 1, 4 do
table.insert(units, "party" .. i)
end
for i = 1, (C.healerSupport40Battleground and 40 or 25) do
table.insert(units, "raid" .. i)
end

local initializedId = 8588000

local actionIds = {}
local actionList = {}

--[2026-11-05 技能自动释放开关(治疗专精): 本APL的行ID是"单位宏"合成ID(8588001起), 与真实技能ID
-- 不同域, Executor那套按真实ID的CD屏蔽匹配不到它们(也不能匹配, 否则spellReady会整体判死).
-- 这里在"取行动行"这一层按行ID过滤: 该行被关闭就返回nil, 由APL自身的次优分支接手(spellReady
-- 已同步按技能级屏蔽, 所以优先级链会自然落到下一个可用的治疗)]
local keyOfSpell = {}
local function keyOff(key)
local m = HGD_castOffMask
if not m or not key then return false end
--[actionIds[key] 对"单位宏"是多目标表, 对单行技能(暗影魔等)是裸行ID数字, 两种都要判]
local rows = actionIds[key]
if type(rows) == "table" then
for _, rid in pairs(rows) do
if m[rid] then return true end
end
elseif type(rows) == "number" then
if m[rows] then return true end
end
return false
end
local function action(key, unit)
if keyOff(key) then return nil end
if unit then return actionIds[key] and actionIds[key][unit] end
return actionIds[key]
end
local function addUnitMacro(key, spellId, macroSpellName, unit, iconId)
actionIds[key] = actionIds[key] or {}
local id = initializedId + (#actionList + 1)
actionIds[key][unit] = id
if spellId then keyOfSpell[spellId] = key end
local macroText = "/cast [@" .. unit .. ",help,nodead] " .. macroSpellName
table.insert(actionList, {id, "macro", macroText, iconId or GetSpellTexture(spellId)})
end

for _, unit in ipairs(units) do
addUnitMacro(SKey.PWS, S.PWS, spellNames.PWS, unit)
addUnitMacro(SKey.PENANCE, S.PENANCE, spellNames.PENANCE, unit)
addUnitMacro(SKey.FLASH, S.FLASH, spellNames.FLASH, unit)
addUnitMacro(SKey.GREATER, S.GREATER, spellName(S.GREATER, "强效治疗术"), unit)
addUnitMacro(SKey.POM, S.POM, spellNames.POM, unit)
addUnitMacro(SKey.PRAYER, S.PRAYER, "治疗祷言", unit)
end

addUnitMacro(SKey.GUARD, S.GUARD, "痛苦压制", "player", GetSpellTexture("痛苦压制"))
addUnitMacro(SKey.GUARD, S.GUARD, "痛苦压制", "target", GetSpellTexture("痛苦压制"))
addUnitMacro(SKey.DISPEL, S.DISPEL, "驱散魔法", "target", GetSpellTexture("驱散魔法"))
-- 暗影魔需要敌对目标, 不能使用通用addUnitMacro(help条件)
actionIds.SHADOWFIEND = actionIds.SHADOWFIEND or {}
do
  local id = initializedId + (#actionList + 1)
  actionIds.SHADOWFIEND["target"] = id
  table.insert(actionList, {id, "macro", "/cast [@target,harm,nodead] 暗影魔", GetSpellTexture("暗影魔")})
end
addUnitMacro(SKey.INNERFOCUS, S.INNERFOCUS, "心灵专注", "player", GetSpellTexture("心灵专注"))
addUnitMacro(SKey.INNERFIRE, S.INNERFIRE, "心灵之火", "player", GetSpellTexture("心灵之火"))
addUnitMacro(SKey.BARRIER, S.BARRIER, "神圣庇护", "player", GetSpellTexture("神圣庇护"))
addUnitMacro(SKey.FEARWARD, S.FEARWARD, "防护恐惧结界", "player", GetSpellTexture("防护恐惧结界"))

actionIds.NOOP = initializedId + 200000
table.insert(actionList, {actionIds.NOOP, "macro", "/stopmacro", GetSpellTexture(47536)})
local function hasBuff(unit, spellId, fallbackName, isFromPlayer)
local expectedName = GetSpellInfo(spellId) or fallbackName
if not expectedName or expectedName == "" then
return false
end
if isFromPlayer then
return HGD_GetUnitBuff(unit, expectedName, "PLAYER") ~= nil
end
return HGD_GetUnitBuff(unit, expectedName) ~= nil
end

local function hasDebuff(unit, spellId, fallbackName, isFromPlayer)
local expectedName = GetSpellInfo(spellId) or fallbackName
if not expectedName or expectedName == "" then
return false
end
if isFromPlayer then
return HGD_GetUnitDebuff(unit, expectedName, "PLAYER") ~= nil
end
return HGD_GetUnitDebuff(unit, expectedName) ~= nil
end

local function spellReady(spellId)
--[2026-11-05 技能自动释放开关: 被关闭的技能在本APL内视为不可用, 让优先级链自然跳到下一分支]
if keyOfSpell[spellId] and keyOff(keyOfSpell[spellId]) then return false end
--[2026-11-16 重编号/不同rank: APL写的是原ID, 客户端只认本角色已学ID; 直接查原ID可能拿到
-- enabled=0 → 该技能永远"不可用"(治疗系表现为某个治疗从不施放). 按名称桥解析后再查, 已知ID直通]
local rid = Engine and Engine.resolveID and Engine.resolveID(spellId)
if rid and rid ~= spellId then spellId = rid end
local start, duration, enabled = GetSpellCooldown(spellId)
if enabled == 0 then
return false
end
if start and start > 0 and duration and duration > 0 then
if duration <= 1.5 then
return true
end
return (start + duration - GetTime()) <= 0
end
return true
end

local function inRange(unit, spellId)
if unit == "player" then
if UnitIsDeadOrGhost(unit) then
return false
end
return true
end
if not UnitExists(unit) or not UnitIsConnected(unit) or not UnitIsFriend("player", unit) or UnitIsDeadOrGhost(unit) then
return false
end
local name = GetSpellInfo(spellId)
if name then
local range = IsSpellInRange(name, unit)
if range ~= nil then
return range == 1
end
end
if UnitInRange then
local ok = UnitInRange(unit)
if ok ~= nil then
return ok
end
end
return true
end

local function isMoving()
return GetUnitSpeed("player") > 0
end
local function getUnitRoleType(unit, maxUnit, unitMaxHp)
local _, class = UnitClass(unit)
local powerType = UnitPowerType(unit)
if unit == maxUnit then
return "TANK"
end

if HGD_GetUnitBuff(unit, "真言术：韧") or HGD_GetUnitBuff(unit, "坚韧祷言") or
HGD_GetUnitBuff(unit, "命令怒吼") then
if unitMaxHp > C.tankHealth * 1.1 then
return "TANK"
end
else
if unitMaxHp > C.tankHealth then
return "TANK"
end
end

local Role = "RANGE"
if class == "WARRIOR" or class == "ROGUE" or class == "DEATHKNIGHT" then
Role = "MELEE"
elseif class == "PALADIN" and UnitPowerMax(unit, 0) < 15000 then
Role = "MELEE"
elseif class == "SHAMAN" and HGD_GetUnitBuff(unit, 49281) then
Role = "MELEE"
elseif class == "DRUID" and powerType == 3 then
Role = "MELEE"
end
return Role
end

local function unitHasTOCDebuff(unit)
if not C.supportSpecialDebuff then
return false
end
for i = 1, 40 do
local _, _, _, _, _, _, _, _, _, spellID = UnitDebuff(unit, i)
if not spellID then
break
end
if DebuffTable[spellID] then
return true
end
end
return false
end

local function calcUnitHealthDiff(unit, unitHealthMax)
if not UnitExists(unit) then
return 0
end
local unitHealthDiff = unitHealthMax - UnitHealth(unit)
local unitName = UnitName(unit) or ""

local Ex = HuaGuDuo and HuaGuDuo.Executor
local lcPen = Ex and Ex.lastCastFresh and Ex.lastCastFresh(ShioriPriestLastCastUnits, "LastCastPenanceUnitName")
if lcPen and (unit == lcPen or unitName == lcPen) then
unitHealthDiff = unitHealthDiff - C.penanceHealthAdd
end

local lcFlash = Ex and Ex.lastCastFresh and Ex.lastCastFresh(ShioriPriestLastCastUnits, "LastCastFlashUnitName")
if lcFlash and (unit == lcFlash or unitName == lcFlash) then
unitHealthDiff = unitHealthDiff - C.flashHealHealthAdd
end

if unitHealthDiff <= 0 then
return 0
end
return unitHealthDiff
end

local function cdReady(name)
local s, d = GetSpellCooldown(name)
return (not d or d <= 0) or (GetTime() >= (s or 0) + d)
end

local function supportRelease()

-- 心灵之火: 保持自身增益(+法伤+护甲, 戒律核心被动)
if C.autoInnerFire and cdReady("心灵之火") then
local hasIF = HGD_GetUnitBuff("player", "心灵之火") ~= nil
if not hasIF then
return action(SKey.INNERFIRE, "player")
end
end

-- 暗影魔: 法力低于阈值时召唤回蓝(戒律核心回蓝手段)
if C.autoShadowfiend and cdReady("暗影魔") then
local mpMax = UnitPowerMax("player", 0)
if mpMax > 0 and (UnitPower("player", 0) / mpMax * 100) <= getAdaptiveManaThreshold(C.autoShadowfiendManaPercent) then
if UnitExists("target") and UnitCanAttack("player", "target") then
return action(SKey.SHADOWFIEND, "target")
end
end
end

-- 防护恐惧结界: 自身无buff时补(免恐, PVE/PVP均有用)
if C.autoFearWard and cdReady("防护恐惧结界") then
local hasFW = HGD_GetUnitBuff("player", "防护恐惧结界") ~= nil
if not hasFW then
return action(SKey.FEARWARD, "player")
end
end

--[2026-11-03 技能标错修复: WotLK 3.3.5客户端DBC无62618(真言术：障是后续版本技能),
-- 原写法退回名称"神圣庇护"(神圣之盾被动, 无法施放)且cdReady恒为0就绪→按键空转.
-- 现按ID是否真实存在决定该分支是否启用(客户端后续加入该技能时自动恢复)]
local barrierKnown = false
do
local rid = Engine.resolveID and Engine.resolveID(S.BARRIER)
if rid and rid > 0 then barrierKnown = true end
end

-- 神圣庇护: 3人以上受伤时群体减伤(25%减伤10秒)
if C.autoBarrier and barrierKnown and cdReady("神圣庇护") then
local injured = 0
for _, unit in ipairs(units) do
if UnitExists(unit) and not UnitIsDeadOrGhost(unit) then
local p = UnitHealth(unit) / UnitHealthMax(unit) * 100
if p < C.autoBarrierHealthPercent then injured = injured + 1 end
end
end
if injured >= 3 then
return action(SKey.BARRIER, "player")
end
end

if config.autoGuard and C.autoGuardHealthPercent > 0 and cdReady("痛苦压制") then
if UnitExists("target") and UnitCanAssist("player", "target") then
local tMax = UnitHealthMax("target")
if tMax > 0 and (UnitHealth("target") / tMax * 100) <= C.autoGuardHealthPercent then
return action(SKey.GUARD, "target")
end
end
local pMax = UnitHealthMax("player")
if pMax > 0 and (UnitHealth("player") / pMax * 100) <= C.autoGuardHealthPercent then
return action(SKey.GUARD, "player")
end
end

if config.autoDispel and cdReady("驱散魔法") and UnitExists("target")
and UnitCanAssist("player", "target") and Engine.hasDispellableDebuff("target", {"Magic"}) then
return action(SKey.DISPEL, "target")
end
return nil
end

local function runRaid(isParty)
local sr = supportRelease()
if sr then return sr end
local maxRaidHealthPlayerUnit = ""
local maxRaidHealthPlayerHealth = 0
local unitToCast = ""
local spellKey = ""

local inRangeUnitList = {}
local unitHealthPercentMap = {}
local unitMaxHpMap = {}

local raidMax = isParty and 5 or (C.healerSupport40Battleground and 40 or 25)
local prefix = isParty and "party" or "raid"

for i = 1, raidMax do
local unit = (isParty and i == 1) and "player" or (isParty and prefix .. (i - 1) or prefix .. i)
if UnitExists(unit) then
local unitHealthMax = UnitHealthMax(unit)
if maxRaidHealthPlayerHealth < unitHealthMax then
maxRaidHealthPlayerHealth = unitHealthMax
maxRaidHealthPlayerUnit = unit
end

if inRange(unit, S.FLASH) then

if not Engine.isTargetBeingHealed(UnitGUID(unit)) then
table.insert(inRangeUnitList, unit)
unitMaxHpMap[unit] = unitHealthMax

local adjustedDiff = calcUnitHealthDiff(unit, unitHealthMax)

local adjustedHpPercent = (unitHealthMax - adjustedDiff) / unitHealthMax * 100
unitHealthPercentMap[unit] = adjustedHpPercent
end
end
end
end

local lowestHpPercent = 100
local lowestHpUnit = ""
local lowestHpNoShieldPercent = 100
local lowestHpNoShieldUnit = ""
local lowestHpNoPomPercent = 100
local lowestHpNoPomUnit = ""
--[2026-11-04 清单对齐: 治疗祷言分支用的受伤人数统计(仿神牧injuredCount写法)]
local injuredCount = 0

local incinerateFleshUnit = ""
local tocDebuffUnit = ""
local firstUnshieldedMelee = ""
local firstUnshieldedRange = ""
local firstUnshieldedTank = ""
local activeTankUnitForPom = ""

local penanceReady = spellReady(S.PENANCE)
local pomReady = spellReady(S.POM)

for _, unit in ipairs(inRangeUnitList) do
local hpPercent = unitHealthPercentMap[unit]
local maxHp = unitMaxHpMap[unit]
local role = getUnitRoleType(unit, maxRaidHealthPlayerUnit, maxHp)

local hasWeakenedSoul = hasDebuff(unit, 6788, "虚弱灵魂")
local hasPWS = hasBuff(unit, S.PWS, "真言术：盾")
-- [2026-11-02 修复: 同时检查法术CD(模拟器cd=4)和虚弱灵魂debuff, 避免PWS CD期重复推荐fizzle]
local shieldUsable = not hasWeakenedSoul and not hasPWS and spellReady(S.PWS)

if hpPercent < lowestHpPercent then
lowestHpPercent = hpPercent
lowestHpUnit = unit
end
--[2026-11-04 清单对齐: 统计低于祷言阈值的受伤人数]
if hpPercent < C.prayerHealthPercent then
injuredCount = injuredCount + 1
end
if shieldUsable and hpPercent < lowestHpNoShieldPercent then
lowestHpNoShieldPercent = hpPercent
lowestHpNoShieldUnit = unit
end

if not hasBuff(unit, S.POM, "愈合祷言") and not hasPWS and hpPercent < lowestHpNoPomPercent then
lowestHpNoPomPercent = hpPercent
lowestHpNoPomUnit = unit
end

if shieldUsable then
if role == "MELEE" and firstUnshieldedMelee == "" then
firstUnshieldedMelee = unit
end
if role == "RANGE" and firstUnshieldedRange == "" then
firstUnshieldedRange = unit
end
if role == "TANK" and firstUnshieldedTank == "" then
firstUnshieldedTank = unit
end
end

if C.supportSpecialDebuff then
if hasDebuff(unit, 66237, "血肉成灰") and incinerateFleshUnit == "" then
incinerateFleshUnit = unit
end
if unitHasTOCDebuff(unit) and tocDebuffUnit == "" then
tocDebuffUnit = unit
end
end

if maxHp > C.tankHealth and UnitIsUnit(unit, unit .. "targettarget") and
not hasBuff(unit, S.POM, "愈合祷言") and activeTankUnitForPom == "" then
activeTankUnitForPom = unit
end
end

-- [专家级戒律牧优先级]
-- 1. 苦修(核心大疗,3跳,产赎罪) > 2. 真言术盾(主动吸收) > 3. 愈合祷言(智能弹跳)
-- > 4. 强效治疗术(高效单体) > 5. 快速治疗(急救) > 6. 盾维持(坦克预铺)
if spellKey == "" and penanceReady and incinerateFleshUnit ~= "" and not isMoving() then
unitToCast = incinerateFleshUnit
spellKey = SKey.PENANCE
end

-- 苦修: 最低血量目标低于阈值时使用(核心治疗技能,优先消耗)
if spellKey == "" and penanceReady and lowestHpPercent < C.penanceHealthPercent and not isMoving() then
unitToCast = lowestHpUnit
spellKey = SKey.PENANCE
end

-- 血肉成灰/TOC特殊debuff: 优先治疗
if spellKey == "" and not keyOff(SKey.FLASH) and incinerateFleshUnit ~= "" and not isMoving() then
unitToCast = incinerateFleshUnit
spellKey = SKey.FLASH
end

if spellKey == "" and not keyOff(SKey.PWS) and tocDebuffUnit ~= "" then
if not hasDebuff(tocDebuffUnit, 6788, "虚弱灵魂") and not hasBuff(tocDebuffUnit, S.PWS, "真言术：盾") then
unitToCast = tocDebuffUnit
spellKey = SKey.PWS
end
end

if spellKey == "" and pomReady and tocDebuffUnit ~= "" and lowestHpPercent >= C.pomHealthPercent then
if not hasBuff(tocDebuffUnit, S.POM, "愈合祷言") and not hasBuff(tocDebuffUnit, S.PWS, "真言术：盾") then
unitToCast = tocDebuffUnit
spellKey = SKey.POM
end
end

-- 真言术盾: 无虚弱灵魂且无盾的最低血量目标(主动吸收,防止猝死)
if spellKey == "" and not keyOff(SKey.PWS) and lowestHpNoShieldUnit ~= "" and lowestHpNoShieldPercent < C.shieldHealthPercent then
unitToCast = lowestHpNoShieldUnit
spellKey = SKey.PWS
end

-- 愈合祷言: 无祷言目标血量低于阈值时使用(智能弹跳治疗)
if spellKey == "" and pomReady and lowestHpNoPomUnit ~= "" and lowestHpNoPomPercent < C.pomHealthPercent then
unitToCast = lowestHpNoPomUnit
spellKey = SKey.POM
end

-- 强效治疗术: 中等伤害的高效治疗(比快速省蓝,比苦修快)
if spellKey == "" and not keyOff(SKey.GREATER) and lowestHpUnit ~= "" and lowestHpPercent < C.greaterHealHealthPercent and not isMoving() then
unitToCast = lowestHpUnit
spellKey = SKey.GREATER
end

-- 坦克维持愈合祷言: 坦克无祷言且全队血量平稳时补
if spellKey == "" and pomReady and activeTankUnitForPom ~= "" and lowestHpPercent >= C.pomHealthPercent then
unitToCast = activeTankUnitForPom
spellKey = SKey.POM
end

--[2026-11-04 清单对齐: 治疗祷言. 3人以上受伤且自身非移动时小队群抬(仿神牧APL治疗祷言分支写法)]
if spellKey == "" and injuredCount >= getAdaptiveAOEThreshold(3) and spellReady(S.PRAYER) and not isMoving() then
unitToCast = "player"
spellKey = SKey.PRAYER
end

-- 快速治疗: 紧急情况(血量低于快速阈值)
if spellKey == "" and not keyOff(SKey.FLASH) and lowestHpPercent < C.flashHealHealthPercent and not isMoving() then
unitToCast = lowestHpUnit
spellKey = SKey.FLASH
end

if spellKey == "" and not keyOff(SKey.PWS) then
if firstUnshieldedMelee ~= "" then
unitToCast = firstUnshieldedMelee
spellKey = SKey.PWS
elseif firstUnshieldedRange ~= "" then
unitToCast = firstUnshieldedRange
spellKey = SKey.PWS
elseif firstUnshieldedTank ~= "" and isParty then
unitToCast = firstUnshieldedTank
spellKey = SKey.PWS
end
end
if unitToCast == "" or spellKey == "" then
return action("NOOP")
end

--[2026-11-05 技能自动释放开关: 上面的优先级链里各治疗分支都已按技能屏蔽(keyOff/spellReady),
-- 这里只需把"被关闭的技能"落成NOOP待机; 未关闭任何技能时走原路径逐字不变]
if keyOff(spellKey) then
return action("NOOP")
end
return action(spellKey, unitToCast)
end

--[2026-11-04 治疗坦克改造: 戒律准备链. 治疗链无目标时, 对焦点/坦克补盾与愈合祷言]
local function prepManaPercent()
local mpMax = UnitPowerMax("player", 0)
if not mpMax or mpMax <= 0 then return 100 end
return UnitPower("player", 0) / mpMax * 100
end

--[2026-11-04 治疗坦克改造: 本系动作行未含focus, 有焦点且已注册则优先焦点, 否则取最大生命队友(坦克)]
local function prepUnit(key)
local rows = actionIds[key]
if not rows then return nil end
if rows["focus"] and UnitExists("focus") and UnitIsFriend("player", "focus") and not UnitIsDeadOrGhost("focus") then
return "focus"
end
local best, bestHp = nil, 0
for _, u in ipairs(units) do
if u ~= "player" and rows[u] and UnitExists(u) and UnitIsFriend("player", u) and not UnitIsDeadOrGhost(u) then
local mhp = UnitHealthMax(u) or 0
if mhp > bestHp then bestHp = mhp; best = u end
end
end
return best
end

local function prepRelease()
if C.enablePrepPhase == false then return nil end
if C.autoPrecastOnTank == false then return nil end
if prepManaPercent() < (C.prepManaLimit or 30) then return nil end
local unit = prepUnit(SKey.PWS)
if not unit then return nil end
if not hasDebuff(unit, 6788, "虚弱灵魂") and not hasBuff(unit, S.PWS, "真言术：盾") and spellReady(S.PWS) then
return action(SKey.PWS, unit)
end
if not hasBuff(unit, S.POM, "愈合祷言", true) and spellReady(S.POM) then
return action(SKey.POM, unit)
end
return nil
end

local function callbackHealer()
if select(2, UnitClass("player")) ~= "PRIEST" then
return action("NOOP")
end
local isParty = false
if not IsInGroup() then
isParty = true
elseif not IsInRaid() then
isParty = true
else
isParty = false
end
local id = runRaid(isParty)
--[2026-11-04 治疗坦克改造: 治疗链无目标(待机)时先走准备链, 准备链也无事可做才保留NOOP兜底]
if id == action("NOOP") then
local pr = prepRelease()
if pr then return pr end
end
return id
end

-- [2026-11-02 治疗响应优化] 移除0.5s硬节流——治疗需要对坦克掉血即时反应,
-- 0.5s内坦克可能从满血掉到濒死。Executor已通过GCD窗口(0.05s节流+GCD结束即时)
-- 控制求值频率, APL层只需返回当前最优技能即可。保留GCD窗口判定避免读条中频繁重算。
local lastActionID = 0
local function APLCallback()
local GCD = HGD_getSpellCD(61304)
local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
if GCD <= CastWindow then
lastActionID = callbackHealer()
end
return lastActionID
end

HuaGuDuo.APL_DiscPriest = {
enabled = true,
ActionList = actionList,
Callback = APLCallback,
applyThresholds = applyThresholds,
Name = "戒律牧师",
config = config,
Specials = {},
key = "PRIEST:DISCIPLINE",
debug = function() return "戒律牧师" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PRIEST = HuaGuDuo.APLs.PRIEST or {}
HuaGuDuo.APLs.PRIEST.DISCIPLINE = HuaGuDuo.APL_DiscPriest
return HuaGuDuo.APL_DiscPriest
