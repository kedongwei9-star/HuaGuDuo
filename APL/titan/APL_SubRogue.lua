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
if HuaGuDuo.APL_SubRogue then return HuaGuDuo.APL_SubRogue end
local config = { autoBomb=true,autoBurst=true,autoExposeArmor=true,autoKick=true,autoTricksTrade=true,smartAOE=true }
local hgd_env = { config = config }
local HGDParam = hgd_env

local function getAdaptiveEnergyThreshold(base)
local gearScore = Engine.getGearScore() or 0
if gearScore > 250 then return base - 10 end
if gearScore > 225 then return base - 5 end
return base
end

local function getAdaptiveAOEThreshold(base)
local haste = Engine.getHastePercent() or 0
local gearScore = Engine.getGearScore() or 0
local reduction = haste / 100 * 0.2
if gearScore > 250 then reduction = reduction + 0.1 end
return math.max(2, math.floor(base * (1 - reduction)))
end

local ShadowStepBlacklist = {
["奥"] = true,
["拉格纳罗斯"] = true,

["塔迪乌斯"] = true,
["鱼斯拉"] = true,
["萨菲隆"] = true,
["辛达苟萨"] = true,
["奥妮克希亚"] = true,
["海里昂"] = true,
["菲米斯"] = true,
["科隆加恩"] = true,
["尤格-萨隆"] = true,
["克苏恩"] = true,
["克苏恩之眼"] = true,
["基尔加丹"] = true,
}

local VanishBlacklist = {
["费尔根"] = true,
["迈克斯纳"] = true,
["斯塔拉格"] = true,
["萨菲隆"] = true,

["维斯匹隆"] = true,
["鲜血女王兰娜瑟尔"] = true,
["观察者奥尔加隆"] = true,

["普崔塞德教授"] = true,
["冰吼"] = true,

}

local NoBackList = {
["塔迪乌斯"] = true,
["科隆加恩"] = true,
}

local MutiTargetEncounterIDlist = {
[1121] = true,
[789] = true,
[633] = true,
[637] = true,
[641] = true,
[626] = true,
[649] = true,
[653] = true,
[652] = true,
[655] = true,
[727] = true,
[1193] = true,
[1137] = true,
[750] = true,
[1090] = true,
[1100] = true,
[1096] = true,
[1133] = true,
[1138] = true,
[733] = true,
[1110] = true,
}

local CurrentEncounterID = 0
local intoSmartAOE = false
local FoKCount = 0

local ID = {
Kick = 1766,
Ambush = 48691,
Envenom = 57993,
Eviscerate = 48668,
FanOfKnives = 51723,
Premeditation = 14183,
Redirect = 1282540,
Vanish = 26889,
Shadowstep = 36554,
Hemorrhage = 48660,
Garrote = 1284409,
Backstab = 48657,
Rupture = 48672,
SliceAndDice = 6774,
ExposeArmor = 8647,
BladeFlurry = 13877,
ShadowDance = 51713,
Stealth = 1784,
TricksOfTrade = 57934,
DeathImprint = 1284398,
GhostlyStrike = 14278,
Preparation = 14185,
TricksOfTradeBuff = 59628,
MasterOfSubtlety = 31665,
RedirectCharge = 1282539,
SunderArmor = 7386,
T9Buff = 67210,
}

local ActionList = {
{ ID.ShadowDance, "macro", "/cqs\\n/use 10\\n/cast 狮心\\n/cast 石像形态\\n/cast 血性狂怒\\n/cast 狂暴\\n/cast 暗影之舞\\n/cqs", GetSpellTexture("暗影之舞") },
{ ID.BladeFlurry, "macro", "/cqs\\n/use 10\\n/cast 狮心\\n/cast 石像形态\\n/cast 血性狂怒\\n/cast 狂暴\\n/cast 剑刃乱舞\\n/cqs", GetSpellTexture("剑刃乱舞") },
{ ID.Eviscerate, "spell", "刺骨" },
{ ID.SliceAndDice, "spell", "切割" },
{ ID.Hemorrhage, "spell", "出血" },
{ ID.Backstab, "spell", "背刺" },
{ ID.TricksOfTrade, "macro", "/cast [@focus,help,exists][@targettarget,help] 嫁祸诀窍", GetSpellTexture("嫁祸诀窍") },
{ ID.Redirect, "spell", "转嫁" },
{ ID.Rupture, "spell", "割裂" },
{ ID.Garrote, "spell", "Garrote" },
{ ID.ExposeArmor, "spell", "破甲" },
{ ID.DeathImprint, "spell", "死亡印记" },
{ ID.Ambush, "spell", "伏击" },
{ ID.Vanish, "spell", "消失" },
{ ID.Premeditation, "spell", "预谋" },
{ ID.Shadowstep, "spell", "暗影步" },
{ ID.Stealth, "spell", "潜行" },
{ ID.Envenom, "spell", "毒伤" },
{ ID.FanOfKnives, "spell", "刀扇" },
{ ID.GhostlyStrike, "spell", "鬼魅攻击" },
{ ID.Preparation, "spell", "伺机待发" },
{ 13, "item", 13 },
{ 14, "item", 14 },
{ -112, "item", 10 },
{ -113, "macro", "/use 菊花茶", 132819 },
{ -114, "macro", "/cqs\\n/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹\\n/cqs", 133035 },
{ 6603, "macro", "/startattack" },
}

local function IsMainHandDagger()
local itemID = GetInventoryItemID("player", INVSLOT_MAINHAND)
if not itemID then return false end
--[2026-12-30 APL审计: 同 CombatRogue —— GetItemInfoInstant 是 5.x API, 3.3.5 无此全局,
-- 直调每拍抛错 → 推荐被 pcall 兜底清空. 特性探测 + GetItemInfo 字符串回退.]
if type(GetItemInfoInstant) == "function" then
local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(itemID)
return classID == 2 and subclassID == 15
end
if type(GetItemInfo) == "function" then
local _, _, _, _, _, class, subclass = GetItemInfo(itemID)
return class == "武器" and subclass == "匕首"
end
return false
end

local function getEnemyCount(dist)

return Engine.getAOECount()
end

local function getHPPercent(unit)
unit = unit or "target"
if not UnitExists(unit) then return 0 end
local m = UnitHealthMax(unit)
if m == 0 then return 0 end
return (UnitHealth(unit) / m) * 100
end

--[2026-10-14 修复rank失配: 潜行1784(rank1,max=1787)/破甲攻击7386(rank5,max=47467)
-- 检测点改按名称(免疫rank重映射); 名称CD不走HGD_getSpellCD(Engine.getSpellCD对字符串做<=0比较会报错), 用本地cdOf]
local function cdOf(name)
local start, duration = GetSpellCooldown(name)
if not start or start == 0 then return 0 end
return math.max(0, start + duration - GetTime())
end

local function APLCallback()
local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local NextSpellID = 6603
local inCombat = UnitAffectingCombat("player")
local StealthDur = HGD_getBuff("player", "潜行", "HELPFUL|PLAYER") or 0
local StealthCD = cdOf("潜行")

if not inCombat and StealthDur <= 0 and StealthCD <= 0 then
return ID.Stealth
end

if not UnitExists("target") or not UnitCanAttack("player", "target") or UnitIsDead("target") then
return 6603
end

local inMeleeRange = (IsSpellInRange("出血", "target") == 1)
local GCD = HGD_getSpellCD(61304)
local _, _rcRaw = HGD_getBuff("player", ID.RedirectCharge, "HELPFUL|PLAYER")
local RedirectCount = _rcRaw or 0
local EnergyMax = UnitPowerMax("player", 3)
local Energy = math.min(EnergyMax, UnitPower("player", 3) + math.ceil(GCD*10))
if math.max(0, (HGD_getBuff("player", ID.T9Buff, "HELPFUL|PLAYER") or 0) - GCD) > CastWindow then
Energy = Energy + 40
end
local CP = GetComboPoints("player", "target")
local TargetDeadTime = HGD_getTargetDeadTime()
local HpPct = getHPPercent("target")
local TargetExecuteTime = (HpPct < 35) and 999 or HGD_getTargetDeadTime(35)
local inBossFight = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
local isMoving = GetUnitSpeed("player") > 0
--[2026-11-22 AOE启动修复] 同战斗贼: intoSmartAOE 只能由刀扇命中点亮且刀扇只在AOE时推荐 → 死锁.
if HGDParam.config.smartAOE and not intoSmartAOE and getEnemyCount(8) >= getAdaptiveAOEThreshold(3) then intoSmartAOE = true end
if intoSmartAOE and (getEnemyCount(8) < 3) then intoSmartAOE = false end
local AOECount = getEnemyCount(5)
local KickCD = HGD_getSpellCD(ID.Kick)
local ShadowstepCD = HGD_getSpellCD(ID.Shadowstep)
local BladeFlurryCD = HGD_cdOf(ID.BladeFlurry, GCD)
local ShadowDanceCD = HGD_getSpellCD(ID.ShadowDance)
local PremeditationCD = HGD_getSpellCD(ID.Premeditation)
local VanishCD = HGD_getSpellCD(ID.Vanish)
local TricksOfTradeCD = HGD_cdOf(ID.TricksOfTrade, GCD)
local DeathImprintCD = HGD_cdOf(ID.DeathImprint, GCD)
local GhostlyStrikeCD = HGD_cdOf(ID.GhostlyStrike, GCD)
local PreparationCD = HGD_cdOf(ID.Preparation, GCD)

local MoSDur = math.max(0, (HGD_getBuff("player", ID.MasterOfSubtlety, "HELPFUL|PLAYER") or 0) - GCD)
local ToTDur = math.max(0, (HGD_getBuff("player", ID.TricksOfTradeBuff, "HELPFUL|PLAYER") or 0) - GCD)
local SnDDur = math.max(0, (HGD_getBuff("player", ID.SliceAndDice, "HELPFUL|PLAYER") or 0) - GCD)
local ShadowDanceDur = math.max(0, (HGD_getBuff("player", ID.ShadowDance, "HELPFUL|PLAYER") or 0) - GCD)
local BladeFlurryDur = math.max(0, (HGD_getBuff("player", ID.BladeFlurry, "HELPFUL|PLAYER") or 0) - GCD)
local hasBloodlust = (((HGD_getBuff("player", 2825, "HELPFUL") or 0) > 0) or ((HGD_getBuff("player", 32182, "HELPFUL") or 0) > 0))

local RuptureDur = math.max(0, (HGD_getDebuff("target", ID.Rupture, "HARMFUL|PLAYER") or 0) - GCD)
local GarroteDur = math.max(0, (HGD_getDebuff("target", ID.Garrote, "HARMFUL|PLAYER") or 0) - GCD)
local DIDur = math.max(0, (HGD_getDebuff("target", ID.DeathImprint, "HARMFUL|PLAYER") or 0) - GCD)
local EADur = math.max(
math.max(0, (HGD_getDebuff("target", ID.ExposeArmor, "HARMFUL") or 0) - GCD),
math.max(0, (HGD_getDebuff("target", "破甲攻击", "HARMFUL") or 0) - GCD)
)
local tricksReady = HGDParam.config.autoTricksTrade and TricksOfTradeCD <= CastWindow and IsInGroup()
and ((RuptureDur > 1 and SnDDur >= 1 and ShadowDanceDur <= 0) or StealthDur > 0)
and ((UnitExists("focus") and UnitIsFriend("player", "focus") and not UnitIsDead("focus") and not UnitIsUnit("focus", "player") and (IsSpellInRange("嫁祸诀窍", "focus") == 1))
or (UnitExists("targettarget") and UnitIsFriend("player", "targettarget") and not UnitIsDead("targettarget") and not UnitIsUnit("targettarget", "player") and (IsSpellInRange("嫁祸诀窍", "targettarget") == 1)))

for i = 1, 1 do

if PremeditationCD <= CastWindow and (ShadowDanceDur > 0 or StealthDur > 0)
and (CP+RedirectCount <= 3 or (CP <= 3 and CP+2 >= RedirectCount)) then
NextSpellID = ID.Premeditation
break
end

if inCombat and inBossFight then

if ((AOECount >= 2 and BladeFlurryDur > 0 and ((CP >= 3 and BladeFlurryDur <= 1) or CP >= 5))
or (CP >= 5 and DIDur > 0 and DIDur <= 0.5)
or (CP >= 4 and ShadowDanceDur > 0 and DIDur > 0)) then
NextSpellID = ID.Eviscerate
break
end

if ShadowDanceDur > 0 and ShadowDanceDur <= 1 and Energy >= getAdaptiveEnergyThreshold(40) and DIDur > 0 then
NextSpellID = ID.Ambush
break
end
end

if CP >= 1 and TargetDeadTime >= 5 and ShadowDanceDur <= 0
and (CP + DIDur*0.8 + math.min(DIDur-1, (Energy+DIDur*10-40)/30) <= 5)
and (SnDDur <= 0 or (SnDDur <= 3 and BladeFlurryDur <= 0 and MoSDur <= 0 and ToTDur <= 0))then
NextSpellID = ID.SliceAndDice
break
end

if (HGDParam.config.autoKick) and (inCombat) and (Energy >= 25) and (KickCD <= CastWindow) then
--[2026-10-20 H2修复: 本客户端UnitCastingInfo第8位=notInterruptible(第9位为castingSpellID,
-- 数字恒真→读条永不踢); UnitChannelInfo第7位=notInterruptible(原第9位恒nil→不可打断也踢)]
local casting, _, _, _, _, _, _, notInterruptible = UnitCastingInfo("target")
if not casting then
casting, _, _, _, _, _, notInterruptible = UnitChannelInfo("target")
end
if casting and (not notInterruptible) then
NextSpellID = ID.Kick
break
end
end

if SnDDur > CastWindow and RedirectCount > CP then
NextSpellID = ID.Redirect
break
end

if inBossFight and tricksReady and TargetExecuteTime >= 10 then
NextSpellID = ID.TricksOfTrade
break
end

if CP >= 5 then
if RuptureDur <= 0 and StealthDur <= 0 and ShadowDanceDur <= 0 and TargetDeadTime > 10 then
NextSpellID = ID.Rupture
break
end
--[2026-11-02 对齐参考口径: 死亡印记只需切割>=2s(原RuptureDur>6.4门在能量经济下永假→死亡印记/影舞/消失/剔骨全链锁死)]
if DeathImprintCD <= CastWindow and DIDur <= 0 and SnDDur >= 2 and TargetDeadTime > 7 then
NextSpellID = ID.DeathImprint
break
end
if (DIDur > 0 or TargetDeadTime <= 10 or (RuptureDur <= (6+CastWindow) and RuptureDur > 0)) then
NextSpellID = ID.Eviscerate
break
end
end

if not intoSmartAOE and HGDParam.config.autoExposeArmor and inBossFight and CP > 0 and CP <= 3
and EADur <= 1 and TargetDeadTime >= CP*6*0.75
and StealthDur <= 0 and ShadowDanceDur <= 0 and MoSDur <= 0 then
NextSpellID = ID.ExposeArmor
break
end

if intoSmartAOE then
--[2026-11-22] 敏锐没有剑刃乱舞(战斗天赋), 原分支在AOE时会推荐未学技能; 去掉该分支并补能量门:
-- 能量不足时回落正常循环攒能量, 避免被"零失败"门换成白刀后整场只剩平砍.
if Energy >= 50 and HGD_getSpellCD(ID.FanOfKnives) <= CastWindow then
NextSpellID = ID.FanOfKnives
break
end
end

if HGDParam.config.autoBurst and inBossFight and inCombat and StealthDur <= 0 and inMeleeRange then

if MutiTargetEncounterIDlist[CurrentEncounterID] and (AOECount >= getAdaptiveAOEThreshold(2)) and BladeFlurryCD <= CastWindow and SnDDur >= 3 then
NextSpellID = ID.BladeFlurry
break
end

if (inBossFight and PreparationCD < CastWindow
and ShadowDanceDur <= 0 and StealthDur <= 0 and GarroteDur <= 0 and HpPct < 35
and VanishCD > 15 and BladeFlurryCD > 15 and ShadowstepCD > 5)
then
NextSpellID = ID.Preparation
break
end

--[2026-10-12 修复: 饰品直推纳入"主动饰品"开关(autoTrinket), 关闭后不再自动推荐使用饰品]
local autoTrinketOn = (not HuaGuDuoDB) or (HuaGuDuoDB.autoTrinket ~= false)
local trinket1Id = HuaGuDuo.Engine.getInventoryItemID(13)
if autoTrinketOn and trinket1Id and (HGD_getItemCD(13) <= CastWindow) then
if trinket1Id ~= 19954 or (Energy < getAdaptiveEnergyThreshold(40) and (ShadowDanceDur > 0 or MoSDur > 0)) then
NextSpellID = 13
break
end
end
local trinket2Id = HuaGuDuo.Engine.getInventoryItemID(14)
if autoTrinketOn and trinket2Id and (HGD_getItemCD(14) <= CastWindow) then
if trinket2Id ~= 19954 or (Energy < getAdaptiveEnergyThreshold(40) and (ShadowDanceDur > 0 or MoSDur > 0)) then
NextSpellID = 14
break
end
end

if Energy < getAdaptiveEnergyThreshold(40) and (ShadowDanceDur > 0 or MoSDur > 0)
and GetItemCount(7676) > 0 and HGD_getItemCD(7676) <= 0 then
return -113
end

if not intoSmartAOE and TargetExecuteTime >= 15 and SnDDur >= 6 then
if VanishCD <= CastWindow and MoSDur <= 0
and not VanishBlacklist[UnitName("target")] and Energy >= getAdaptiveEnergyThreshold(30) and CP <= 2
and ((RuptureDur > 1 and DIDur > 1) or BladeFlurryDur > 3) then
NextSpellID = ID.Vanish
break
end
--[2026-11-02 对齐参考口径: 影舞只需割裂激活+高能量(原DIDur>1门与8s印记窗错配, 180s仅1次影舞);
-- 再去CP<=3门(参考无): HaT被动CP流使攒能期CP必超3→影舞永被堵]
if ShadowDanceCD <= CastWindow and (Energy >= (getAdaptiveEnergyThreshold(90)-(ToTDur+MoSDur*3)*2))
and (RuptureDur > 1 and SnDDur > 1)
and (MoSDur > 0 or VanishCD > 15)then
NextSpellID = ID.ShadowDance
break
end
end

if (HGD_getItemCD(10) <= 0) then
NextSpellID = -112
break
end

if HGDParam.config.autoBomb
and ((GetItemCount(41119) > 0 and HGD_getItemCD(41119) <= 0)
or (GetItemCount(42641) > 0 and HGD_getItemCD(42641) <= 0)) then
NextSpellID = -114
break
end
end

--[2026-11-02 伏击能量门: 潜行/影舞期无门直推伏击→锁喉替换后power连卡7次(实测), 加门后落空转池化]
if (StealthDur > 0 or (ShadowDanceDur > 0 and CP < 5)) and Energy >= 65 then
NextSpellID = ID.Ambush
break
end

if CP < 5 then

if TargetDeadTime <= 2 and CP >= 3 then
NextSpellID = ID.Envenom
break
end

--[2026-10-13 APL校准: 补背刺填充分支, 对齐参考收尾填充组(死亡印记窗口剩余2.5~4.5s内背刺优先于出血); 加匕首与背刺黑名单守卫防不可施放推荐]
if CP <= 3 and ShadowDanceDur <= 0 and ShadowDanceCD > 4
and not (VanishCD <= CastWindow and PreparationCD <= CastWindow)
and Energy >= getAdaptiveEnergyThreshold(55) and DIDur >= 2.5 and DIDur <= 4.5
and IsMainHandDagger() and not NoBackList[UnitName("target")] then
NextSpellID = ID.Backstab
break
end

local EnergyRes = EnergyMax - getAdaptiveEnergyThreshold(10)
if (CP <= 3 and ShadowDanceCD > 4 and VanishCD > 4 and BladeFlurryCD > 4)
or RuptureDur <= 1 or SnDDur <= 1 or DIDur <= 1 then
EnergyRes = EnergyRes - 20
end
if CP <= 4 and RuptureDur > 7 and RuptureDur <= 11 and DIDur <= 0 then
EnergyRes = EnergyRes - 20
end
--[2026-11-02 对齐参考口径"影舞前攒能": 影舞将就绪且条件齐时不再用出血泄能(原EnergyRes=70永远攒不到影舞门90→影舞180s仅1次)]
local poolForDance = HGDParam.config.autoBurst and StealthDur <= 0 and TargetExecuteTime >= 15
and ShadowDanceCD <= 2 and RuptureDur > 1 and SnDDur > 1
if (Energy >= EnergyRes and ShadowDanceDur <= 0 and not poolForDance) or (Energy >= EnergyMax-5) or (TargetDeadTime <= 4) then
NextSpellID = ID.Hemorrhage
break
end
end
end

if ShadowstepCD <= CastWindow and not ShadowStepBlacklist[UnitName("target")]
and ((NextSpellID == ID.Ambush or NextSpellID == ID.Eviscerate)
or (not inMeleeRange and NextSpellID ~= 6603 and NextSpellID ~= ID.Premeditation and NextSpellID ~= ID.Redirect
and NextSpellID ~= ID.Stealth and NextSpellID ~= ID.SliceAndDice and NextSpellID ~= ID.TricksOfTrade
and NextSpellID ~= ID.ExposeArmor and NextSpellID ~= ID.DeathImprint)) then
NextSpellID = ID.Shadowstep
end

--[2026-11-02 锁喉替换加dot门(对齐参考"锁喉只在未激活时"): 原无匕首守卫绕过GarroteDur→潜行/影舞期锁喉连发吞dot(实测剪裁12~17);
-- 无匕首且锁喉在跳时回落出血(伏击/背刺无匕首不可施放)]
if NextSpellID == ID.Ambush then
local noDaggerOrNoBack = (not IsMainHandDagger()) or NoBackList[UnitName("target")]
if GarroteDur <= 0 and (noDaggerOrNoBack
or (TargetDeadTime > 20 and RuptureDur > 0 and BladeFlurryDur <= 0)) then
NextSpellID = ID.Garrote
elseif noDaggerOrNoBack then
NextSpellID = ID.Hemorrhage
end
end

if NextSpellID == ID.Hemorrhage and GhostlyStrikeCD < CastWindow and isMoving then
NextSpellID = ID.GhostlyStrike
end

return NextSpellID
end

local Manager = CreateFrame("Frame", "HuaGuDuo_SubRogue_Manager", UIParent)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:RegisterEvent("ENCOUNTER_START")
Manager:RegisterEvent("ENCOUNTER_END")
Manager:SetScript("OnEvent", function(self, event, ...)
if event == "COMBAT_LOG_EVENT_UNFILTERED" then
local _, subEvent, _, srcGUID, _, _, _, _, _, _, _, spellID = CLEU()
if ((srcGUID == UnitGUID("player")) and (subEvent == "SPELL_DAMAGE" or subEvent == "SPELL_MISSED")) then
if HGDParam.config.smartAOE then
if(spellID == ID.FanOfKnives) then
FoKCount = FoKCount + 1
if (FoKCount > 2) then
intoSmartAOE = true
else
intoSmartAOE = false
end
elseif (spellID == ID.Hemorrhage) then
intoSmartAOE = false
end
end
elseif (UnitAffectingCombat("player") and (srcGUID == UnitGUID("player")) and ( subEvent == "SPELL_CAST_SUCCESS")) then
if(spellID == ID.FanOfKnives) then
FoKCount = 0
end
end
elseif event == "ENCOUNTER_START" then
local encounterID = ...
if encounterID and encounterID > 0 then
CurrentEncounterID = encounterID
else
CurrentEncounterID = 0
end
elseif event == "ENCOUNTER_END" then
CurrentEncounterID = 0
end
end)

HuaGuDuo.APL_SubRogue = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "敏锐潜行者",
config = config,
Specials = {},
key = "ROGUE:SUBTLETY",
debug = function() return "敏锐潜行者" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.ROGUE = HuaGuDuo.APLs.ROGUE or {}
HuaGuDuo.APLs.ROGUE.SUBTLETY = HuaGuDuo.APL_SubRogue
return HuaGuDuo.APL_SubRogue

