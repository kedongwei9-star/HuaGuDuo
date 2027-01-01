--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
--[A6 2026-12-30 数据审计: CLEU 取参统一走兼容层(HuaGuDuo.Compat.CombatLog)。
--直调 CombatLogGetCurrentEventInfo 在该端没有这个全局、或战斗日志 CVar 被关掉时会抛
--"attempt to call a nil value", 整个 CLEU 回调(挥砍计时/触发统计)随之失效, 其它事件分支也一起停;
--兼容层缺失时返回 nil, 下面各分支的 subEvent 判定会自然早退, 不报错、不伪造数据.]
local Compat = HuaGuDuo.Compat
local function CLEU()
	if Compat and Compat.CombatLog then return Compat.CombatLog() end
end
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_SurvivalHunter then return HuaGuDuo.APL_SurvivalHunter end

local config = {
enableAutoViper = true,
enablePreTrap = true,
enableAutoTrap = true,
enableAutoBurst = true,
noMultiList = "",
}
local hgd_env = { config = config }
local HGDParam = hgd_env

local cfg = hgd_env.config or {}
local CurrentEncounterID = 0
local LastSerpentStingTime = 0
local hasStarsFury = false

--[2026-11-01 装备自适应: 根据装备等级动态调整DOT刷新窗口]
local function getAdaptiveRefreshWindow()
local gearScore = HuaGuDuo.Engine.getGearScore() or 0
if gearScore > 250 then return 6 end
if gearScore > 225 then return 5 end
return 4
end

local NoAutoBurstlist = {
[629] = true,
[637] = true
}

local function TargetHpPct(unit)
if HuaGuDuo.Engine and HuaGuDuo.Engine.targetHpPct then
return HuaGuDuo.Engine.targetHpPct(unit)
end
unit = unit or "target"
if not UnitExists(unit) then
return 100
end
local currentHP = UnitHealth(unit)
local maxHP = UnitHealthMax(unit)
if maxHP == 0 then
return 0
end
local hpPercent = (currentHP / maxHP) * 100
hpPercent = math.floor(hpPercent * 10) / 10
return math.max(0, math.min(100, hpPercent))
end

local function PlayerManaPct()
if HuaGuDuo.Engine and HuaGuDuo.Engine.manaPct then
return HuaGuDuo.Engine.manaPct(0)
end
local mana = UnitPower("player", 0)
local maxMana = UnitPowerMax("player", 0)
return maxMana > 0 and (mana / maxMana) * 100 or 100
end

local BurstMacro = "/cast 狂暴(种族特长)\\n/cast 血性狂怒(种族特长)\\n/cast 石像形态(种族特长)\\n/cast 野性呼唤\\n/use 10\\n/use 13\\n/use 14\\n/use [group:raid]速度药水\\n/cast 急速射击"

local ExpShotMacro = "/cast 爆炸射击(等级 4)\\n/cast 杀戮命令\\n/use 10\\n/petattack [combat]"
local ExpShotMacro3 = "/cast 爆炸射击(等级 3)\\n/cast 杀戮命令\\n/use 10\\n/petattack [combat]"

local ExpTrapMacro = "/cast [@cursor] 陷阱发射器：爆炸陷阱\\n/use [@cursor,combat,group:raid] 萨隆邪铁炸弹"

local PetMarco = "/cast [@pet,dead] 复活宠物\\n/castsequence [nopet] reset=2 召唤宠物,复活宠物"

local KillShotMarco = "/cast 狂暴(种族特长)\\n/cast 血性狂怒(种族特长)\\n/cast 石像形态(种族特长)\\n/cast 杀戮命令\\n/cast 野性呼唤\\n/use 13\\n/use 14\\n/cast 杀戮射击"

local ActionList = {
{-112, "item", 10},
{ 61847, "spell", "龙鹰守护" },
{ 34074, "spell", "蝰蛇守护" },
{ 49048, "spell", "多重射击" },
{ 49001, "spell", "毒蛇钉刺" },
{ 34026, "spell", "杀戮命令" },
{ 63672, "spell", "黑箭" },
{ 53338, "spell", "猎人印记" },
{ 49052, "spell", "稳固射击" },
{ 61006, "spell", "杀戮射击" },
--[2026-11-04 移除自动射击兜底: 自动射击由客户端自动续射, 不应占推荐位也不应被按;
-- 回落改为NOOP(/stopmacro, 按键空转无害). 专用ID 9999990(不可用9999993: 那是惩戒骑爆发占位ID,
-- 会被Executor注入饰品/药水行)]
{ 9999990, "macro", "/stopmacro", GetSpellTexture("自动射击") },
{ 60053, "macro", ExpShotMacro, GetSpellTexture("爆炸射击") },
{ -60053, "macro", ExpShotMacro3, GetSpellTexture("爆炸射击") },
{ 3045, "macro", BurstMacro, GetSpellTexture("急速射击") },
{ 425777, "macro", ExpTrapMacro, GetSpellTexture("爆炸陷阱") },
{ 883, "macro", PetMarco, GetSpellTexture("召唤宠物") },
{ 9999994, "macro", KillShotMarco, GetSpellTexture("杀戮射击") },
--[2026-11-04 清单对齐: 追踪保持提示位(脱战无任何追踪激活时最低优先级推荐切换追踪野兽)]
{ 9999995, "macro", "/cast 追踪野兽", GetSpellTexture("追踪野兽") },
}

local function APLCallback_RetHunter()

local spellId = select(9, UnitCastingInfo("player"))
if spellId == 49052 then
return 49052
end
local NextSpellID = 9999990

local function GetDynamicCastTime(spellId)
local baseCastTimeMS = select(4, GetSpellInfo(spellId)) or 0
if baseCastTimeMS == 0 then return 0 end
local haste = UnitSpellHaste("player") or 0
local dynamicCastTimeMS = baseCastTimeMS / (1 + haste / 100)
return dynamicCastTimeMS / 1000
end

for i = 1, 1 do
local TargetSpeed = GetUnitSpeed("target") or 0
local inCombat = UnitAffectingCombat("player")
local gcdRemain = HGD_getSpellCD(61304) or 0
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
local cd = function(id)
return HGD_cdOf(id, gcdRemain)
end

local isTargetBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local TarHpPct = TargetHpPct("target") or 100
local ManaPct = PlayerManaPct() or 100
local ExpShotCd = cd(60053)
local ExpTrapCd = cd(425777)
local MultiCd = cd(49048)
local KillShotCd = cd(61006)
local KillComCd = cd(34026)
local BlackACd = cd(63672)
local RapidFCd = cd(3045)
local GloveCD = HGD_getItemCD(10)

local targetTrapRem = math.max(0,(HGD_getDebuff("target", 49065, "HARMFUL|PLAYER") or 0) - gcdRemain)

local targetStingRem = math.max(0,(HGD_getDebuff("target", 49001, "HARMFUL|PLAYER") or 0) - gcdRemain)

local targetMarkRem = HGD_getDebuff("target", 53338, "HARMFUL") or 0

local AtDragonRem = (HGD_getBuff("player", 61847, "HELPFUL|PLAYER")) or 0

local tarExpDebuff4Rem = math.max(0,(HGD_getDebuff("target", 60053, "HARMFUL|PLAYER") or 0) - gcdRemain)

if cfg.enableAutoViper and AtDragonRem <= 0 then
NextSpellID = 61847
break
end
if not inCombat then
if not UnitExists("pet") then
NextSpellID = 883
break
end

if targetMarkRem <= 0 then
NextSpellID = 53338
break
end

if cfg.enablePreTrap and ExpTrapCd <= win then
NextSpellID = 425777
break
end

--[2026-11-04 清单对齐: 追踪保持 - 脱战分支最低优先级, 无任何追踪激活时推荐切换追踪, 不干扰战斗循环]
local anyTrackingActive = false
local numTrackTypes = (GetNumTrackingTypes and GetNumTrackingTypes()) or 0
for ti = 1, numTrackTypes do
local _, _, tiActive = GetTrackingInfo(ti)
if tiActive then anyTrackingActive = true break end
end
if not anyTrackingActive then
NextSpellID = 9999995
break
end

NextSpellID = 49052
break
else

if isTargetBoss and targetMarkRem <= 0 then
NextSpellID = 53338
break
end

if isTargetBoss and cfg.enableAutoBurst and not NoAutoBurstlist[CurrentEncounterID] then
if RapidFCd <= win then
NextSpellID = 3045
break
end

if GloveCD <= win then
NextSpellID = -112
break
end
end

if KillComCd <= win and HGD_canAfford(34026) then
NextSpellID = 34026
break
end

if TarHpPct < 20 and KillShotCd <= win and HGD_canAfford(61006) then
if isTargetBoss then
NextSpellID = 9999994
break
else
NextSpellID = 61006
break
end
end

if ExpShotCd <= win and HGD_canAfford(60053) then
if tarExpDebuff4Rem > 0.5 then
NextSpellID = -60053
else
NextSpellID = 60053
end
break
end

if targetTrapRem > 15 and BlackACd <= win and HGD_canAfford(63672) then
NextSpellID = 63672
break
end

if cfg.enableAutoTrap and (TargetSpeed == 0) and ExpTrapCd <= win and HGD_canAfford(425777) then
NextSpellID = 425777
break
end

if MultiCd <= win and UnitExists("target") and (string.find((cfg.noMultiList or ""),(UnitName("target") or "NoOne"),1,true) == nil) and HGD_canAfford(49048) then
NextSpellID = 49048
break
end

if targetStingRem <= getAdaptiveRefreshWindow() and (GetTime() - LastSerpentStingTime > 2) and HGD_canAfford(49001) then
NextSpellID = 49001
break
end

if cfg.enableAutoViper and ManaPct <= 40 and (MultiCd + gcdRemain) >= 9 then
NextSpellID = 34074
break
end

local SSCastTime = GetDynamicCastTime(49052)
if ExpTrapCd > SSCastTime and ExpShotCd > SSCastTime and MultiCd > (SSCastTime - 0.2) and targetStingRem > SSCastTime and HGD_canAfford(49052) then
NextSpellID = 49052
break
else
NextSpellID = 9999990
break
end
end
end
return NextSpellID or 9999990
end

local Manager = CreateFrame("Frame", "HuaGuDuo_SurvivalHunter_Manager", UIParent)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:RegisterEvent("ENCOUNTER_START")
Manager:RegisterEvent("ENCOUNTER_END")
Manager:RegisterEvent("PLAYER_REGEN_DISABLED")
Manager:RegisterEvent("PLAYER_REGEN_ENABLED")
Manager:SetScript("OnEvent", function(_, event, ...)
if event == "COMBAT_LOG_EVENT_UNFILTERED" then
local _, subEvent, _, srcGUID, _, _, _, destGUID, _, _, _, spellID = CLEU()
if srcGUID ~= UnitGUID("player") then return end
if subEvent == "SPELL_CAST_SUCCESS" then
if spellID == 49001 then
LastSerpentStingTime = GetTime()
end
end
elseif event == "ENCOUNTER_START" then
local encounterID = ...
if encounterID and encounterID > 0 then
CurrentEncounterID = encounterID
end
elseif event == "ENCOUNTER_END" then
CurrentEncounterID = 0
elseif event == "PLAYER_REGEN_DISABLED" then

local link = GetInventoryItemLink("player", INVSLOT_RANGED)
if link and string.find(link, "群星之怒", 1, true) then
hasStarsFury = true
end
elseif event == "PLAYER_REGEN_ENABLED" then
hasStarsFury = false
end
end)

HuaGuDuo.APL_SurvivalHunter = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_RetHunter,
Name = "生存猎人",
config = config,
Specials = {},
key = "HUNTER:SURVIVAL",
debug = function() return "生存猎人" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.SURVIVAL = HuaGuDuo.APL_SurvivalHunter
return HuaGuDuo.APL_SurvivalHunter

