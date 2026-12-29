--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_RestoShaman then return HuaGuDuo.APL_RestoShaman end
local Engine = HuaGuDuo.Engine
if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end
local config = { }
local hgd_env = { config = config }
local HGDParam = hgd_env
local S = {
CH = 55459,
ES = 49284,
RIPTIDE = 61301,
NS = 16188,
--[2026-11-03 技能标错修复: 原48782/48785是圣骑士的圣光术/圣光闪现, 萨满治疗波=49273, 次级治疗波=49276]
HW = 49273,
LHW = 49276,
DISPEL = 51886,
MANA = 16190
}

local SKey = {
SWIFT_CH = "SWIFT_CH",
CH = "CH",
RIPTIDE = "RIPTIDE",
ES = "ES",
HW = "HW",
LHW = "LHW",
DISPEL = "DISPEL",
MANA = "MANA",
WATERSHIELD = "WATERSHIELD"
}

local C = {
swiftHealthPercent = 35,
riptideHealthPercent = 80,
chainHealHealthPercent = 95,
chainHealHealthAdd = 9000,
riptideHealthAdd = 2500,
healingWaveHealthPercent = 65,
healingWaveHealthAdd = 8000,
lesserHealingWaveHealthPercent = 75,
tankHealth = 40000,
healerSupport40Battleground = false,
supportSpecialDebuff = false,

autoDispel = false,
autoMana = true,
autoManaPercent = 30,
autoEarthShield = true,
autoRiptide = true,
autoHealingWave = true,
--[2026-11-04 治疗坦克改造: 准备阶段(Prep)配置. 无掉血目标时先补水盾/焦点激流]
enablePrepPhase = true,
autoPrecastOnTank = true,
prepBuffRemainThreshold = 8,
prepManaLimit = 30,
autoWaterShield = true,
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
if db.healThreshold_flash then C.swiftHealthPercent = db.healThreshold_flash end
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
local ShioriShamanLastCastUnits = {
LastCastCHUnitName = "",
LastCastRiptideUnitName = ""
}

do
local regFrame = CreateFrame("Frame")
regFrame:RegisterEvent("PLAYER_LOGIN")
regFrame:SetScript("OnEvent", function(self)
self:UnregisterEvent("PLAYER_LOGIN")
local Ex = HuaGuDuo and HuaGuDuo.Executor
if Ex and Ex.registerLastCast then
Ex.registerLastCast(S.CH, ShioriShamanLastCastUnits, "LastCastCHUnitName")
Ex.registerLastCast(S.RIPTIDE, ShioriShamanLastCastUnits, "LastCastRiptideUnitName")
end
end)
end

local spellNames = {}
spellNames.NS = spellName(S.NS, "自然迅捷")
spellNames.CH = spellName(S.CH, "治疗链")
spellNames.RIPTIDE = spellName(S.RIPTIDE, "激流")
spellNames.ES = spellName(S.ES, "大地之盾")
spellNames.HW = spellName(S.HW, "治疗波")
spellNames.LHW = spellName(S.LHW, "次级治疗波")

local units = {"player", "focus"}
for i = 1, 4 do
table.insert(units, "party" .. i)
end
for i = 1, (C.healerSupport40Battleground and 40 or 25) do
table.insert(units, "raid" .. i)
end

local initializedId = 8790000
local actionIds = {}
local actionList = {}

--[2026-11-05 技能自动释放开关(治疗专精): 本APL的行ID是"单位宏"合成ID(8790001起), 与真实技能ID
-- 不同域, Executor那套按真实ID的CD屏蔽匹配不到它们(也不能匹配, 否则spellReady会整体判死).
-- 这里在"取行动行"这一层按行ID过滤: 该行被关闭就返回nil, 由APL自身的次优分支接手(spellReady
-- 已同步按技能级屏蔽, 所以优先级链会自然落到下一个可用的治疗)]
local keyOfSpell = {}
local function keyOff(key)
local m = HGD_castOffMask
if not m or not key then return false end
--[actionIds[key] 对"单位宏"是多目标表, 对单行技能(法力之潮图腾等)是裸行ID数字, 两种都要判]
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

local macroText = ""
if key == SKey.SWIFT_CH then

macroText = "/cast " .. spellNames.NS .. "\\n/cast [@" .. unit .. ",help,nodead] " .. spellNames.CH
else
macroText = "/cast [@" .. unit .. ",help,nodead] " .. macroSpellName
end
table.insert(actionList, {id, "macro", macroText, iconId or GetSpellTexture(spellId)})
end

for _, unit in ipairs(units) do
addUnitMacro(SKey.SWIFT_CH, S.CH, spellNames.CH, unit, GetSpellTexture(S.NS))
addUnitMacro(SKey.CH, S.CH, spellNames.CH, unit)
addUnitMacro(SKey.RIPTIDE, S.RIPTIDE, spellNames.RIPTIDE, unit)
addUnitMacro(SKey.ES, S.ES, spellNames.ES, unit)
addUnitMacro(SKey.HW, S.HW, spellNames.HW, unit)
addUnitMacro(SKey.LHW, S.LHW, spellNames.LHW, unit)
end

addUnitMacro(SKey.DISPEL, S.DISPEL, "净化术", "target", GetSpellTexture("净化术"))
addUnitMacro(SKey.MANA, S.MANA, "法力之潮图腾", "player", GetSpellTexture("法力之潮图腾"))
--[2026-11-04 治疗坦克改造: 水之护盾自身回蓝, 供准备阶段(Prep)维持]
actionIds.WATERSHIELD = initializedId + (#actionList + 1)
table.insert(actionList, {actionIds.WATERSHIELD, "macro", "/cast 水之护盾", GetSpellTexture("水之护盾")})

actionIds.NOOP = initializedId + 200000
table.insert(actionList, {actionIds.NOOP, "macro", "/stopmacro", GetSpellTexture(51566)})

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

local function isMoving()
return GetUnitSpeed("player") > 0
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
local lcCH = Ex and Ex.lastCastFresh and Ex.lastCastFresh(ShioriShamanLastCastUnits, "LastCastCHUnitName")
if lcCH and (unit == lcCH or unitName == lcCH) then
unitHealthDiff = unitHealthDiff - C.chainHealHealthAdd
end
local lcRT = Ex and Ex.lastCastFresh and Ex.lastCastFresh(ShioriShamanLastCastUnits, "LastCastRiptideUnitName")
if lcRT and (unit == lcRT or unitName == lcRT) then
unitHealthDiff = unitHealthDiff - C.riptideHealthAdd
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

-- 法力之潮图腾: 法力低于阈值时召唤回蓝(奶萨核心回蓝, 小队回蓝)
if C.autoMana and C.autoManaPercent > 0 and cdReady("法力之潮图腾") then
local mpMax = UnitPowerMax("player", 0)
if mpMax > 0 and (UnitPower("player", 0) / mpMax * 100) <= getAdaptiveManaThreshold(C.autoManaPercent) then
return action(SKey.MANA, "player")
end
end

if C.autoDispel and cdReady("净化术") and UnitExists("target")
and UnitCanAssist("player", "target") and Engine.hasDispellableDebuff("target", {"Magic","Curse"}) then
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

if inRange(unit, S.CH) then

table.insert(inRangeUnitList, unit)
unitMaxHpMap[unit] = unitHealthMax
local adjustedDiff = calcUnitHealthDiff(unit, unitHealthMax)
local adjustedHpPercent = (unitHealthMax - adjustedDiff) / unitHealthMax * 100
unitHealthPercentMap[unit] = adjustedHpPercent
end

end
end

local lowestSwiftHpPercent = 100
local lowestSwiftUnit = ""

local lowestRiptideDebuffHpPercent = 100
local lowestRiptideDebuffUnit = ""

local lowestRiptideTankMoveHpPercent = 100
local lowestRiptideTankMoveUnit = ""

local lowestRiptidePartyHpPercent = 100
local lowestRiptidePartyUnit = ""

local lowestCHHpPercent = 100
local lowestCHUnit = ""

local playerESActive = false
local inRangeFocusUnit = ""
local potentialESTank = ""

local swiftCanCast = spellReady(S.NS) or HGD_GetUnitBuff("player", "自然迅捷") ~= nil
local riptideCanCast = spellReady(S.RIPTIDE)

for _, unit in ipairs(inRangeUnitList) do
local hpPercent = unitHealthPercentMap[unit]
local maxHp = unitMaxHpMap[unit]
local hasTOCDebuff = unitHasTOCDebuff(unit)

local unitHealed = Engine.isTargetBeingHealed(UnitGUID(unit))

if not unitHealed and hpPercent < lowestSwiftHpPercent then
lowestSwiftHpPercent = hpPercent
lowestSwiftUnit = unit
end

if not unitHealed and hasTOCDebuff and hpPercent < lowestRiptideDebuffHpPercent then
lowestRiptideDebuffHpPercent = hpPercent
lowestRiptideDebuffUnit = unit
end

local isTank = (maxHp > C.tankHealth and UnitIsUnit(unit, unit .. "targettarget"))
if not unitHealed and (isTank or isMoving()) and hpPercent < lowestRiptideTankMoveHpPercent then
lowestRiptideTankMoveHpPercent = hpPercent
lowestRiptideTankMoveUnit = unit
end

if not unitHealed and isParty and hpPercent < lowestRiptidePartyHpPercent then
lowestRiptidePartyHpPercent = hpPercent
lowestRiptidePartyUnit = unit
end

if not unitHealed and hpPercent < lowestCHHpPercent then
lowestCHHpPercent = hpPercent
lowestCHUnit = unit
end

if hasBuff(unit, S.ES, "大地之盾", true) then
playerESActive = true
end

if UnitIsUnit(unit, "focus") then
inRangeFocusUnit = unit
end

if isTank and potentialESTank == "" then
potentialESTank = unit
end

end

-- [专家级奶萨优先级] 自然迅捷+治疗链(急救) > 大地之盾维持 > 激流(核心, 增伤治疗链25%)
-- > 治疗波(大单体) > 治疗链(AOE)
if spellKey == "" and swiftCanCast and lowestSwiftHpPercent < C.swiftHealthPercent then
unitToCast = lowestSwiftUnit
spellKey = SKey.SWIFT_CH
end

-- 大地之盾: 坦克身上保持(受击回血, 奶萨核心减伤治疗)
if spellKey == "" and C.autoEarthShield and not keyOff(SKey.ES) and not playerESActive then
if inRangeFocusUnit ~= "" then
unitToCast = inRangeFocusUnit
spellKey = SKey.ES
elseif potentialESTank ~= "" then
unitToCast = potentialESTank
spellKey = SKey.ES
end
end

-- 激流: TOC特殊debuff目标优先(瞬发HOT+治疗链增伤)
if spellKey == "" and riptideCanCast and lowestRiptideDebuffUnit ~= "" and lowestRiptideDebuffHpPercent <
C.riptideHealthPercent then
unitToCast = lowestRiptideDebuffUnit
spellKey = SKey.RIPTIDE
end

-- 激流: 坦克或移动中(瞬发, 移动中唯一治疗)
if spellKey == "" and riptideCanCast and lowestRiptideTankMoveUnit ~= "" and lowestRiptideTankMoveHpPercent <
C.riptideHealthPercent then
unitToCast = lowestRiptideTankMoveUnit
spellKey = SKey.RIPTIDE
end

-- 激流: 小队中最受伤目标(瞬发, 优先消耗CD)
if spellKey == "" and riptideCanCast and isParty and lowestRiptidePartyUnit ~= "" and lowestRiptidePartyHpPercent <
C.riptideHealthPercent then
unitToCast = lowestRiptidePartyUnit
spellKey = SKey.RIPTIDE
end

-- 激流: 通用最受伤目标(保持CD运转, 治疗链吃到25%增伤)
if spellKey == "" and riptideCanCast and lowestSwiftUnit ~= "" and lowestSwiftHpPercent < C.riptideHealthPercent then
unitToCast = lowestSwiftUnit
spellKey = SKey.RIPTIDE
end

--[2026-11-04 清单对齐: 激流→次级治疗波(LHW宏L216已注册但原无分支)——目标有激流HOT(按名"激流", 用文件已有hasBuff检测模式)且自身有波涛汹涌buff(按名)且目标血量低于治疗波阈值时改推读条更快的次级治疗波, 位置治疗波分支之前]
if spellKey == "" and not keyOff(SKey.LHW) and lowestSwiftUnit ~= "" and lowestSwiftHpPercent < C.healingWaveHealthPercent and not isMoving()
and hasBuff(lowestSwiftUnit, S.RIPTIDE, "激流", true) and hasBuff("player", 0, "波涛汹涌") then
unitToCast = lowestSwiftUnit
spellKey = SKey.LHW
end

-- 治疗波: 单体大疗(高效, 用于中等以上单体掉血)
if spellKey == "" and C.autoHealingWave and not keyOff(SKey.HW) and lowestSwiftUnit ~= "" and lowestSwiftHpPercent < C.healingWaveHealthPercent and not isMoving() then
unitToCast = lowestSwiftUnit
spellKey = SKey.HW
end

-- 治疗链: AOE治疗(3跳, 激流增伤后极强)
if spellKey == "" and not keyOff(SKey.CH) and lowestCHUnit ~= "" and lowestCHHpPercent < C.chainHealHealthPercent and not isMoving() then
unitToCast = lowestCHUnit
spellKey = SKey.CH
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

--[2026-11-04 治疗坦克改造: 奶萨准备链. 治疗链无目标时维持自身水之护盾, 并给焦点补激流]
local function prepManaPercent()
local mpMax = UnitPowerMax("player", 0)
if not mpMax or mpMax <= 0 then return 100 end
return UnitPower("player", 0) / mpMax * 100
end

local function prepRelease()
if C.enablePrepPhase == false then return nil end
--[水之护盾本身回蓝, 不受低蓝门控限制]
if C.autoWaterShield and not hasBuff("player", 0, "水之护盾", true) and cdReady("水之护盾") then
return action(SKey.WATERSHIELD)
end
if prepManaPercent() < (C.prepManaLimit or 30) then return nil end
if C.autoPrecastOnTank == false then return nil end
local unit = "focus"
if not UnitExists(unit) or not UnitIsFriend("player", unit) or UnitIsDeadOrGhost(unit) then return nil end
if not inRange(unit, S.RIPTIDE) then return nil end
if not hasBuff(unit, S.RIPTIDE, "激流", true) and cdReady("激流") then
return action(SKey.RIPTIDE, unit)
end
return nil
end

local function callbackHealer()
if select(2, UnitClass("player")) ~= "SHAMAN" then
return action("NOOP")
end
local isParty = false
if not IsInGroup() then
isParty = true
elseif not IsInRaid() then
isParty = true
end
local id = runRaid(isParty)
--[2026-11-04 治疗坦克改造: 治疗链无目标(待机)时先走准备链, 准备链也无事可做才保留NOOP兜底]
if id == action("NOOP") then
local pr = prepRelease()
if pr then return pr end
end
return id
end

local lastActionID = 0
local function APLCallback()
local GCD = HGD_getSpellCD(61304)
local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
if GCD <= CastWindow then
lastActionID = callbackHealer()
end
return lastActionID
end

HuaGuDuo.APL_RestoShaman = {
enabled = true,
ActionList = actionList,
Callback = APLCallback,
applyThresholds = applyThresholds,
Name = "恢复萨满",
config = config,
Specials = {},
key = "SHAMAN:RESTORATION",
debug = function() return "恢复萨满" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.SHAMAN = HuaGuDuo.APLs.SHAMAN or {}
HuaGuDuo.APLs.SHAMAN.RESTORATION = HuaGuDuo.APL_RestoShaman
return HuaGuDuo.APL_RestoShaman
