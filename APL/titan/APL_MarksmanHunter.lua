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
if HuaGuDuo.APL_MarksmanHunter then return HuaGuDuo.APL_MarksmanHunter end
local config = { autoBurst=true,autoTrap=true,autoViper=true,preAction=true }
local hgd_env = { config = config }
local HGDParam = hgd_env

local LastSerpentStingTime = 0
local isAOETiming = false

--[2026-11-01 装备自适应: 根据急速/装备等级动态调整阈值]
local function getAdaptiveRefreshWindow()
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return 6 end
if gearScore > 225 then return 5 end
return 4
end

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

local ID = {
AoDragonhawk = 61847,
AoViper = 34074,
MultiShot = 49048,
SteadyShot = 49052,
AimedShot = 49050,
--[2026-11-04 清单对齐: 补奥术射击(WotLK满级49045)用于移动中替代瞄准/稳固]
ArcaneShot = 49045,
ChimeraShot = 53209,
SilencingShot = 34490,
KillShot = 61006,
KillCommand = 34026,
KillCmdBuff = 34027,
ExpTrap = 425777,
ExpTrapReal = 49067,
ExpTrapBuf = 49065,
SerpentSting = 49001,
Readiness = 23989,
RapidFire = 3045,
CallofWild = 53434,
HunterMark = 53338,
CallPet = 883,
}

local ActionList = {
{ ID.AoDragonhawk, "spell", "龙鹰守护" },
{ ID.AoViper, "spell", "蝰蛇守护" },
{ ID.MultiShot, "spell", "多重射击" },
{ ID.SteadyShot, "spell", "稳固射击" },
{ ID.AimedShot, "spell", "瞄准射击" },
--[2026-11-04 清单对齐: 沉默射击(34490)不占GCD, 奇美拉改复合宏内嵌/cast 沉默射击]
{ ID.ChimeraShot, "macro", "/cast 奇美拉射击\\n/cast 沉默射击", GetSpellTexture("奇美拉射击") },
{ ID.KillShot, "spell", "杀戮射击" },
{ ID.KillCommand, "spell", "杀戮命令" },
{ ID.ExpTrap, "macro", "/cqs\\n/cast [@cursor] 陷阱发射器：爆炸陷阱\\n/use [@cursor,combat,group:raid] 萨隆邪铁炸弹\\n/cqs", GetSpellTexture("爆炸陷阱") },
{ ID.SerpentSting, "spell", "毒蛇钉刺" },
--[2026-11-04 清单对齐: ActionList补奥术射击]
{ ID.ArcaneShot, "spell", "奥术射击" },
{ ID.Readiness, "spell", "准备就绪" },
--[2026-11-04 清单对齐: 急速射击宏追加/cast 沉默射击(不占GCD)]
{ ID.RapidFire, "macro", "/cqs\\n/use 10\\n/use [group:raid]速度药水\\n/cast 急速射击\\n/cast 沉默射击\\n/cqs", GetSpellTexture("急速射击") },
{ ID.HunterMark, "spell", "猎人印记" },
{ ID.CallPet, "macro", "/cast [@pet,dead] 复活宠物;[nopet] 召唤宠物", GetSpellTexture("召唤宠物") },
{ -100, "macro", "/cqs\\n/cast 狂暴(种族特长)\\n/cast 血性狂怒(种族特长)\\n/cast 石像形态(种族特长)\\n/cast 野性呼唤\\n/use 13\\n/use 14\\n/cqs", 236159 },
{ -112, "item", 10 },
--[2026-11-04 移除自动射击兜底: 自动射击由客户端自动续射, 不应占推荐位也不应被按;
-- 回落改为NOOP(/stopmacro, 按键空转无害). 专用ID 9999990(不可用9999993: 那是惩戒骑爆发占位ID,
-- 会被Executor注入饰品/药水行)]
{ 9999990, "macro", "/stopmacro", GetSpellTexture("自动射击") },
}

local function Callback()
local NextSpellID = 9999990
for i = 1, 1 do
local TargetSpeed = GetUnitSpeed("target") or 0
local inCombat = UnitAffectingCombat("player")
local isBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local TarHpPct = TargetHpPct("target") or 100
local ManaPct = (UnitPower("player", 0) / UnitPowerMax("player", 0)) * 100
local CW = (tonumber(GetCVar("SpellQueueWindow")) or 400) / 1000
local GCD = HGD_getSpellCD(61304) or 0
local now = GetTime()
local castingSpellName, _, _, _, endTimeMs = UnitCastingInfo("player")
if castingSpellName ~= nil then
GCD = math.max((endTimeMs/1000 - now), GCD)
end
if not inCombat and castingSpellName == "稳固射击" then
inCombat = true
end

local ReadinessCD = HGD_getSpellCD(ID.Readiness)
local RapidFireCD = HGD_getSpellCD(ID.RapidFire)
local KillCommandCD = HGD_getSpellCD(ID.KillCommand)
local SilencingShotCD = HGD_getSpellCD(ID.SilencingShot)
local CallofWildCD = HGD_getSpellCD(ID.CallofWild)
local ChimeraShotCD = HGD_cdOf(ID.ChimeraShot, GCD)
local KillShotCD = HGD_cdOf(ID.KillShot, GCD)
local AimedShotCD = HGD_cdOf(ID.AimedShot, GCD)
local MultiShotCD = HGD_cdOf(ID.MultiShot, GCD)
local ExpTrapCD = HGD_cdOf(ID.ExpTrap, GCD)
local AoDragonhawkDur = HGD_getBuff("player", ID.AoDragonhawk, "HELPFUL|PLAYER") or 0
local RapidFireDur = HGD_getBuff("player", ID.RapidFire, "HELPFUL|PLAYER") or 0
local KillCommandDur = HGD_getBuff("player", ID.KillCmdBuff, "HELPFUL") or 0
local HunterMarkDur = HGD_getDebuff("target", ID.HunterMark, "HARMFUL") or 0
local ExpTrapDur = math.max(0, (HGD_getDebuff("target", ID.ExpTrapBuf, "HARMFUL|PLAYER") or 0) - GCD)
local SerpentStingDur = math.max(0, (HGD_getDebuff("target", ID.SerpentSting, "HARMFUL|PLAYER") or 0) - GCD)
--[2026-11-04 清单对齐: 移动检测(Engine.isMoving)供奥术射击移动分支; 奥术射击CD]
local IsMoving = Engine.isMoving()
local ArcaneShotCD = HGD_cdOf(ID.ArcaneShot, GCD)
--[2026-11-04 清单对齐: 急速射击对齐嗜血 - 嗜血/英勇(buff 2825/32182)激活检测+BOSS存活时间]
local hasLust = ((HGD_getBuff("player", 2825, "HELPFUL") or 0) > 0) or ((HGD_getBuff("player", 32182, "HELPFUL") or 0) > 0)
local TargetDeadTime = HGD_getTargetDeadTime()
--[2026-11-22 AOE启动修复] isAOETiming 原只能由"爆炸陷阱命中非当前目标"点亮, 多目标木桩/密集小怪场景
-- 常常永不触发 → 多重射击全程0次(AOE场景DPS不涨). 改为按附近敌人数(≥3)判定.
isAOETiming = Engine.getAOECount() >= 3

if HGDParam.config.autoViper then
if AoDragonhawkDur <= 0 then
NextSpellID = ID.AoDragonhawk
break
end

if ManaPct <= 60 and (MultiShotCD + GCD) >= 9 then
NextSpellID = ID.AoViper
break
end
end

if isBoss and HunterMarkDur <= 0 then
NextSpellID = ID.HunterMark
break
end

if not inCombat then

if not UnitExists("pet") then
NextSpellID = ID.CallPet
break
end

if HGDParam.config.preAction then

if ExpTrapCD <= CW then
NextSpellID = ID.ExpTrap
break
end

NextSpellID = ID.SteadyShot
break
end
end

if isBoss and inCombat and HGDParam.config.autoBurst then

--[2026-11-04 清单对齐: 急速射击对齐嗜血 - 需嗜血/英勇激活或BOSS存活时间<40s二者之一]
if SerpentStingDur > 0 and RapidFireCD <= 0 and RapidFireDur <= 0 and (hasLust or TargetDeadTime < 40) then
NextSpellID = ID.RapidFire
break
end

if (IsSpellKnown(20594) and HGD_getSpellCD(20594) <= 0)
or (IsSpellKnown(26297) and HGD_getSpellCD(26297) <= 0)
or (IsSpellKnown(20572) and HGD_getSpellCD(20572) <= 0)
or (HGD_getItemCD(13) <= 0)
or (HGD_getItemCD(14) <= 0)
or (CallofWildCD <= 0) then
NextSpellID = -100
break
end

if KillCommandCD <= 0 and KillCommandDur <= 0 then
NextSpellID = ID.KillCommand
break
end

if ReadinessCD <= 0 and SerpentStingDur > 0 and RapidFireCD > 0 and KillCommandCD > 0
and SilencingShotCD > 0 and ChimeraShotCD > 0 and ExpTrapCD > 0 and MultiShotCD > 0 then
NextSpellID = ID.Readiness
break
end

end

--[2026-10-13 #4倒置修复: 斩杀期杀戮射击优先于毒蛇钉刺刷新(对齐参考 杀戮射击组>维持钉刺组);
-- 非斩杀期KS门控(hp<20)不命中, 行为不变]
if TarHpPct < 20 and KillShotCD <= CW and HGD_canAfford(ID.KillShot) then
NextSpellID = ID.KillShot
break
end

--[2026-11-01 装备自适应: DOT刷新窗口根据装备调整 - 不再等到完全消失]
if SerpentStingDur <= getAdaptiveRefreshWindow() and (GetTime() - LastSerpentStingTime > 2) and HGD_canAfford(ID.SerpentSting) then
NextSpellID = ID.SerpentSting
break
end

--[2026-11-04 清单对齐: 沉默射击不占GCD, 移除独立推荐位, 已并入急速射击/奇美拉射击宏]
local function scorePick()
local best, bestScore = nil, -1
local function consider(id, score)
if score > bestScore then best, bestScore = id, score end
end

if SerpentStingDur > 0 and ChimeraShotCD <= CW and HGD_canAfford(ID.ChimeraShot) then
consider(ID.ChimeraShot, 800)
end

--[2026-11-04 清单对齐: 顺序对齐"奇美拉→瞄准→陷阱", 瞄准750>陷阱700(原陷阱750>瞄准700)]
if HGDParam.config.autoTrap and (TargetSpeed == 0) and ExpTrapCD <= CW and ExpTrapDur <= 0 and HGD_canAfford(ID.ExpTrap) then
consider(ID.ExpTrap, 700)
end

if isAOETiming then
if MultiShotCD <= CW and HGD_canAfford(ID.MultiShot) then
consider(ID.MultiShot, 700)
end
else
if AimedShotCD <= CW and HGD_canAfford(ID.AimedShot) then
consider(ID.AimedShot, 750)
end
end

--[2026-11-04 清单对齐: 奥术射击移动分支(文件无破甲变量仅移动)替代瞄准/稳固, 优先级低于奇美拉/瞄准高于稳固填充]
if IsMoving and ArcaneShotCD <= CW and HGD_canAfford(ID.ArcaneShot) then
consider(ID.ArcaneShot, 600)
end

if isBoss and inCombat and HGDParam.config.autoBurst then
if HGD_getItemCD(10) <= 0 then
consider(-112, 650)
end
end
if best then return best end

local haste2 = UnitSpellHaste("player") or 0
local SteadyShotCT2 = select(4, GetSpellInfo(ID.SteadyShot)) or 0
SteadyShotCT2 = SteadyShotCT2 / (1000 + 10*haste2)
if math.min(ChimeraShotCD, AimedShotCD) > 0.5*SteadyShotCT2 and HGD_canAfford(ID.SteadyShot) then
return ID.SteadyShot
end
return nil
end
local pickScore = scorePick()
if pickScore then
NextSpellID = pickScore
break
end
end
return NextSpellID or 9999990
end

local Manager = CreateFrame("Frame", "HuaGuDuo_MarksmanHunter_Manager")
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:SetScript("OnEvent", function(_, event, ...)
if event == "COMBAT_LOG_EVENT_UNFILTERED" then
local _, subEvent, _, srcGUID, _, _, _, destGUID, _, _, _, spellID = CLEU()
if srcGUID ~= UnitGUID("player") then return end
if subEvent == "SPELL_CAST_SUCCESS" then
if spellID == ID.SerpentSting then
LastSerpentStingTime = GetTime()

end
elseif subEvent == "SPELL_DAMAGE" or subEvent == "SPELL_MISSED" then
if spellID == ID.MultiShot then
isAOETiming = false
end
if spellID == ID.ExpTrapBuf and isAOETiming == false and destGUID ~= UnitGUID("target") then
isAOETiming = true
end
end
end
end)

HuaGuDuo.APL_MarksmanHunter = {
enabled = true,
ActionList = ActionList,
Callback = Callback,
Name = "射击猎人",
config = config,
Specials = {},
key = "HUNTER:MARKSMANSHIP",
debug = function() return "射击猎人" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.HUNTER = HuaGuDuo.APLs.HUNTER or {}
HuaGuDuo.APLs.HUNTER.MARKSMANSHIP = HuaGuDuo.APL_MarksmanHunter
return HuaGuDuo.APL_MarksmanHunter

