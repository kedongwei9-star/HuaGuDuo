--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_HolyPaladin then return HuaGuDuo.APL_HolyPaladin end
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
HL = 48782,
FOL = 48785,
BEACON = 53563,
HS = 48825,
AUTO_ATTACK = 6603,
GUARD = 633,
DISPEL = 4987,
MANA = 54428,
SACREDSHIELD = 53601,
AVENGINGWRATH = 31884,
HANDOFPROTECTION = 1022,
HANDOFSACRIFICE = 6940,
DIVINEPROTECTION = 498,
SEALOFLIGHT = 20165,
SEALOFRIGHTEOUSNESS = 20154,
--[2026-11-04 清单对齐: 审判ID(圣光审判), 供审判维持推荐]
JUDGEMENT = 20271,
}
local SKey = {
HL = "HL",
FOL = "FOL",
BEACON = "BEACON",
HS = "HS",
AUTO_ATTACK = "AUTO_ATTACK",
GUARD = "GUARD",
DISPEL = "DISPEL",
MANA = "MANA",
SACREDSHIELD = "SACREDSHIELD",
AVENGINGWRATH = "AVENGINGWRATH",
HANDOFPROTECTION = "HANDOFPROTECTION",
HANDOFSACRIFICE = "HANDOFSACRIFICE",
DIVINEPROTECTION = "DIVINEPROTECTION",
SEALOFLIGHT = "SEALOFLIGHT",
SEALOFRIGHTEOUSNESS = "SEALOFRIGHTEOUSNESS",
--[2026-11-04 清单对齐: 审判SKey]
JUDGEMENT = "JUDGEMENT",
}

--[2026-10-12 v2.3 神圣震击(6s CD瞬发)加入循环: 低等级角色兜底低rank ID]
if IsSpellKnown and not IsSpellKnown(S.HS) then
local hsRank = nil
for _, id in ipairs({ 48824, 33074, 27175, 20930, 20929, 20473 }) do
if IsSpellKnown(id) then hsRank = id break end
end
if hsRank then S.HS = hsRank end
end

local C = {
holyLightHealthDiff = 4000,
flashOfLightHealthDiff = 2000,
holyLightHealthAdd = 12000,
flashOfLightHealthAdd = 5000,
tankHealth = 40000,
enableFlashOfLight = false,
enablePreCast = true,
enableDebuffPlayerPreCast = true,
healerSupport40Battleground = true,
supportSpecialDebuff = false,
autoCastBeaconOfLightToFocus = true,
beaconOfLightEarlySecond = 1,

autoGuard = true,
autoGuardHealthPercent = 20,
autoDispel = false,
autoMana = true,
autoManaPercent = 30,
autoHolyShock = true,
autoSacredShield = true,
autoAvengingWrath = true,
avengingWrathHealthPercent = 60,
autoHandOfProtection = false,
handOfProtectionHealthPercent = 30,
autoDivineProtection = false,
divineProtectionHealthPercent = 40,
autoSealOfLight = true,
--[2026-11-04 治疗坦克改造: 准备阶段(Prep)配置. 无残血目标时先补维持项, 全部满足才落NOOP]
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
--[2026-11-04 治疗坦克改造: config与C同一张表, 面板开关/滑块写入apl.config后即时生效]
config = C

--[2026-10-08 v2.0 配置系统: 从SavedVariables读取血量阈值配置]
--[2026-10-21 修复: 本文件先于UI.lua加载, 加载期HuaGuDuoDB尚未由SavedVariables回填,
-- 原`local db = HuaGuDuoDB`恒捕获nil, `if db then`静默跳过, 阈值配置从未生效.
-- 改为applyThresholds函数(含圣闪/圣光差价钳制): 加载期尝试一次,
-- PLAYER_LOGIN时(SV已回填)再应用一次, 并挂载到APL表供UI滑块改动后即时回灌]
local function applyThresholds(db)
if type(db) == "table" and db.healThreshold_flash then
C.flashOfLightHealthDiff = db.healThreshold_flash * 100
end
if C.flashOfLightHealthDiff >= C.holyLightHealthDiff then
C.flashOfLightHealthDiff = C.holyLightHealthDiff / 2
end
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
local ShioriPaladinLastCastUnits = {
LastCastHolyLightUnitName = "",
LastCastFlashOfLightUnitName = ""
}

do
local regFrame = CreateFrame("Frame")
regFrame:RegisterEvent("PLAYER_LOGIN")
regFrame:SetScript("OnEvent", function(self)
self:UnregisterEvent("PLAYER_LOGIN")
local Ex = HuaGuDuo and HuaGuDuo.Executor
if Ex and Ex.registerLastCast then
Ex.registerLastCast(S.HL, ShioriPaladinLastCastUnits, "LastCastHolyLightUnitName")
Ex.registerLastCast(S.FOL, ShioriPaladinLastCastUnits, "LastCastFlashOfLightUnitName")
end
end)
end

local spellNames = {}

spellNames.HL = spellName(S.HL, "圣光术")
spellNames.FOL = spellName(S.FOL, "圣光闪现")
spellNames.BEACON = spellName(S.BEACON, "圣光道标")
spellNames.HS = spellName(S.HS, "神圣震击")
spellNames.AUTO_ATTACK = spellName(S.AUTO_ATTACK, "攻击")

local units = {"player", "focus"}
for i = 1, 4 do
table.insert(units, "party" .. i)
end
for i = 1, (C.healerSupport40Battleground and 40 or 25) do
table.insert(units, "raid" .. i)
end

local initializedId = 8380000
local actionIds = {}
local actionList = {}

--[2026-11-05 技能自动释放开关(治疗专精): 本APL的行ID是"单位宏"合成ID(8380001起), 与真实技能ID
-- 不同域, Executor那套按真实ID的CD屏蔽匹配不到它们(也不能匹配, 否则spellReady会整体判死).
-- 这里在"取行动行"这一层按行ID过滤: 该行被关闭就返回nil, 由APL自身的次优分支接手(spellReady
-- 已同步按技能级屏蔽, 所以优先级链会自然落到下一个可用的治疗)]
local keyOfSpell = {}
local function keyOff(key)
local m = HGD_castOffMask
if not m or not key then return false end
--[actionIds[key] 对"单位宏"是多目标表, 对单行技能(审判等)是裸行ID数字, 两种都要判]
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

if key == SKey.BEACON and unit == "focus" then
macroText = "/startattack\\n/cast [@focus,help,nodead] " .. macroSpellName
else
macroText = "/startattack\\n/cast [@" .. unit .. ",help,nodead] " .. macroSpellName
end

table.insert(actionList, {id, "macro", macroText, iconId or GetSpellTexture(spellId)})
end

for _, unit in ipairs(units) do
addUnitMacro(SKey.HL, S.HL, spellNames.HL, unit)
addUnitMacro(SKey.FOL, S.FOL, spellNames.FOL, unit)
addUnitMacro(SKey.BEACON, S.BEACON, spellNames.BEACON, unit)
addUnitMacro(SKey.HS, S.HS, spellNames.HS, unit)
addUnitMacro(SKey.SACREDSHIELD, S.SACREDSHIELD, "圣洁护盾", unit)
end

addUnitMacro(SKey.GUARD, S.GUARD, "圣疗术", "player", GetSpellTexture("圣疗术"))
addUnitMacro(SKey.DISPEL, S.DISPEL, "清洁术", "target", GetSpellTexture("清洁术"))
addUnitMacro(SKey.MANA, S.MANA, "神圣恳求", "player", GetSpellTexture("神圣恳求"))
addUnitMacro(SKey.AVENGINGWRATH, S.AVENGINGWRATH, "复仇之怒", "player", GetSpellTexture("复仇之怒"))
addUnitMacro(SKey.HANDOFPROTECTION, S.HANDOFPROTECTION, "保护之手", "target", GetSpellTexture("保护之手"))
addUnitMacro(SKey.HANDOFSACRIFICE, S.HANDOFSACRIFICE, "牺牲之手", "target", GetSpellTexture("牺牲之手"))
addUnitMacro(SKey.DIVINEPROTECTION, S.DIVINEPROTECTION, "圣佑术", "player", GetSpellTexture("圣佑术"))
addUnitMacro(SKey.SEALOFLIGHT, S.SEALOFLIGHT, "光明圣印", "player", GetSpellTexture("光明圣印"))
--[2026-11-04 清单对齐: 审判宏条目(敌对目标harm宏), 供supportRelease审判维持推荐]
actionIds[SKey.JUDGEMENT] = { target = initializedId + (#actionList + 1) }
table.insert(actionList, { actionIds[SKey.JUDGEMENT].target, "macro", "/startattack\\n/cast [@target,harm,nodead] 圣光审判", GetSpellTexture(S.JUDGEMENT) })

actionIds.NOOP = initializedId + 200000
table.insert(actionList, {actionIds.NOOP, "macro", "/stopmacro\\n/startattack", GetSpellTexture(S.AUTO_ATTACK)})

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
return C.supportSpecialDebuff and hasDebuff(unit, 66237, "血肉成灰", false)
end

local function unitHasBeaconOfLightFromPlayer(unit)
return hasBuff(unit, 53563, "圣光道标", true)
end

local function getUnitRoleType(unit, maxUnit)
local _, class = UnitClass(unit)
local powerType = UnitPowerType(unit)
if unit == maxUnit then
return "TANK"
end

if HGD_GetUnitBuff(unit, "真言术：韧") or HGD_GetUnitBuff(unit, "坚韧祷言") or
HGD_GetUnitBuff(unit, "命令怒吼") then
if UnitHealthMax(unit) > C.tankHealth * 1.1 then
return "TANK"
end
else
if UnitHealthMax(unit) > C.tankHealth then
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

local function calcUnitHealthDiff(unit)
if not UnitExists(unit) then
return 0
end
local unitHealthDiff = UnitHealthMax(unit) - UnitHealth(unit)
local unitName = UnitName(unit) or ""

local Ex = HuaGuDuo and HuaGuDuo.Executor
local lcHL = Ex and Ex.lastCastFresh and Ex.lastCastFresh(ShioriPaladinLastCastUnits, "LastCastHolyLightUnitName")
if lcHL and (unit == lcHL or unitName == lcHL) then
unitHealthDiff = unitHealthDiff - C.holyLightHealthAdd
end
local lcFOL = Ex and Ex.lastCastFresh and Ex.lastCastFresh(ShioriPaladinLastCastUnits, "LastCastFlashOfLightUnitName")
if lcFOL and (unit == lcFOL or unitName == lcFOL) then
unitHealthDiff = unitHealthDiff - C.flashOfLightHealthAdd
end
if unitHealthDiff <= 0 then
return 0
end
return unitHealthDiff
end

local function holyLightUsable(unit, unitHealthDiff)
--[2026-11-05 技能自动释放开关: 圣光术被关闭时该分支不可用, 优先级链落到圣光闪现/神圣震击]
if keyOff(SKey.HL) then return false end
return unitHealthDiff >= C.holyLightHealthDiff and not isMoving()
end

local function flashOfLightUsable(unit, unitHealthDiff, directCheckAtLeastOneBloodCutDown)
--[2026-11-05 技能自动释放开关: 圣光闪现被关闭时该分支不可用]
if keyOff(SKey.FOL) then return false end
directCheckAtLeastOneBloodCutDown = directCheckAtLeastOneBloodCutDown or false
if directCheckAtLeastOneBloodCutDown then
return unitHealthDiff >= 1 and not isMoving()
end
return unitHealthDiff >= C.flashOfLightHealthDiff and not isMoving()
end

local function beaconOfLightToFocusUsable(beaconOfLightBuffFromPlayerUnit)
if not C.autoCastBeaconOfLightToFocus then
return false
end

if beaconOfLightBuffFromPlayerUnit ~= "" then
if C.beaconOfLightEarlySecond == 0 then
return false
end
local name, _, _, _, _, endTime = HGD_GetUnitBuff(beaconOfLightBuffFromPlayerUnit, "圣光道标", "PLAYER")
if name ~= nil and endTime - GetTime() > C.beaconOfLightEarlySecond then
return false
end
end
local unit = "focus"
return inRange(unit, S.BEACON)
end

--[2026-11-05 技能自动释放开关(治疗专精): 本APL的行ID是"单位宏"合成ID, 与真实技能ID不同域,
-- Executor按真实ID的CD屏蔽匹配不到(也不能匹配, 否则spellReady会整体判死).
-- 改在"取行动行"这层按行ID过滤: 命中返回nil, 调用方自然落到次优治疗]
local function doFinalCheck(unit, spellKey)
if unit == "" or spellKey == "" then
return action("NOOP")
end
--[2026-11-05 技能自动释放开关: 圣光术/圣光闪现的可选性已在holyLightUsable/flashOfLightUsable里按技能屏蔽,
-- 这里只需把"被关闭的技能"落成NOOP待机; 未关闭任何技能时走原路径逐字不变]
if keyOff(spellKey) then
return action("NOOP")
end
return action(spellKey, unit)
end

local function cdReady(name)
local s, d = GetSpellCooldown(name)
return (not d or d <= 0) or (GetTime() >= (s or 0) + d)
end

local function supportRelease()

-- 光明圣印: 保持自身圣印(奶骑默认圣印, 审判回蓝)
if C.autoSealOfLight and cdReady("光明圣印") then
local hasSol = HGD_GetUnitBuff("player", "光明圣印") ~= nil
if not hasSol then
return doFinalCheck("player", SKey.SEALOFLIGHT)
end
end

--[2026-11-04 清单对齐: 审判维持-保持自身纯洁审判(15%急速)与目标审判debuff,
-- 审判CD就绪且(纯洁审判剩余<8s或目标无审判debuff)且蓝量>20%时补审判]
if cdReady("圣光审判") and UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDeadOrGhost("target") then
local jotpRemain = HGD_getBuff("player", "纯洁审判", "PLAYER") or 0
local judgeDebuffRemain = math.max(
HGD_getDebuff("target", "圣光审判", "HARMFUL") or 0,
HGD_getDebuff("target", "智慧审判", "HARMFUL") or 0,
HGD_getDebuff("target", "公正审判", "HARMFUL") or 0)
local mpMax = UnitPowerMax("player", 0)
local manaPct = mpMax > 0 and (UnitPower("player", 0) / mpMax * 100) or 0
if manaPct > 20 and (jotpRemain < 8 or judgeDebuffRemain <= 0) then
return doFinalCheck("target", SKey.JUDGEMENT)
end
end

--[2026-11-04 清单对齐: 恳求窗口配合-翅膀(复仇之怒)或神启激活时阈值放宽至55%, 借减惩罚窗口回蓝]
-- 神圣恳求: 法力低于阈值时回蓝(奶骑核心回蓝, 但减治疗50%需监控)
if C.autoMana and C.autoManaPercent > 0 and cdReady("神圣恳求") then
local mpMax = UnitPowerMax("player", 0)
if mpMax > 0 then
local pleaLimit = getAdaptiveManaThreshold(C.autoManaPercent)
if (HGD_getBuff("player", "复仇之怒", "HELPFUL") or 0) > 0 or (HGD_getBuff("player", "神启", "HELPFUL") or 0) > 0 then
pleaLimit = math.max(pleaLimit, 55)
end
if (UnitPower("player", 0) / mpMax * 100) <= pleaLimit then
return doFinalCheck("player", SKey.MANA)
end
end
end

-- 圣疗术: 自身血量极低时紧急自救(不耗蓝, 回满血)
if C.autoGuard and C.autoGuardHealthPercent > 0 and cdReady("圣疗术") then
local hpMax = UnitHealthMax("player")
if hpMax > 0 and (UnitHealth("player") / hpMax * 100) <= C.autoGuardHealthPercent then
return doFinalCheck("player", SKey.GUARD)
end
end

-- 圣佑术: 自身血量危险时开减伤(50%减伤12s)
if C.autoDivineProtection and C.divineProtectionHealthPercent > 0 and cdReady("圣佑术") then
local hpMax = UnitHealthMax("player")
if hpMax > 0 and (UnitHealth("player") / hpMax * 100) <= C.divineProtectionHealthPercent then
return doFinalCheck("player", SKey.DIVINEPROTECTION)
end
end

-- 复仇之怒: 团血压力大时开爆发(+20%治疗20s)
if C.autoAvengingWrath and cdReady("复仇之怒") then
local injured = 0
for _, unit in ipairs(units) do
if UnitExists(unit) and not UnitIsDeadOrGhost(unit) then
local p = UnitHealth(unit) / UnitHealthMax(unit) * 100
if p < C.avengingWrathHealthPercent then injured = injured + 1 end
end
end
if injured >= 3 then
return doFinalCheck("player", SKey.AVENGINGWRATH)
end
end

-- 保护之手: 友军物理伤害危险时给予物理免疫
if C.autoHandOfProtection and C.handOfProtectionHealthPercent > 0 and cdReady("保护之手") then
for _, unit in ipairs(units) do
if UnitExists(unit) and not UnitIsDeadOrGhost(unit) and UnitIsFriend("player", unit) then
local mhp = UnitHealthMax(unit)
if mhp > 0 then
local p = UnitHealth(unit) / mhp * 100
if p <= C.handOfProtectionHealthPercent and HGD_GetUnitDebuff(unit, "自律") == nil then
return doFinalCheck(unit, SKey.HANDOFPROTECTION)
end
end
end
end
end

if C.autoDispel and cdReady("清洁术") and UnitExists("target")
and UnitCanAssist("player", "target") and Engine.hasDispellableDebuff("target", {"Magic","Poison","Disease"}) then
return doFinalCheck("target", SKey.DISPEL)
end
return nil
end

--[2026-10-12 v2.3 神圣震击CD对齐: WotLK奶骑核心瞬发(6s CD), 补齐审计缺口.
-- 1) 射程内出现缺口>=圣光闪现阈值的单位时立即消耗(瞬发不占读条, 移动中同样可用)
-- 2) 打非道标携带者可经圣光道标额外转移50%治疗量, 收益高于普通填充
-- 3) 排在自保(恳求/圣疗/驱散)之后, 不抢自保优先级]
local function holyShockRelease()
if C.autoHolyShock == false then return nil end
if not GetSpellInfo(S.HS) then return nil end
if not spellReady(S.HS) then return nil end
local bestUnit = ""
local bestDiff = C.flashOfLightHealthDiff
for _, unit in ipairs(units) do
if UnitExists(unit) and not UnitIsDeadOrGhost(unit) and inRange(unit, S.HS) then
local diff = calcUnitHealthDiff(unit)
if diff >= bestDiff then
bestDiff = diff
bestUnit = unit
end
end
end
if bestUnit ~= "" then
return doFinalCheck(bestUnit, SKey.HS)
end
return nil
end

--[2026-11-02 圣洁护盾维持: 奶骑核心减伤吸收盾, 应始终保持在坦克身上.
-- 30s持续6sCD, 吸收量受SP加成, 坦克受击时触发吸收. 优先给最高血量单位(坦克)补.]
local function sacredShieldRelease()
if C.autoSacredShield == false then return nil end
if not spellReady(S.SACREDSHIELD) then return nil end
local tankUnit = ""
local tankMaxHp = 0
for _, unit in ipairs(units) do
if UnitExists(unit) and not UnitIsDeadOrGhost(unit) and UnitIsFriend("player", unit) and inRange(unit, S.SACREDSHIELD) then
local mhp = UnitHealthMax(unit)
if mhp > tankMaxHp then
tankMaxHp = mhp
tankUnit = unit
end
end
end
if tankUnit ~= "" then
local hasSS = hasBuff(tankUnit, S.SACREDSHIELD, "圣洁护盾", true)
if not hasSS then
return doFinalCheck(tankUnit, SKey.SACREDSHIELD)
end
end
return nil
end

--[2026-11-04 治疗坦克改造: 奶骑准备链. 治疗链无目标时进入;
--圣洁护盾/圣印/恳求仍由前置supportRelease维持, 此处只补道标临期续期与低蓝门控]
local function prepManaPercent()
local mpMax = UnitPowerMax("player", 0)
if not mpMax or mpMax <= 0 then return 100 end
return UnitPower("player", 0) / mpMax * 100
end

local function prepRelease()
if C.enablePrepPhase == false then return nil end
if C.autoPrecastOnTank == false then return nil end
if prepManaPercent() < (C.prepManaLimit or 30) then return nil end
local unit = "focus"
if not UnitExists(unit) or not UnitIsFriend("player", unit) or UnitIsDeadOrGhost(unit) then return nil end
if C.autoCastBeaconOfLightToFocus and cdReady("圣光道标") and inRange(unit, S.BEACON) then
local name, _, _, _, _, endTime = HGD_GetUnitBuff(unit, "圣光道标", "PLAYER")
if name == nil or ((endTime or 0) - GetTime()) <= (C.prepBuffRemainThreshold or 8) then
return doFinalCheck(unit, SKey.BEACON)
end
end
return nil
end

local function runSolo()
local sr = supportRelease()
if sr then return sr end
local hs = holyShockRelease()
if hs then return hs end
local ss = sacredShieldRelease()
if ss then return ss end
local unit = "player"
if not inRange(unit, S.FOL) then
return action("NOOP")
end
local spellKey = ""
local unitHealthDiff = calcUnitHealthDiff(unit)

if holyLightUsable(unit, unitHealthDiff) then
spellKey = SKey.HL
elseif flashOfLightUsable(unit, unitHealthDiff) then
spellKey = C.enableFlashOfLight and SKey.FOL or SKey.HL
else
spellKey = ""
end

return doFinalCheck(unit, spellKey)
end

local function runParty()
local sr = supportRelease()
if sr then return sr end
local hs = holyShockRelease()
if hs then return hs end
local ss = sacredShieldRelease()
if ss then return ss end
local maxPartyHealthPlayerUnit = ""
local maxParthHealthPlayerHealth = 0
local beaconOfLightBuffFromPlayerUnit = ""
local meleeUnit = ""
local tank1Unit = ""
local unitToCast = ""
local spellKey = ""
local inRangeUnitList = {}
local unitHealthDiffMap = {}
local unitHealthDiffMapAll = {}

for i = 1, 5 do
local unit = i == 1 and "player" or "party" .. (i - 1)
if UnitExists(unit) then
if maxParthHealthPlayerHealth < UnitHealthMax(unit) then
maxParthHealthPlayerHealth = UnitHealthMax(unit)
maxPartyHealthPlayerUnit = unit
end
if inRange(unit, S.FOL) then

table.insert(inRangeUnitList, unit)
unitHealthDiffMap[unit] = calcUnitHealthDiff(unit)
unitHealthDiffMapAll[unit] = calcUnitHealthDiff(unit)
else
unitHealthDiffMapAll[unit] = calcUnitHealthDiff(unit)
end
if beaconOfLightBuffFromPlayerUnit == "" and unitHasBeaconOfLightFromPlayer(unit) then
beaconOfLightBuffFromPlayerUnit = unit
end
end
end
local bestMeleeUnit = ""
local maxMeleeCutHealthDiff = 0

local maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsableUnit = ""
local maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsable = 0
local maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableUnit = ""
local maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsable = 0
local maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDownUnit = ""
local maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDown = 0

for unit, unitHealthDiff in pairs(unitHealthDiffMap) do
local unitRole = getUnitRoleType(unit, maxPartyHealthPlayerUnit)

local unitHealed = Engine.isTargetBeingHealed(UnitGUID(unit))
if unitRole == "MELEE" then
if bestMeleeUnit == "" then
bestMeleeUnit = unit
maxMeleeCutHealthDiff = unitHealthDiff
else
if maxMeleeCutHealthDiff < unitHealthDiff then
bestMeleeUnit = unit
maxMeleeCutHealthDiff = unitHealthDiff
end
end
elseif tank1Unit == "" and unitRole == "TANK" then
tank1Unit = unit
end
if unit ~= beaconOfLightBuffFromPlayerUnit and not unitHealed then
if holyLightUsable(unit, unitHealthDiff) then
if maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsable < unitHealthDiff then
maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsable = unitHealthDiff
maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsableUnit = unit
end
end
if flashOfLightUsable(unit, unitHealthDiff, true) then
if maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDown <
unitHealthDiff then
maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDown =
unitHealthDiff
maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDownUnit = unit
end
end
if flashOfLightUsable(unit, unitHealthDiff) then
if maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsable < unitHealthDiff then
maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsable = unitHealthDiff
maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableUnit = unit
end
end
end
end
if bestMeleeUnit ~= "" then
meleeUnit = bestMeleeUnit
end
if beaconOfLightToFocusUsable(beaconOfLightBuffFromPlayerUnit) then
unitToCast = "focus"
spellKey = SKey.BEACON
end
if spellKey == "" and beaconOfLightBuffFromPlayerUnit ~= "" then

if tank1Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank1Unit then
local tankHealthDiff = unitHealthDiffMap[tank1Unit] or calcUnitHealthDiff(tank1Unit)
if holyLightUsable(tank1Unit, tankHealthDiff) then
unitToCast = tank1Unit
spellKey = SKey.HL
end
end
local beaconOfLightPlayerHealthDiff = unitHealthDiffMapAll[beaconOfLightBuffFromPlayerUnit] or
calcUnitHealthDiff(beaconOfLightBuffFromPlayerUnit)

if spellKey == "" then
if maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsableUnit ~= "" then
unitToCast = maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsableUnit
spellKey = SKey.HL
end
end

if spellKey == "" and beaconOfLightPlayerHealthDiff > 0 then

if maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDownUnit ~= "" then
unitToCast = maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDownUnit
spellKey =
beaconOfLightPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
end

if spellKey == "" and not isMoving() then

if tank1Unit ~= "" and tank1Unit ~= beaconOfLightBuffFromPlayerUnit then
unitToCast = tank1Unit
spellKey = beaconOfLightPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or
C.enableFlashOfLight and SKey.FOL or SKey.HL
end
if meleeUnit ~= "" and meleeUnit ~= beaconOfLightBuffFromPlayerUnit then
unitToCast = meleeUnit
spellKey = beaconOfLightPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or
C.enableFlashOfLight and SKey.FOL or SKey.HL
end
if spellKey == "" then
unitToCast = "player"
spellKey = beaconOfLightPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or
C.enableFlashOfLight and SKey.FOL or SKey.HL
end
end
end
end

if spellKey == "" then
if maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableUnit ~= "" then
unitToCast = maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableUnit
spellKey = maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsable >= C.holyLightHealthDiff and
SKey.HL or C.enableFlashOfLight and SKey.FOL or SKey.HL
end
end
if C.enablePreCast and spellKey == "" and not isMoving() then
if tank1Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank1Unit then
unitToCast = tank1Unit
spellKey = C.enableFlashOfLight and SKey.FOL or SKey.HL
end
if spellKey == "" and meleeUnit ~= "" and beaconOfLightBuffFromPlayerUnit ~= meleeUnit then
unitToCast = meleeUnit
spellKey = C.enableFlashOfLight and SKey.FOL or SKey.HL
end
if spellKey == "" and beaconOfLightBuffFromPlayerUnit ~= "player" then
unitToCast = "player"
spellKey = C.enableFlashOfLight and SKey.FOL or SKey.HL
end
end

return doFinalCheck(unitToCast, spellKey)
end

local function runRaid()
local sr = supportRelease()
if sr then return sr end
local hs = holyShockRelease()
if hs then return hs end
local ss = sacredShieldRelease()
if ss then return ss end
local maxRaidHealthPlayerUnit = ""
local maxRaidHealthPlayerHealth = 0
local beaconOfLightBuffFromPlayerUnit = ""
local meleeUnit = ""
local tank1Unit = ""
local tank2Unit = ""
local tank3Unit = ""
local selfInRaidUnit = ""
local incinerateFleshDebuffUnit = ""
local otherTocDebuffUnit = ""
local unitToCast = ""
local spellKey = ""

local inRangeUnitList = {}
local unitHealthDiffMap = {}
local unitHealthDiffMapAll = {}

local raidMax = C.healerSupport40Battleground and 40 or 25

for i = 1, raidMax do
local unit = "raid" .. i
if UnitExists(unit) then
if maxRaidHealthPlayerHealth < UnitHealthMax(unit) then
maxRaidHealthPlayerHealth = UnitHealthMax(unit)
maxRaidHealthPlayerUnit = unit
end

if inRange(unit, S.FOL) then

table.insert(inRangeUnitList, unit)
unitHealthDiffMap[unit] = calcUnitHealthDiff(unit)

if incinerateFleshDebuffUnit == "" and unitHasIncinerateFleshDebuff(unit) then
incinerateFleshDebuffUnit = unit
end
if otherTocDebuffUnit == "" and unitHasTOCDebuff(unit) then
otherTocDebuffUnit = unit
end
unitHealthDiffMapAll[unit] = calcUnitHealthDiff(unit)
else
unitHealthDiffMapAll[unit] = calcUnitHealthDiff(unit)
end

if selfInRaidUnit == "" and UnitIsUnit(unit, "player") then
selfInRaidUnit = unit
end
if beaconOfLightBuffFromPlayerUnit == "" and unitHasBeaconOfLightFromPlayer(unit) then
beaconOfLightBuffFromPlayerUnit = unit
end
end
end

local bestMeleeUnit = ""
local maxMeleeCutHealthDiff = 0

local maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsableUnit = ""
local maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsable = 0
local maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableUnit = ""
local maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsable = 0
local maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDownUnit = ""
local maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDown = 0

for unit, unitHealthDiff in pairs(unitHealthDiffMap) do
local unitRole = getUnitRoleType(unit, maxRaidHealthPlayerUnit)

local unitHealed = Engine.isTargetBeingHealed(UnitGUID(unit))

if unitRole == "MELEE" then
if bestMeleeUnit == "" then
bestMeleeUnit = unit
maxMeleeCutHealthDiff = unitHealthDiff
else
if maxMeleeCutHealthDiff < unitHealthDiff then
bestMeleeUnit = unit
maxMeleeCutHealthDiff = unitHealthDiff
end
end
elseif unitRole == "TANK" then
if tank1Unit == "" then
tank1Unit = unit
elseif tank2Unit == "" then
tank2Unit = unit
elseif tank3Unit == "" then
tank3Unit = unit
end
end

if unit ~= beaconOfLightBuffFromPlayerUnit and not unitHealed then
if maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsable < unitHealthDiff and
holyLightUsable(unit, unitHealthDiff) then
maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsable = unitHealthDiff
maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsableUnit = unit
end
if maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDown < unitHealthDiff and
flashOfLightUsable(unit, unitHealthDiff, true) then
maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDown = unitHealthDiff
maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDownUnit = unit
end
if maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsable < unitHealthDiff and
flashOfLightUsable(unit, unitHealthDiff, C.enablePreCast) then
maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsable = unitHealthDiff
maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableUnit = unit
end
end
end
if bestMeleeUnit ~= "" then
meleeUnit = bestMeleeUnit
end

if beaconOfLightToFocusUsable(beaconOfLightBuffFromPlayerUnit) then
unitToCast = "focus"
spellKey = SKey.BEACON
end

if spellKey == "" and incinerateFleshDebuffUnit ~= "" and beaconOfLightBuffFromPlayerUnit ~=
incinerateFleshDebuffUnit and not isMoving() then
unitToCast = incinerateFleshDebuffUnit
spellKey = SKey.HL
end

local beaconPlayerHealthDiff = unitHealthDiffMapAll[beaconOfLightBuffFromPlayerUnit] or
calcUnitHealthDiff(beaconOfLightBuffFromPlayerUnit)

if spellKey == "" and beaconOfLightBuffFromPlayerUnit ~= "" then

if tank1Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank1Unit and
holyLightUsable(tank1Unit, unitHealthDiffMap[tank1Unit]) then
unitToCast = tank1Unit
spellKey = SKey.HL
elseif tank2Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank2Unit and
holyLightUsable(tank2Unit, unitHealthDiffMap[tank2Unit]) then
unitToCast = tank2Unit
spellKey = SKey.HL
elseif tank3Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank3Unit and
holyLightUsable(tank3Unit, unitHealthDiffMap[tank3Unit]) then
unitToCast = tank3Unit
spellKey = SKey.HL
end

if spellKey == "" and maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsableUnit ~= "" then
unitToCast = maxHealthDiffOfNoBeaconOfLightFromPlayerAndHolyLightUsableUnit
spellKey = SKey.HL
end

if spellKey == "" then
if tank1Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank1Unit and
flashOfLightUsable(tank1Unit, unitHealthDiffMap[tank1Unit]) then
unitToCast = tank1Unit
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
elseif tank2Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank2Unit and
flashOfLightUsable(tank2Unit, unitHealthDiffMap[tank2Unit]) then
unitToCast = tank2Unit
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
elseif tank3Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank3Unit and
flashOfLightUsable(tank3Unit, unitHealthDiffMap[tank3Unit]) then
unitToCast = tank3Unit
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
elseif meleeUnit ~= "" and beaconOfLightBuffFromPlayerUnit ~= meleeUnit and
flashOfLightUsable(meleeUnit, unitHealthDiffMap[meleeUnit]) then
unitToCast = meleeUnit
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
end
end

if spellKey == "" and beaconPlayerHealthDiff > 0 then
if maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDownUnit ~= "" then
unitToCast = maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableAndAtLeastOneBloodCutDownUnit
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
end

if spellKey == "" and otherTocDebuffUnit ~= "" and beaconOfLightBuffFromPlayerUnit ~= otherTocDebuffUnit then
local debuffDiff = C.enableDebuffPlayerPreCast and 10000 or unitHealthDiffMap[otherTocDebuffUnit]
if flashOfLightUsable(otherTocDebuffUnit, debuffDiff, C.enableDebuffPlayerPreCast) then
unitToCast = otherTocDebuffUnit
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
end
end

if spellKey == "" then
if tank1Unit ~= "" and tank1Unit ~= beaconOfLightBuffFromPlayerUnit and unitHealthDiffMap[tank1Unit] and
flashOfLightUsable(tank1Unit, unitHealthDiffMap[tank1Unit], true) then
unitToCast = tank1Unit
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
elseif tank2Unit ~= "" and tank2Unit ~= beaconOfLightBuffFromPlayerUnit and unitHealthDiffMap[tank2Unit] and
flashOfLightUsable(tank2Unit, unitHealthDiffMap[tank2Unit], true) then
unitToCast = tank2Unit
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
elseif tank3Unit ~= "" and tank3Unit ~= beaconOfLightBuffFromPlayerUnit and unitHealthDiffMap[tank3Unit] and
flashOfLightUsable(tank3Unit, unitHealthDiffMap[tank3Unit], true) then
unitToCast = tank3Unit
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
elseif meleeUnit ~= "" and meleeUnit ~= beaconOfLightBuffFromPlayerUnit and unitHealthDiffMap[meleeUnit] and
flashOfLightUsable(meleeUnit, unitHealthDiffMap[meleeUnit], true) then
unitToCast = meleeUnit
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
end
end
if spellKey == "" then
unitToCast = selfInRaidUnit ~= "" and selfInRaidUnit or "player"
spellKey = beaconPlayerHealthDiff >= C.holyLightHealthDiff and SKey.HL or C.enableFlashOfLight and
SKey.FOL or SKey.HL
end
end
end

if spellKey == "" and incinerateFleshDebuffUnit ~= "" and beaconOfLightBuffFromPlayerUnit ==
incinerateFleshDebuffUnit and not isMoving() then
unitToCast = selfInRaidUnit ~= "" and selfInRaidUnit or "player"
spellKey = SKey.HL
end

if spellKey == "" then
if maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableUnit ~= "" then
unitToCast = maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsableUnit
spellKey = maxHealthDiffOfNoBeaconOfLightFromPlayerAndFlashOfLightUsable >= C.holyLightHealthDiff and
SKey.HL or C.enableFlashOfLight and SKey.FOL or SKey.HL
end

if spellKey == "" and otherTocDebuffUnit ~= "" and otherTocDebuffUnit ~= beaconOfLightBuffFromPlayerUnit then
local debuffDiff = C.enableDebuffPlayerPreCast and 10000 or unitHealthDiffMap[otherTocDebuffUnit]
if flashOfLightUsable(otherTocDebuffUnit, debuffDiff, C.enableDebuffPlayerPreCast) then
unitToCast = otherTocDebuffUnit
spellKey = C.enableFlashOfLight and SKey.FOL or SKey.HL
end
end
end

if C.enablePreCast and spellKey == "" and not isMoving() then
if tank1Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank1Unit then
unitToCast = tank1Unit
spellKey = C.enableFlashOfLight and SKey.FOL or SKey.HL
elseif tank2Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank2Unit then
unitToCast = tank2Unit
spellKey = C.enableFlashOfLight and SKey.FOL or SKey.HL
elseif tank3Unit ~= "" and beaconOfLightBuffFromPlayerUnit ~= tank3Unit then
unitToCast = tank3Unit
spellKey = C.enableFlashOfLight and SKey.FOL or SKey.HL
elseif meleeUnit ~= "" and beaconOfLightBuffFromPlayerUnit ~= meleeUnit then
unitToCast = meleeUnit
spellKey = C.enableFlashOfLight and SKey.FOL or SKey.HL
elseif selfInRaidUnit ~= "" and beaconOfLightBuffFromPlayerUnit ~= selfInRaidUnit then
unitToCast = selfInRaidUnit
spellKey = C.enableFlashOfLight and SKey.FOL or SKey.HL
end
end

return doFinalCheck(unitToCast, spellKey)
end

local function callbackHealer()
if select(2, UnitClass("player")) ~= "PALADIN" then
return action("NOOP")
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

HuaGuDuo.APL_HolyPaladin = {
enabled = true,
ActionList = actionList,
Callback = APLCallback,
applyThresholds = applyThresholds,
Name = "神圣圣骑士",
config = config,
Specials = {},
key = "PALADIN:HOLY",
debug = function() return "神圣圣骑士" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.PALADIN = HuaGuDuo.APLs.PALADIN or {}
HuaGuDuo.APLs.PALADIN.HOLY = HuaGuDuo.APL_HolyPaladin
return HuaGuDuo.APL_HolyPaladin
