--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
local Engine = HuaGuDuo.Engine
if HuaGuDuo.APL_DestroWarlock then return HuaGuDuo.APL_DestroWarlock end
local config = { autoBurst=true,autoInferno=true }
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

local function getAdaptiveRefreshWindow()
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return 6 end
if gearScore > 225 then return 5 end
return 4
end

--[2026-10-12 修复: hasInferno原在文件加载期固化, 运行中关闭"地狱火"开关不生效;
-- 移至APLCallback内每次调用时实时求值]
local ChaosMeteorMacro = "/cast 混沌流星\\n/petattack [combat]\\n/cqs"
if hgd_env.config.autoBurst then
ChaosMeteorMacro = "/cqs\\n/cast 狮心(种族特长)\\n/cast 血性狂怒(种族特长)\\n/use 10\\n/use 13\\n/use 14\\n"..ChaosMeteorMacro
end

local ActionList = {
{ 688, "spell", "召唤小鬼" },
{ 47893, "spell", "邪甲术" },
{ 57946, "spell", "生命分流"},
{ 47867, "spell", "厄运诅咒"},
{ 61290, "spell", "暗影烈焰"},
{ 47827, "macro", "/cast 暗影灼烧\\n/petattack [combat]\\n/cast [@pettarget,exists] 火焰箭", GetSpellTexture("暗影灼烧") },
{ 1295386, "macro", ChaosMeteorMacro, GetSpellTexture("混沌流星") },
{ 17962, "macro", "/cast 燃烧\\n/petattack [combat]\\n/cast [@pettarget,exists] 火焰箭", GetSpellTexture("燃烧") },
{ 47811, "macro", "/cast 献祭\\n/petattack [combat]\\n/cast [@pettarget,exists] 火焰箭", GetSpellTexture("献祭") },
{ 59172, "macro", "/cast 混乱之箭\\n/petattack [combat]\\n/cast [@pettarget,exists] 火焰箭", GetSpellTexture("混乱之箭") },
{ 47809, "macro", "/cast 暗影箭\\n/petattack [combat]\\n/cast [@pettarget,exists] 火焰箭", GetSpellTexture("暗影箭") },
{ 47838, "macro", "/cast 烧尽\\n/petattack [combat]\\n/cast [@pettarget,exists] 火焰箭", GetSpellTexture("烧尽") },
{ 47847, "macro", "/cast [@cursor] 暗影之怒", GetSpellTexture("暗影之怒") },
--[2026-11-04 清单对齐: 4+目标AOE用地狱烈焰(按名施放)]
{ 999007, "macro", "/cast 地狱烈焰", GetSpellTexture("地狱烈焰") },
{ 1122, "macro", "/cast [@cursor] 地狱火", GetSpellTexture("地狱火") },
{ 47813, "spell", "腐蚀术" },
{ 6603, "macro", "/targetenemy [dead][noharm]\\n/startattack\\n/petattack [combat]\\n/cast [@pettarget,exists] 火焰箭" },
}

local lastImmCastTime = 0

local function APLCallback()
local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
--[2026-10-14 地狱火已知判定改GetSpellInfo按名称(任意rank命中即可), 避免ID与角色
-- 所学rank不一致时IsSpellKnown误判导致永不召唤]
local hasInferno = (GetSpellInfo("地狱火") ~= nil) and hgd_env.config.autoInferno
local isCombat = UnitAffectingCombat("player")
local isMoving = GetUnitSpeed("player") > 0
local manaPercent = UnitPower("player", 0) / UnitPowerMax("player", 0) * 100
local playerHP = UnitHealth("player") / UnitHealthMax("player") * 100
local GCD = HGD_getSpellCD(61304) or 0
local now = GetTime()
--[2026-10-12 修复: 混沌流星为引导法术时UnitCastingInfo返回nil, 引导期间castingSpellName丢失,
-- GCD不延长→APL误判空闲继续推荐→引导被打断/按键无效表现为"流星停顿". 加UnitChannelInfo回退覆盖引导]
local castingSpellName, _, _, _, endTimeMs = UnitCastingInfo("player")
if not castingSpellName and UnitChannelInfo then
castingSpellName, _, _, _, endTimeMs = UnitChannelInfo("player")
end
if castingSpellName ~= nil then
GCD = math.max((endTimeMs/1000 - now), GCD)
end
local LTDuration = math.max(0, (HGD_getBuff("player", 63321, "HELPFUL|PLAYER") or 0) - GCD)
local targetDeadTime = HGD_getTargetDeadTime()
local isBoss = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local isSFRange = Engine.getRange("target") <= 10
local isCoDRange = IsSpellInRange("厄运诅咒", "target") == 1
local isNearDown = (isBoss and targetDeadTime < 5)
local ImmDuration = math.max(0, (HGD_getDebuff("target", 47811, "HARMFUL|PLAYER") or 0) - GCD)
local SBDuration = math.max(0, (HGD_getDebuff("target", 29341, "HARMFUL|PLAYER") or 0) - GCD)
local CodDuration = (HGD_getDebuff("target", 47867, "HARMFUL|PLAYER")) or 0
local CorrDuration = math.max(0, (HGD_getDebuff("target", 47813, "HARMFUL|PLAYER") or 0) - GCD)
local SFDuration = math.max(0, (HGD_getDebuff("target", 61291, "HARMFUL|PLAYER") or 0) - GCD)
local _, ShadowCount = HGD_getDebuff("target", 1295140, "HARMFUL|PLAYER")
ShadowCount = ShadowCount or 0
local _, AshCount = HGD_getDebuff("target", 1295144, "HARMFUL|PLAYER")
AshCount = AshCount or 0
local SBCD = HGD_cdOf(47827, GCD)
local ChaosMeteorCD = HGD_cdOf(1295386, GCD)
local ConflagrateCD = HGD_cdOf(17962, GCD)
local ChaosBoltCD = HGD_cdOf(59172, GCD)
local CoDCD = HGD_cdOf(47867, GCD)
local SFCD = HGD_cdOf(61290, GCD)
local ShadowfuryCD = HGD_cdOf(47847, GCD)
local InfernoCD = HGD_cdOf(1122, GCD)
local hastePercent = UnitSpellHaste("player")
local hasteThreshold = 14
local ImmCT = (select(4, GetSpellInfo("献祭")) or 2000) / 1000
local ChaosMeteorCT = ((select(4, GetSpellInfo("混沌流星")) or 3000) / 1000) + 0.1
local ShadowBoltCT = (select(4, GetSpellInfo("暗影箭")) or 2500) / 1000
local IncinerateCT = (select(4, GetSpellInfo("烧尽")) or 2000) / 1000
local BackdraftDur, BackdraftCount = HGD_getBuff("player", 54277, "HELPFUL|PLAYER")
BackdraftDur = BackdraftDur or 0
BackdraftCount = BackdraftCount or 0

if BackdraftDur > 0 and (AshCount + ShadowCount + BackdraftCount < 12) then
ShadowBoltCT = ShadowBoltCT/0.7
IncinerateCT = IncinerateCT/0.7
end

if castingSpellName == "混沌流星" then
ShadowCount = 0
AshCount = 0
ChaosMeteorCD = 8
elseif castingSpellName == "献祭" then
isCombat = true
AshCount = math.min(6, AshCount + 1)

ImmDuration = 15
if lastImmCastTime == 0 then
lastImmCastTime = endTimeMs/1000
end
elseif castingSpellName == "混乱之箭" then
isCombat = true
AshCount = math.min(6, AshCount + 1)
ChaosBoltCD = 12
elseif castingSpellName == "暗影箭" then
isCombat = true
ShadowCount = math.min(6, ShadowCount + 1)
elseif castingSpellName == "烧尽" then
isCombat = true
AshCount = math.min(6, AshCount + 1)
end
if castingSpellName ~= nil and SFDuration > 0 then
ShadowCount = math.min(6, ShadowCount + 1)
end
if (now-lastImmCastTime) < 0.3 then
ImmDuration = 15
else
lastImmCastTime = 0
end

if not isCombat or not UnitExists("target") or not UnitCanAttack("player", "target") or UnitIsDead("target") then
if (HGD_getBuff("player", 47893, "HELPFUL|PLAYER") or 0) < 300 then
return 47893
end
if not isCombat and not IsMounted() and (not UnitExists("pet") or UnitIsDead("pet")) then
return 688
end
--[2026-10-08 v0.2 Bug修复: 毁灭术脱战分流阈值从85%降到30%]
if manaPercent <= getAdaptiveManaThreshold(30) then
return 57946
end
if not isMoving then

return 47809
end
return 6603
end

--[2026-11-02 对齐参考口径: 缺蓝分流(≤20%)去TTD门独立成行;
-- buff分流(63321<3s, 对齐参考auraRemaining<3s, 原max(3,流星CD)提前刷新白耗GCD)保留TTD>10门与原流星窗口门]
if manaPercent <= getAdaptiveManaThreshold(20) and playerHP > 40 then
return 57946
end
if LTDuration <= 3 and targetDeadTime > 10
and (SBDuration <= ChaosMeteorCD or SBDuration > ChaosMeteorCT+3) and playerHP > 40 then
return 57946
end

--[2026-11-04 清单对齐: 4+目标AOE分支(置于单体链之前)——暗影烈焰群叠2层印记→地狱烈焰快叠至5层→
-- 层数满足且暗影灼伤(29341)窗内打混沌流星(复用现有流星门控: SBDuration>ChaosMeteorCT且流星CD就绪)]
if Engine.getAOECount() >= 4 then
if ShadowCount < 2 and SFCD <= CastWindow and isSFRange then
return 61290
end
if ShadowCount < 5 and not isMoving then
return 999007
end
if ShadowCount >= 5 and SBDuration > ChaosMeteorCT and ChaosMeteorCD <= CastWindow then
return 1295386
end
end

if ImmDuration > 0 and (hastePercent >= hasteThreshold or (isSFRange and SFCD < 5)) and ChaosMeteorCD > 6 and ChaosMeteorCD <= 8
and ConflagrateCD <= CastWindow and SBCD > 3 and SBCD < 7 then
return 17962
end

if (ImmDuration > 0 and ConflagrateCD <= CastWindow and AshCount < 6) then
return 17962
end

--[2026-11-02 对齐核心循环口径: 厄运TTD门70→60(remainingTime>60s); 去(isMoving or ChaosMeteorCD>0)私门
-- (参考无此门; 且混沌流星未进CD时该门永不成立, 模拟器流星CD恒0→全程0厄运)]
if isBoss and targetDeadTime > 60 and CodDuration <= getAdaptiveRefreshWindow() and CoDCD <= CastWindow and isCoDRange then
return 47867
end

if isMoving then
if SBCD <= CastWindow and (AshCount + ShadowCount >= getAdaptiveAOEThreshold(6)) then
return 47827
end
if SFCD <= CastWindow and isSFRange then
return 61290
end
if CorrDuration <= getAdaptiveRefreshWindow() then
return 47813
end
if manaPercent <= 85 and targetDeadTime > 10 then
return 57946
end
end

if isNearDown then
if SBCD <= CastWindow then
return 47827
end
if (SBDuration >= ChaosMeteorCT or targetDeadTime < 3) and ChaosMeteorCD <= CastWindow and ShadowCount + AshCount >= getAdaptiveAOEThreshold(4) then
return 1295386
end
if SFCD <= CastWindow and isSFRange and targetDeadTime < 1 then
return 61290
end
end

if SBDuration > ChaosMeteorCT and ChaosMeteorCD <= CastWindow then
if (ShadowCount >= 6 and AshCount >= 6 )
or (ShadowCount + AshCount >= getAdaptiveAOEThreshold(10) and SBDuration < ChaosMeteorCT + 1) then
return 1295386
end
end

if hasInferno and isBoss and targetDeadTime > 20 and targetDeadTime < 65 and InfernoCD <= CastWindow and GetItemCount(5565) > 0 then
return 1122
end

if (ImmDuration + 0.05 < ImmCT + getAdaptiveRefreshWindow() and targetDeadTime >= 5) then
return 47811
end

if SFCD <= CastWindow and isSFRange
and ((AshCount <= 4 or ShadowCount <= 4) and (SBDuration > ChaosMeteorCD and (SBDuration <= ((6-AshCount)*IncinerateCT + (6-ShadowCount)*ShadowBoltCT + ChaosMeteorCT)))
or (AshCount <= 4 and ShadowCount <= 4 and hastePercent < hasteThreshold)
or (AshCount <= 3 and ShadowCount <= 3 and SBCD <= CastWindow and ChaosMeteorCD <= 0)) then
return 61290
end

if ChaosBoltCD <= CastWindow and AshCount < 6 then
return 59172
end

if ShadowfuryCD <= CastWindow and ShadowCount <= getAdaptiveAOEThreshold(4) and SBDuration > ChaosMeteorCD
and ((SBDuration <= ((6-AshCount)*IncinerateCT + (6-ShadowCount)*ShadowBoltCT + ChaosMeteorCT + 1.5)) or hastePercent < hasteThreshold) then
return 47847
end

if SBCD <= CastWindow and (ImmDuration >= ImmCT + ChaosMeteorCT + 0.5)
and ((AshCount + ShadowCount >= getAdaptiveAOEThreshold(5) and ((hastePercent > hasteThreshold+8) or (ConflagrateCD < 4) or (ShadowfuryCD < 4)))
or (AshCount + ShadowCount >= getAdaptiveAOEThreshold(6) and hastePercent > hasteThreshold)
or (AshCount + ShadowCount >= getAdaptiveAOEThreshold(7))) then
return 47827
end

if ShadowCount <= AshCount and ShadowCount <= 5
and (ShadowCount <= 3 or (6-ShadowCount)*ShadowBoltCT < SBCD+(150/(100+hastePercent))) then
return 47809
end

if ShadowCount >= 4 and ImmDuration - ImmCT < (ChaosMeteorCT + (6-ShadowCount)*ShadowBoltCT)
and (AshCount == 5 or (AshCount == 3 and ConflagrateCD < ImmCT))
and targetDeadTime >= 5 then
return 47811
end

if AshCount <= 5 and (AshCount <= 3 or (6-AshCount)*IncinerateCT < ConflagrateCD+(150/(100+hastePercent))) then
return 47838
end

if(GCD < CastWindow) then
return 47809
else
return 6603
end
end

HuaGuDuo.APL_DestroWarlock = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "毁灭术士",
config = config,
Specials = {},
key = "WARLOCK:DESTRUCTION",
debug = function() return "毁灭术士" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.WARLOCK = HuaGuDuo.APLs.WARLOCK or {}
HuaGuDuo.APLs.WARLOCK.DESTRUCTION = HuaGuDuo.APL_DestroWarlock
return HuaGuDuo.APL_DestroWarlock
