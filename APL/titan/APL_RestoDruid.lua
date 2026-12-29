--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_RestoDruid then return HuaGuDuo.APL_RestoDruid end
local Engine = HuaGuDuo.Engine

local function getAdaptiveAOEThreshold(base)
local haste = Engine.getHastePercent() or 0
local gearScore = Engine.getGearScore() or 0
local reduction = haste / 100 * 0.2
if gearScore > 250 then reduction = reduction + 0.1 end
return math.max(2, math.floor(base * (1 - reduction)))
end

local function getAdaptiveEnergyThreshold(base)
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return base - 10 end
if gearScore > 225 then return base - 5 end
return base
end

local function getAdaptiveManaThreshold(base)
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return base - 10 end
if gearScore > 225 then return base - 5 end
return base
end

if Engine and Engine.enableHealWatch then Engine.enableHealWatch() end
local config = { }
local hgd_env = { config = config }
local HGDParam = hgd_env
local S = {
REJUV = 48441,
WG = 53251,
SM = 18562,
NOURISH = 50464,
REGROWTH = 48443,
HT = 48378,
LB = 48451,
BARKSKIN = 22812,
NS = 17116,
--[2026-11-04 清单对齐: 宁静加入技能表(按名称"宁静", WotLK满级48447)]
TRANQ = 48447,
DISPEL = nil,
MANA = nil
}

local SKey = {
REJUV = "REJUV",
WG = "WG",
SM = "SM",
NOURISH = "NOURISH",
REGROWTH = "REGROWTH",
HT = "HT",
LB = "LB",
BARKSKIN = "BARKSKIN",
NS = "NS",
TRANQ = "TRANQ",
DISPEL = "DISPEL",
MANA = "MANA"
}

local C = {
wildGrowthHealthDiff = getAdaptiveAOEThreshold(0),
swiftmendHealthDiff = getAdaptiveAOEThreshold(8000),
nourishHealthDiff = getAdaptiveAOEThreshold(6000),
regrowthHealthDiff = getAdaptiveAOEThreshold(4500),
nourishHealthAdd = getAdaptiveAOEThreshold(6000),
regrowthHealthAdd = getAdaptiveAOEThreshold(4500),
autoBarkskin = true,
autoBarkskinHealthPercent = getAdaptiveManaThreshold(50),
tankHealth = 40000,
autoReplaceRejuvenationWithLifebloomWhenPlayerHasClearcastingBuff = true,
replaceNourishWithHealingTouch = false,
replaceRejuvenationWithLifebloom = false,
onlyCheckSelfHot = false,
ignorePowerWordShield = true,
healerSupport40Battleground = true,
supportSpecialDebuff = false,
autoDispel = false,
autoMana = true,
autoManaPercent = getAdaptiveManaThreshold(30),
autoNaturesSwiftness = true,
naturesSwiftnessHealthPercent = 25,
--[2026-11-04 清单对齐: 野性成长团刷触发阈值3→5人]
wildGrowthInjuredCount = getAdaptiveAOEThreshold(5),
--[2026-11-04 治疗坦克改造: 准备阶段(Prep)配置. 无掉血目标时补爪子/焦点回春]
enablePrepPhase = true,
autoPrecastOnTank = true,
prepBuffRemainThreshold = 8,
prepManaLimit = 30,
autoMarkOfTheWild = true,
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
if db.healThreshold_flash then C.nourishHealthDiff = db.healThreshold_flash * 100 end
--[2026-11-04 清单对齐: 迅捷治愈阈值可配(清单"800"疑为笔误, 保持8000默认值, 仅DB存在时覆盖)]
if db.swiftmendHealthDiff then C.swiftmendHealthDiff = db.swiftmendHealthDiff end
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
local ShioriDruidLastCastUnits = {
LastCastNourishUnit = "",
LastCastRegrowthUnit = ""
}

do
local regFrame = CreateFrame("Frame")
regFrame:RegisterEvent("PLAYER_LOGIN")
regFrame:SetScript("OnEvent", function(self)
self:UnregisterEvent("PLAYER_LOGIN")
local Ex = HuaGuDuo and HuaGuDuo.Executor
if Ex and Ex.registerLastCast then
Ex.registerLastCast(S.NOURISH, ShioriDruidLastCastUnits, "LastCastNourishUnit")
Ex.registerLastCast(S.REGROWTH, ShioriDruidLastCastUnits, "LastCastRegrowthUnit")
end
end)
end

local spellNames = {}
spellNames.REJUV = spellName(S.REJUV, "回春术")
spellNames.WG = spellName(S.WG, "野性成长")
spellNames.SM = spellName(S.SM, "迅捷治愈")
spellNames.NOURISH = spellName(S.NOURISH, "滋养")
spellNames.REGROWTH = spellName(S.REGROWTH, "愈合")
spellNames.HT = spellName(S.HT, "治疗之触")
spellNames.LB = spellName(S.LB, "生命绽放")
spellNames.BARKSKIN = spellName(S.BARKSKIN, "树皮术")
spellNames.NS = spellName(S.NS, "自然迅捷")
spellNames.TRANQ = spellName(S.TRANQ, "宁静")

local units = {"player"}
for i = 1, 4 do
table.insert(units, "party" .. i)
end

for i = 1, (C.healerSupport40Battleground and 40 or 25) do
table.insert(units, "raid" .. i)
end

local initializedId = 8080000
local actionIds = {}
local actionList = {}
local recent = {}

--[2026-11-05 技能自动释放开关(治疗专精): 本APL的行ID是"单位宏"合成ID(8080001起), 与真实技能ID
-- 不同域, Executor那套按真实ID的CD屏蔽匹配不到它们(也不能匹配, 否则spellReady会整体判死).
-- 这里在"取行动行"这一层按行ID过滤: 该行被关闭就返回nil, 由APL自身的次优分支接手(spellReady
-- 已同步按技能级屏蔽, 所以优先级链会自然落到下一个可用的治疗)]
local keyOfSpell = {}
local function keyOff(key)
local m = HGD_castOffMask
if not m or not key then return false end
--[actionIds[key] 对"单位宏"是多目标表, 对单行技能(激活/宁静等)是裸行ID数字, 两种都要判]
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
table.insert(actionList, {id, "macro", "/cast [@" .. unit .. ",help,nodead] " .. macroSpellName,
iconId or GetSpellTexture(spellId)})
end

table.insert(actionList, {S.REJUV, "spell", spellNames.REJUV, GetSpellTexture(S.REJUV)})

for _, unit in ipairs(units) do
addUnitMacro(SKey.REJUV, S.REJUV, spellNames.REJUV, unit)
addUnitMacro(SKey.WG, S.WG, spellNames.WG, unit)
addUnitMacro(SKey.SM, S.SM, spellNames.SM, unit)
addUnitMacro(SKey.LB, S.LB, spellNames.LB, unit)
if C.replaceNourishWithHealingTouch then
addUnitMacro(SKey.HT, S.HT, spellNames.HT, unit)
else
addUnitMacro(SKey.NOURISH, S.NOURISH, spellNames.NOURISH, unit)
end
addUnitMacro(SKey.REGROWTH, S.REGROWTH, spellNames.REGROWTH, unit)
addUnitMacro(SKey.BARKSKIN, S.BARKSKIN, spellNames.BARKSKIN, unit)
end

addUnitMacro(SKey.DISPEL, nil, "解除诅咒", "target", GetSpellTexture("解除诅咒"))
addUnitMacro(SKey.MANA, nil, "激活", "player", GetSpellTexture("激活"))
addUnitMacro(SKey.NS, S.NS, spellNames.NS, "player", GetSpellTexture(S.NS))
--[2026-11-04 治疗坦克改造: 野性印记供准备阶段(Prep)补齐]
actionIds.MOTW = initializedId + (#actionList + 1)
table.insert(actionList, {actionIds.MOTW, "macro", "/cast 野性印记", GetSpellTexture("野性印记")})
--[2026-11-04 清单对齐: 宁静宏条目(自身引导技能, 无需单位宏, 仿MOTW写法)]
actionIds.TRANQ = initializedId + (#actionList + 1)
table.insert(actionList, {actionIds.TRANQ, "macro", "/cast [nochanneling] 宁静", GetSpellTexture(48447)})

actionIds.NOOP = initializedId + 200000
table.insert(actionList, {actionIds.NOOP, "macro", "/stopmacro", GetSpellTexture(33883)})

--[2026-11-02 修复: 原macro类型"/cast 生命之树"被Executor.injectActionList转为spell类型时
-- 保留"/cast "前缀→SetAttribute("spell","/cast 生命之树")无效→树形态永不切换→全程NOOP。
-- 改为直接spell类型(同猫德768写法), 使spell属性为纯技能名]
actionIds.TREEFORM = 33891
table.insert(actionList, {actionIds.TREEFORM, "spell", GetSpellInfo(33891) or "生命之树", GetSpellTexture(33891)})

local function hasBuff(unit, spellId, fallbackName, isFromPlayer)
local expectedName = GetSpellInfo(spellId) or fallbackName
if not expectedName or expectedName == "" then
return false
end
local hasBuff = false
if isFromPlayer then
hasBuff = HGD_GetUnitBuff(unit, expectedName, "PLAYER") ~= nil
else
hasBuff = HGD_GetUnitBuff(unit, expectedName) ~= nil
end
return hasBuff
end

local function hasDebuff(unit, spellId, fallbackName, isFromPlayer)
local expectedName = GetSpellInfo(spellId) or fallbackName
if not expectedName or expectedName == "" then
return false
end
local hasDebuff = false
if isFromPlayer then
hasDebuff = HGD_GetUnitDebuff(unit, expectedName, "PLAYER") ~= nil
else
hasDebuff = HGD_GetUnitDebuff(unit, expectedName) ~= nil
end
return hasDebuff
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

local function unitHasTOCDebuff(unit)
if C.supportSpecialDebuff == false then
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

local function unitHasIncinerateFleshDebuff(unit)
return hasDebuff(unit, 66237, "血肉成灰", false)
end

local function getUnitRoleType(unit, maxUnit, unitHealthMax)
local _, class = UnitClass(unit)
local powerType = UnitPowerType(unit)
if unit == maxUnit then
return "TANK"
end

if HGD_GetUnitBuff(unit, "真言术：韧") or HGD_GetUnitBuff(unit, "坚韧祷言") or
HGD_GetUnitBuff(unit, "命令怒吼") then
if unitHealthMax > C.tankHealth * 1.1 then
return "TANK"
end
else
if unitHealthMax > C.tankHealth then
return "TANK"
end
end

local Role = "RANGE"

if class == "WARRIOR" or class == "ROGUE" or class == "DEATHKNIGHT" then
Role = "MELEE"
elseif class == "PALADIN" then

if UnitPowerMax(unit, 0) < 15000 then
Role = "MELEE"
end
elseif class == "SHAMAN" then

if HGD_GetUnitBuff(unit, 49281) then
Role = "MELEE"
end
elseif class == "DRUID" then

if powerType == 3 then
Role = "MELEE"
elseif powerType == 1 then
Role = "TANK"
end
end
return Role
end

local function calcUnitHealthDiff(unit, unitHealthMax)
if not UnitExists(unit) then
return 0
end
local unitHealthDiff = unitHealthMax - UnitHealth(unit)
local unitName = UnitName(unit) or ""

local Ex = HuaGuDuo and HuaGuDuo.Executor
local lcNour = Ex and Ex.lastCastFresh and Ex.lastCastFresh(ShioriDruidLastCastUnits, "LastCastNourishUnit")
if lcNour and (unit == lcNour or unitName == lcNour) then
unitHealthDiff = unitHealthDiff - C.nourishHealthAdd
end
local lcReg = Ex and Ex.lastCastFresh and Ex.lastCastFresh(ShioriDruidLastCastUnits, "LastCastRegrowthUnit")
if lcReg and (unit == lcReg or unitName == lcReg) then
unitHealthDiff = unitHealthDiff - C.regrowthHealthAdd
end
if unitHealthDiff <= 0 then
return 0
end
return unitHealthDiff
end

local function wildGrowthUsable(unitHealthDiff)
--[2026-11-05 技能自动释放开关: 野性成长被关闭时该分支直接不可用(部分调用点没有spellReady兜底)]
if keyOff(SKey.WG) then return false end
return unitHealthDiff >= C.wildGrowthHealthDiff
end

local function barkskinUsable(unit, unitHealthMax, unitHealthDiff)

if C.autoBarkskin == false then return false end
if keyOff(SKey.BARKSKIN) then return false end
if (not unitHealthMax or unitHealthMax <= 0) or C.autoBarkskinHealthPercent == nil or C.autoBarkskinHealthPercent <= 0 then
return false
end
local unitHealthPercent = (unitHealthMax - unitHealthDiff) / unitHealthMax * 100
return spellReady(S.BARKSKIN) and unitHealthPercent <= C.autoBarkskinHealthPercent
end

local function swiftmendUsable(unit, unitHealthDiff)

if keyOff(SKey.SM) then return false end
local hasRejuvenationOrRegrowth = hasBuff(unit, S.REJUV, "回春术", false) or hasBuff(unit, S.REGROWTH, "愈合", false)
return hasRejuvenationOrRegrowth and unitHealthDiff >= C.swiftmendHealthDiff
end

local function rejuvenationOrLifebloomUsable(unit, forceUseLifebloom)
forceUseLifebloom = forceUseLifebloom or false
local needReplace = C.replaceRejuvenationWithLifebloom or forceUseLifebloom
--[2026-11-05 技能自动释放开关: 回春术/生命绽放被关闭时该分支不可用, 让优先级链落到下一个治疗]
if keyOff(needReplace and SKey.LB or SKey.REJUV) then return false end
local castId = needReplace and S.LB or S.REJUV
local castName = needReplace and "生命绽放" or "回春术"
local hasPlayerRejuvenationOrLifebloom = hasBuff(unit, castId, castName, C.onlyCheckSelfHot)
return not hasPlayerRejuvenationOrLifebloom
end

local function checkUnitHasPowerWordShield(unit)
local hasBuff = false
if C.ignorePowerWordShield then
hasBuff = false
else
hasBuff = HGD_GetUnitBuff(unit, "真言术：盾") ~= nil
end
return hasBuff
end

local function nourishOrHealingTouchUsable(unitHealthDiff)
--[2026-11-05 技能自动释放开关: 滋养/治疗之触被关闭时该分支不可用(两者按配置二选一)]
if keyOff(C.replaceNourishWithHealingTouch and SKey.HT or SKey.NOURISH) then return false end
return unitHealthDiff >= C.nourishHealthDiff
end

local function regrowthUsable(unit, unitHealthDiff)
if keyOff(SKey.REGROWTH) then return false end
local hasPlayerRegrowth = hasBuff(unit, S.REGROWTH, "愈合", C.onlyCheckSelfHot)
return not hasPlayerRegrowth and unitHealthDiff >= C.regrowthHealthDiff

end
--[2026-11-05 技能自动释放开关(治疗专精): 本APL的行ID是"单位宏"合成ID, 与真实技能ID不同域,
-- Executor按真实ID的CD屏蔽匹配不到(也不能匹配, 否则spellReady会整体判死).
-- 改在"取行动行"这层按行ID过滤: 命中返回nil, 调用方自然落到次优治疗]
local HEAL_KEYS = { REJUV=true, LB=true, REGROWTH=true, NOURISH=true, HT=true, WG=true, SM=true }
local function doFinalCheck(unit, spellKey)
if unit == "" or spellKey == "" then
return action("NOOP")
end
--[选中的技能被关闭时: 治疗技能落NOOP待机(上面的usable门已让优先级链先跳到次优治疗);
-- 非治疗技能(激活/自然迅捷/解除诅咒)被关闭则返回nil, 让调用方继续走正常循环;
-- 未关闭任何技能时走原路径逐字不变]
if keyOff(spellKey) then
if not HEAL_KEYS[spellKey] then return nil end
return action("NOOP")
end
return action(spellKey, unit)
end

local function cdReady(name)
local s, d = GetSpellCooldown(name)
return (not d or d <= 0) or (GetTime() >= (s or 0) + d)
end

--[2026-11-02 奶德蓝量管理: 滋养(14%)/野性成长(18%)为高耗蓝技能,
-- 蓝量低于阈值时跳过, 维持回春/生命绽放等低耗HOT, 避免OOM空转]
local function manaPercent()
local mpMax = UnitPowerMax("player", 0)
if not mpMax or mpMax <= 0 then return 100 end
return UnitPower("player", 0) / mpMax * 100
end
local LOW_MANA = 25  -- 低于25%蓝量时跳过滋养/野性成长

local function supportRelease()

-- 激活: 法力低于阈值时回蓝(奶德核心回蓝手段)
if C.autoMana and C.autoManaPercent > 0 and cdReady("激活") then
local mpMax = UnitPowerMax("player", 0)
if mpMax > 0 and (UnitPower("player", 0) / mpMax * 100) <= C.autoManaPercent then
return doFinalCheck("player", SKey.MANA)
end
end

-- 自然迅捷: 紧急情况下使下一个自然法术瞬发(配合滋养/愈合急救)
if C.autoNaturesSwiftness and cdReady("自然迅捷") and spellReady(S.NS) then
for _, unit in ipairs(units) do
if UnitExists(unit) and not UnitIsDeadOrGhost(unit) and UnitIsFriend("player", unit) then
local mhp = UnitHealthMax(unit)
if mhp > 0 then
local p = UnitHealth(unit) / mhp * 100
if p <= C.naturesSwiftnessHealthPercent then
return doFinalCheck("player", SKey.NS)
end
end
end
end
end

if C.autoDispel and cdReady("解除诅咒") and UnitExists("target")
and UnitCanAssist("player", "target") and Engine.hasDispellableDebuff("target", {"Curse"}) then
return doFinalCheck("target", SKey.DISPEL)
end
return nil
end

local function runSolo()
local sr = supportRelease()
if sr then return sr end
local unit = "player"
if not inRange(unit, S.REJUV) then
return action("NOOP")
end
local spellKey = ""
local unitHealthMax = UnitHealthMax(unit)
local unitHealthDiff = calcUnitHealthDiff(unit, unitHealthMax)

if spellReady(S.SM) and swiftmendUsable(unit, unitHealthDiff) then
spellKey = SKey.SM
elseif barkskinUsable(unit, unitHealthMax, unitHealthDiff) then
spellKey = SKey.BARKSKIN
elseif spellReady(S.WG) and manaPercent() > LOW_MANA and wildGrowthUsable(unitHealthDiff) then
spellKey = SKey.WG
elseif rejuvenationOrLifebloomUsable(unit) then
spellKey = C.replaceRejuvenationWithLifebloom and SKey.LB or SKey.REJUV
elseif not isMoving() and manaPercent() > LOW_MANA and nourishOrHealingTouchUsable(unitHealthDiff) then
spellKey = C.replaceNourishWithHealingTouch and SKey.HT or SKey.NOURISH
elseif not isMoving() and regrowthUsable(unit, unitHealthDiff) then
spellKey = SKey.REGROWTH
else
spellKey = ""
end
local playerHasClearcastingBuff = HGD_GetUnitBuff("player", 16870) ~= nil
if playerHasClearcastingBuff and C.autoReplaceRejuvenationWithLifebloomWhenPlayerHasClearcastingBuff and spellKey ~=
SKey.LB then
if spellKey == SKey.REJUV then
spellKey = SKey.LB
elseif spellKey == "" then
spellKey = SKey.LB
end
end
return doFinalCheck(unit, spellKey)
end

local function runParty()
local sr = supportRelease()
if sr then return sr end

local maxPartyHealthPlayerUnit = ""
local maxParthHealthPlayerHealth = 0
local meleeUnit = ""
local tank1Unit = ""
local unitToCast = ""
local spellKey = ""
local inRangeUnitList = {}
local unitHealthMaxMap = {}
local unitHealthDiffMap = {}
local maxHealthDiffOfWildGrowthUsableUnit = ""
local maxHealthDiffOfWildGrowthUsable = 0
local maxHealthDiffOfRejuvenationOrLifebloomUsableUnit = ""
local maxHealthDiffOfRejuvenationOrLifebloomUsable = 0

for i = 1, 5 do
local unit = i == 1 and "player" or "party" .. (i - 1)
if UnitExists(unit) then
local unitHealthMax = UnitHealthMax(unit)
if maxParthHealthPlayerHealth < unitHealthMax then
maxParthHealthPlayerHealth = unitHealthMax
maxPartyHealthPlayerUnit = unit
end
if inRange(unit, S.REJUV) then

if not Engine.isTargetBeingHealed(UnitGUID(unit)) then
table.insert(inRangeUnitList, unit)
unitHealthMaxMap[unit] = unitHealthMax
unitHealthDiffMap[unit] = calcUnitHealthDiff(unit, unitHealthMax)
end
end
end
end
for _, unit in ipairs(inRangeUnitList) do
if meleeUnit == "" or tank1Unit == "" then
local unitRole = getUnitRoleType(unit, maxPartyHealthPlayerUnit, unitHealthMaxMap[unit])
if unitRole == "MELEE" then
meleeUnit = unit
elseif unitRole == "TANK" then
tank1Unit = unit
end
end
local unitHealthDiff = unitHealthDiffMap[unit]
if unitHealthDiff then
if spellReady(S.SM) and swiftmendUsable(unit, unitHealthDiff) then
unitToCast = unit
spellKey = SKey.SM
break
end
if unitHealthMaxMap[unit] and barkskinUsable(unit, unitHealthMaxMap[unit], unitHealthDiff) then
unitToCast = unit
spellKey = SKey.BARKSKIN
break
end
if wildGrowthUsable(unitHealthDiff) and maxHealthDiffOfWildGrowthUsable < unitHealthDiff then
maxHealthDiffOfWildGrowthUsable = unitHealthDiff
maxHealthDiffOfWildGrowthUsableUnit = unit
end
if rejuvenationOrLifebloomUsable(unit) and maxHealthDiffOfRejuvenationOrLifebloomUsable < unitHealthDiff then
maxHealthDiffOfRejuvenationOrLifebloomUsable = unitHealthDiff
maxHealthDiffOfRejuvenationOrLifebloomUsableUnit = unit
end
end
end

if spellKey == "" then
if spellReady(S.WG) and manaPercent() > LOW_MANA then
if tank1Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank1Unit]
if unitHealthDiff and wildGrowthUsable(unitHealthDiff) then
unitToCast = tank1Unit
spellKey = SKey.WG
end
end
if spellKey == "" and meleeUnit ~= "" then
local unitHealthDiff = unitHealthDiffMap[meleeUnit]
if unitHealthDiff and wildGrowthUsable(unitHealthDiff) then
unitToCast = meleeUnit
spellKey = SKey.WG
end
end
if spellKey == "" and maxHealthDiffOfWildGrowthUsableUnit ~= "" then
unitToCast = maxHealthDiffOfWildGrowthUsableUnit
spellKey = SKey.WG
end
if spellKey == "" and unitHealthDiffMap["player"] and wildGrowthUsable(unitHealthDiffMap["player"]) then
unitToCast = "player"
spellKey = SKey.WG
end
end

end

if spellKey == "" and not isMoving() and tank1Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank1Unit]
if unitHealthDiff and regrowthUsable(tank1Unit, unitHealthDiff) then
unitToCast = tank1Unit
spellKey = SKey.REGROWTH
end
end

--[2026-11-02 奶德核心优先级修正: 坦克HOT维护(回春/生命绽放)先于滋养直疗。
-- 奶德靠HOT持续回血, 滋养应在HOT已挂的前提下作为填充(且享受HOT加成),
-- 旧逻辑滋养在前导致坦克无HOT时仍被刷滋养→过量且蓝耗崩(实测160次滋养推荐139次power fizzle)]
if spellKey == "" and tank1Unit ~= "" then
if rejuvenationOrLifebloomUsable(tank1Unit) and not checkUnitHasPowerWordShield(tank1Unit) then
unitToCast = tank1Unit
spellKey = C.replaceRejuvenationWithLifebloom and SKey.LB or SKey.REJUV
end
end

-- 滋养: 仅在蓝量充足且目标已有HOT(滋养吃HOT加成)时使用, 避免低蓝空刷
if spellKey == "" and not isMoving() and manaPercent() > LOW_MANA then
for _, unit in ipairs(inRangeUnitList) do
local unitHealthDiff = unitHealthDiffMap[unit]
if unitHealthDiff and nourishOrHealingTouchUsable(unitHealthDiff)
and (hasBuff(unit, S.REJUV, "回春术", false) or hasBuff(unit, S.LB, "生命绽放", false)) then
unitToCast = unit
spellKey = C.replaceNourishWithHealingTouch and SKey.HT or SKey.NOURISH
break
end
end
end

if spellKey == "" and maxHealthDiffOfRejuvenationOrLifebloomUsableUnit ~= "" then
unitToCast = maxHealthDiffOfRejuvenationOrLifebloomUsableUnit
spellKey = C.replaceRejuvenationWithLifebloom and SKey.LB or SKey.REJUV
end

if spellKey == "" then
for unit, unitHealthDiff in pairs(unitHealthDiffMap) do
if rejuvenationOrLifebloomUsable(unit) then
unitToCast = unit
spellKey = C.replaceRejuvenationWithLifebloom and SKey.LB or SKey.REJUV
break
end
end
end
local playerHasClearcastingBuff = HGD_GetUnitBuff("player", 16870) ~= nil
if playerHasClearcastingBuff and C.autoReplaceRejuvenationWithLifebloomWhenPlayerHasClearcastingBuff and spellKey ~=
SKey.LB then
if spellKey == SKey.REJUV then
spellKey = SKey.LB
elseif spellKey == "" then
if tank1Unit ~= "" then
if rejuvenationOrLifebloomUsable(tank1Unit, true) then
unitToCast = tank1Unit
spellKey = SKey.LB
end
end
if spellKey == "" and meleeUnit ~= "" then
if rejuvenationOrLifebloomUsable(meleeUnit, true) then
unitToCast = meleeUnit
spellKey = SKey.LB
end
end
if spellKey == "" then
unitToCast = "player"
spellKey = SKey.LB
end
end
end

return doFinalCheck(unitToCast, spellKey)
end

local function runRaid()
local sr = supportRelease()
if sr then return sr end
local selfInRaidUnit = ""
local maxRaidHealthPlayerUnit = ""
local maxRaidHealthPlayerHealth = 0
local unitToCast = ""
local spellKey = ""
local inRangeUnitList = {}
local unitHealthMaxMap = {}
local unitHealthDiffMap = {}
local tank1Unit = ""
local tank2Unit = ""
local tank3Unit = ""
local meleeUnit = ""
local maxHealthDiffOfWildGrowthUsableUnit = ""
local maxHealthDiffOfWildGrowthUsable = 0
--[2026-11-04 清单对齐: 记录最受伤近战单位, 野性成长优先近战聚集定位]
local maxHealthDiffOfWildGrowthUsableMeleeUnit = ""
local maxHealthDiffOfWildGrowthUsableMelee = 0
local maxHealthDiffOfNourishOrHealingTouchUsableUnit = ""
local maxHealthDiffOfNourishOrHealingTouchUsable = 0
local maxHealthDiffOfRejuvenationOrLifebloomUsableOnlyAboveZeroWithoutPowerWordShieldCheckUnit = ""
local maxHealthDiffOfRejuvenationOrLifebloomUsableOnlyAboveZeroWithoutPowerWordShieldCheck = 0
local firstRejuvenationOrLifebloomUsableContainZeroWithPowerWordShieldCheckUnit = ""

for i = 1, (C.healerSupport40Battleground and 40 or 25) do
local unit = "raid" .. i
if UnitExists(unit) then
local unitHealthMax = UnitHealthMax(unit)
if maxRaidHealthPlayerHealth < unitHealthMax then
maxRaidHealthPlayerHealth = unitHealthMax
maxRaidHealthPlayerUnit = unit
end

if inRange(unit, S.REJUV) then

if not Engine.isTargetBeingHealed(UnitGUID(unit)) then
table.insert(inRangeUnitList, unit)
local unitHealthDiff = calcUnitHealthDiff(unit, unitHealthMax)
unitHealthMaxMap[unit] = unitHealthMax
unitHealthDiffMap[unit] = unitHealthDiff
if selfInRaidUnit == "" and UnitIsUnit(unit, "player") then
selfInRaidUnit = unit
end
if wildGrowthUsable(unitHealthDiff) then
if maxHealthDiffOfWildGrowthUsable < unitHealthDiff then
maxHealthDiffOfWildGrowthUsable = unitHealthDiff
maxHealthDiffOfWildGrowthUsableUnit = unit
end
--[2026-11-04 清单对齐: 同步记录近战中最受伤者供野性成长聚集定位]
if getUnitRoleType(unit, maxRaidHealthPlayerUnit, unitHealthMax) == "MELEE"
and maxHealthDiffOfWildGrowthUsableMelee < unitHealthDiff then
maxHealthDiffOfWildGrowthUsableMelee = unitHealthDiff
maxHealthDiffOfWildGrowthUsableMeleeUnit = unit
end
end
if nourishOrHealingTouchUsable(unitHealthDiff) then
if maxHealthDiffOfNourishOrHealingTouchUsable < unitHealthDiff then
maxHealthDiffOfNourishOrHealingTouchUsable = unitHealthDiff
maxHealthDiffOfNourishOrHealingTouchUsableUnit = unit
end
end
if rejuvenationOrLifebloomUsable(unit) then
if maxHealthDiffOfRejuvenationOrLifebloomUsableOnlyAboveZeroWithoutPowerWordShieldCheck <
unitHealthDiff then
maxHealthDiffOfRejuvenationOrLifebloomUsableOnlyAboveZeroWithoutPowerWordShieldCheck =
unitHealthDiff
maxHealthDiffOfRejuvenationOrLifebloomUsableOnlyAboveZeroWithoutPowerWordShieldCheckUnit = unit
end
end

if rejuvenationOrLifebloomUsable(unit) and not checkUnitHasPowerWordShield(unit) and
firstRejuvenationOrLifebloomUsableContainZeroWithPowerWordShieldCheckUnit == "" then
firstRejuvenationOrLifebloomUsableContainZeroWithPowerWordShieldCheckUnit = unit
end
end
end
end
end

-- [专家级奶德AOE判定] 野性成长是奶德核心团抬(瞬发, 8sCD, 最多治疗5人).
--[2026-11-04 清单对齐: 触发阈值3→5人; 目标优先近战聚集单位, 无可用近战回退最受伤目标]
local injuredCount = 0
for _, unit in ipairs(inRangeUnitList) do
local diff = unitHealthDiffMap[unit] or 0
local mhp = unitHealthMaxMap[unit] or 1
if mhp > 0 and (diff / mhp) > 0.2 then injuredCount = injuredCount + 1 end
end
if injuredCount >= C.wildGrowthInjuredCount and spellReady(S.WG) and manaPercent() > LOW_MANA then
local wgTarget = maxHealthDiffOfWildGrowthUsableMeleeUnit
if wgTarget == "" then wgTarget = maxHealthDiffOfWildGrowthUsableUnit end
if wgTarget ~= "" then
return doFinalCheck(wgTarget, SKey.WG)
end
end

--[2026-11-04 清单对齐: 宁静团抬, 受伤≥5人且CD就绪且自身非移动时卡CD推荐(位于野性成长团刷之后/单点填充之前)]
if injuredCount >= 5 and not keyOff(SKey.TRANQ) and spellReady(S.TRANQ) and (not isMoving()) then
return action("TRANQ")
end

for _, unit in ipairs(inRangeUnitList) do
local unitHealthDiff = unitHealthDiffMap[unit]
if meleeUnit == "" or tank1Unit == "" or tank2Unit == "" or tank3Unit == "" then
local unitRole = getUnitRoleType(unit, maxRaidHealthPlayerUnit, unitHealthMaxMap[unit])
if meleeUnit == "" and unitRole == "MELEE" then
meleeUnit = unit
elseif unitRole == "TANK" then
if tank1Unit == "" then
tank1Unit = unit
elseif tank2Unit == "" then
tank2Unit = unit
elseif tank3Unit == "" then
tank3Unit = unit
end
end
end
if spellReady(S.SM) and swiftmendUsable(unit, unitHealthDiff) then
unitToCast = unit
spellKey = SKey.SM
break
end
if unitHealthMaxMap[unit] and barkskinUsable(unit, unitHealthMaxMap[unit], unitHealthDiff) then
unitToCast = unit
spellKey = SKey.BARKSKIN
break
end
end

if spellKey == "" and C.supportSpecialDebuff then
for _, unit in ipairs(inRangeUnitList) do
if unitHasIncinerateFleshDebuff(unit) then
unitToCast = unit
spellKey = C.replaceNourishWithHealingTouch and SKey.HT or SKey.NOURISH
break
end
end
end
if spellKey == "" and spellReady(S.WG) and manaPercent() > LOW_MANA then

if tank1Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank1Unit]
if unitHealthDiff and wildGrowthUsable(unitHealthDiff) then
unitToCast = tank1Unit
spellKey = SKey.WG
end
end
if spellKey == "" and tank2Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank2Unit]
if unitHealthDiff and wildGrowthUsable(unitHealthDiff) then
unitToCast = tank2Unit
spellKey = SKey.WG
end
end
if spellKey == "" and tank3Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank3Unit]
if unitHealthDiff and wildGrowthUsable(unitHealthDiff) then
unitToCast = tank3Unit
spellKey = SKey.WG
end
end
if spellKey == "" and meleeUnit ~= "" then
local unitHealthDiff = unitHealthDiffMap[meleeUnit]
if unitHealthDiff and wildGrowthUsable(unitHealthDiff) then
unitToCast = meleeUnit
spellKey = SKey.WG
end
end
if spellKey == "" then
if maxHealthDiffOfWildGrowthUsableUnit ~= "" then
unitToCast = maxHealthDiffOfWildGrowthUsableUnit
spellKey = SKey.WG
end
end
if spellKey == "" and selfInRaidUnit ~= "" and unitHealthDiffMap[selfInRaidUnit] and
wildGrowthUsable(unitHealthDiffMap[selfInRaidUnit]) then
unitToCast = selfInRaidUnit
spellKey = SKey.WG
end
end

if spellKey == "" then
if tank1Unit ~= "" then
if rejuvenationOrLifebloomUsable(tank1Unit) and not checkUnitHasPowerWordShield(tank1Unit) then
unitToCast = tank1Unit
spellKey = C.replaceRejuvenationWithLifebloom and SKey.LB or SKey.REJUV
end
end
if spellKey == "" and tank2Unit ~= "" then
if rejuvenationOrLifebloomUsable(tank2Unit) and not checkUnitHasPowerWordShield(tank2Unit) then
unitToCast = tank2Unit
spellKey = C.replaceRejuvenationWithLifebloom and SKey.LB or SKey.REJUV
end
end
if spellKey == "" and tank3Unit ~= "" then
if rejuvenationOrLifebloomUsable(tank3Unit) and not checkUnitHasPowerWordShield(tank3Unit) then
unitToCast = tank3Unit
spellKey = C.replaceRejuvenationWithLifebloom and SKey.LB or SKey.REJUV
end
end

end

if spellKey == "" and not isMoving() then
if tank1Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank1Unit]
if unitHealthDiff and regrowthUsable(tank1Unit, unitHealthDiff) then
unitToCast = tank1Unit
spellKey = SKey.REGROWTH
end
end
if spellKey == "" and tank2Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank2Unit]
if unitHealthDiff and regrowthUsable(tank2Unit, unitHealthDiff) then
unitToCast = tank2Unit
spellKey = SKey.REGROWTH
end
end
if spellKey == "" and tank3Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank3Unit]
if unitHealthDiff and regrowthUsable(tank3Unit, unitHealthDiff) then
unitToCast = tank3Unit
spellKey = SKey.REGROWTH
end
end
end

if spellKey == "" and not isMoving() and manaPercent() > LOW_MANA then

if tank1Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank1Unit]
if nourishOrHealingTouchUsable(unitHealthDiff)
and (hasBuff(tank1Unit, S.REJUV, "回春术", false) or hasBuff(tank1Unit, S.LB, "生命绽放", false)) then
unitToCast = tank1Unit
spellKey = C.replaceNourishWithHealingTouch and SKey.HT or SKey.NOURISH
end
end
if spellKey == "" and tank2Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank2Unit]
if nourishOrHealingTouchUsable(unitHealthDiff)
and (hasBuff(tank2Unit, S.REJUV, "回春术", false) or hasBuff(tank2Unit, S.LB, "生命绽放", false)) then
unitToCast = tank2Unit
spellKey = C.replaceNourishWithHealingTouch and SKey.HT or SKey.NOURISH
end
end
if spellKey == "" and tank3Unit ~= "" then
local unitHealthDiff = unitHealthDiffMap[tank3Unit]
if nourishOrHealingTouchUsable(unitHealthDiff)
and (hasBuff(tank3Unit, S.REJUV, "回春术", false) or hasBuff(tank3Unit, S.LB, "生命绽放", false)) then
unitToCast = tank3Unit
spellKey = C.replaceNourishWithHealingTouch and SKey.HT or SKey.NOURISH
end
end

if spellKey == "" and maxHealthDiffOfNourishOrHealingTouchUsableUnit ~= "" then
local munit = maxHealthDiffOfNourishOrHealingTouchUsableUnit
if hasBuff(munit, S.REJUV, "回春术", false) or hasBuff(munit, S.LB, "生命绽放", false) then
unitToCast = munit
spellKey = C.replaceNourishWithHealingTouch and SKey.HT or SKey.NOURISH
end
end
end
if spellKey == "" and maxHealthDiffOfRejuvenationOrLifebloomUsableOnlyAboveZeroWithoutPowerWordShieldCheckUnit ~= "" then
spellKey = C.replaceRejuvenationWithLifebloom and SKey.LB or SKey.REJUV
unitToCast = maxHealthDiffOfRejuvenationOrLifebloomUsableOnlyAboveZeroWithoutPowerWordShieldCheckUnit
end

if spellKey == "" and C.supportSpecialDebuff then
for unit, unitHealthDiff in pairs(unitHealthDiffMap) do
if unitHasTOCDebuff(unit) then
unitToCast = unit
spellKey = C.replaceNourishWithHealingTouch and SKey.HT or SKey.NOURISH
break
end
end
end
if spellKey == "" and firstRejuvenationOrLifebloomUsableContainZeroWithPowerWordShieldCheckUnit ~= "" then
unitToCast = firstRejuvenationOrLifebloomUsableContainZeroWithPowerWordShieldCheckUnit
spellKey = C.replaceRejuvenationWithLifebloom and SKey.LB or SKey.REJUV
end
local playerHasClearcastingBuff = HGD_GetUnitBuff("player", 16870) ~= nil
if playerHasClearcastingBuff and C.autoReplaceRejuvenationWithLifebloomWhenPlayerHasClearcastingBuff and spellKey ~=
SKey.LB then
if spellKey == SKey.REJUV then
spellKey = SKey.LB
elseif spellKey == "" then
if tank1Unit ~= "" then
if rejuvenationOrLifebloomUsable(tank1Unit, true) and not checkUnitHasPowerWordShield(tank1Unit) then
unitToCast = tank1Unit
spellKey = SKey.LB
end
end
if spellKey == "" and tank2Unit ~= "" then
if rejuvenationOrLifebloomUsable(tank2Unit, true) and not checkUnitHasPowerWordShield(tank2Unit) then
unitToCast = tank2Unit
spellKey = SKey.LB
end
end
if spellKey == "" and tank3Unit ~= "" then
if rejuvenationOrLifebloomUsable(tank3Unit, true) and not checkUnitHasPowerWordShield(tank3Unit) then
unitToCast = tank3Unit
spellKey = SKey.LB
end
end
if spellKey == "" and meleeUnit ~= "" then
if rejuvenationOrLifebloomUsable(meleeUnit, true) and not checkUnitHasPowerWordShield(meleeUnit) then
unitToCast = meleeUnit
spellKey = SKey.LB
end
end
if spellKey == "" and selfInRaidUnit ~= "" then
unitToCast = selfInRaidUnit
spellKey = SKey.LB
end

end
end

return doFinalCheck(unitToCast, spellKey)

end

local treeFormed = false
local lastTreeCastT = 0
local lastAnyCastT = 0
local notTreeCount = 0
do

local f = CreateFrame("Frame")
f:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
f:SetScript("OnEvent", function(self, event, ...)
lastAnyCastT = GetTime()
local tree = GetSpellInfo(33891) or "生命之树"
for i = 1, select("#", ...) do
local v = select(i, ...)
if (type(v) == "number" and v == 33891) or (type(v) == "string" and (v == tree or v:find("生命之树", 1, true))) then
treeFormed = true
lastTreeCastT = GetTime()
notTreeCount = 0
break
end
end
end)
end

local DRUID_TREE_FORM = 2
local DRUID_TREE_FORM_LEGACY = 5
local treeFormCache = false
do
local f = CreateFrame("Frame")
f:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
f:RegisterEvent("UPDATE_SHAPESHIFT_FORMS")
f:SetScript("OnEvent", function()
treeFormCache = (GetShapeshiftFormID() == DRUID_TREE_FORM) or (GetShapeshiftForm() == DRUID_TREE_FORM_LEGACY)
end)
treeFormCache = (GetShapeshiftFormID() == DRUID_TREE_FORM) or (GetShapeshiftForm() == DRUID_TREE_FORM_LEGACY)
end
local function isTreeForm()

if treeFormCache then return true end
if GetShapeshiftFormID() == DRUID_TREE_FORM then return true end
return GetShapeshiftForm() == DRUID_TREE_FORM_LEGACY
end

--[2026-11-04 治疗坦克改造: 奶德准备链. 治疗链无目标时补野性印记并给焦点挂回春]
local function prepManaPercent()
local mpMax = UnitPowerMax("player", 0)
if not mpMax or mpMax <= 0 then return 100 end
return UnitPower("player", 0) / mpMax * 100
end

local function prepRelease()
if C.enablePrepPhase == false then return nil end
if prepManaPercent() < (C.prepManaLimit or 30) then return nil end
if C.autoMarkOfTheWild and not keyOff("MOTW") and not hasBuff("player", 0, "野性印记", true) then
return action("MOTW")
end
if C.autoPrecastOnTank == false then return nil end
local rows = actionIds[SKey.REJUV]
local unit
if rows and rows["focus"] and UnitExists("focus") and UnitIsFriend("player", "focus") and not UnitIsDeadOrGhost("focus") then
unit = "focus"
else
local best, bestHp = nil, 0
for _, u in ipairs(units) do
if u ~= "player" and rows and rows[u] and UnitExists(u) and UnitIsFriend("player", u) and not UnitIsDeadOrGhost(u) then
local mhp = UnitHealthMax(u) or 0
if mhp > bestHp then bestHp = mhp; best = u end
end
end
unit = best
end
if not unit then return nil end
if not inRange(unit, S.REJUV) then return nil end
if not hasBuff(unit, S.REJUV, "回春术", true) and spellReady(S.REJUV) then
return action(SKey.REJUV, unit)
end
return nil
end

local function callbackHealer()
if select(2, UnitClass("player")) ~= "DRUID" then
return action("NOOP")
end

if not treeFormed then
if isTreeForm() then
treeFormed = true
else

return action("TREEFORM")
end
else
if isTreeForm() or (GetTime() - lastAnyCastT < 2) then
notTreeCount = 0
elseif GetTime() - lastTreeCastT < 1 then
notTreeCount = 0
else
notTreeCount = notTreeCount + 1
if notTreeCount >= 3 then
treeFormed = false

return action("TREEFORM")
end
end
end
local id
if not IsInGroup() then
id = runSolo()
elseif not IsInRaid() then
id = runParty()
else
id = runRaid()
end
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

HuaGuDuo.APL_RestoDruid = {
enabled = true,
ActionList = actionList,
Callback = APLCallback,
applyThresholds = applyThresholds,
Name = "恢复德鲁伊",
config = config,
Specials = {},
key = "DRUID:RESTORATION",
debug = function() return "恢复德鲁伊" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.RESTORATION = HuaGuDuo.APL_RestoDruid
return HuaGuDuo.APL_RestoDruid
