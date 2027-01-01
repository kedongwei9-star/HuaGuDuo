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
if HuaGuDuo.APL_CombatRogue then return HuaGuDuo.APL_CombatRogue end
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

local intoSmartAOE = false
local FoKCount = 0

--[2026-11-04 清单对齐: 仿SubRogue L42-55/L150-155补消失黑名单与主手匕首检测(消失→锁喉分支守卫)]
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

local function IsMainHandDagger()
local itemID = GetInventoryItemID("player", INVSLOT_MAINHAND)
if not itemID then return false end
--[2026-12-30 APL审计: GetItemInfoInstant 是 5.x 的 API, 泰坦(3.3.5)没有这个全局, 直接调用会在每个
-- 决策拍抛 "attempt to call a nil value", 被 Executor 的 pcall 兜底后整块推荐落空. 改为特性探测,
-- 回退到 3.x 的 GetItemInfo(第6/7位是本地化 class/subclass 字符串). 未缓存时它返回 nil,
-- 本拍降级为"非匕首", 下一拍再判, 不抛错.]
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

local ID = {
Kick = 1766,
Envenom = 57993,
Eviscerate = 48668,
FanOfKnives = 51723,
Redirect = 1282540,
Rupture = 48672,
SliceAndDice = 6774,
ExposeArmor = 8647,
BladeFlurry = 13877,
Stealth = 1784,
TricksOfTrade = 57934,
KillingSpree = 51690,
AdrenalineRush = 13750,
SinisterStrike = 48638,
TricksOfTradeBuff = 59628,
RedirectCharge = 1282539,
SunderArmor = 7386,
T9Buff = 67210,
Hemorrhage = 48660,
--[2026-11-04 清单对齐: 补消失/锁喉ID(锁喉为泰坦自定义ID, 与SubRogue一致)]
Vanish = 26889,
Garrote = 1284409,
}

local ActionList = {
{ ID.BladeFlurry, "macro", "/cqs\\n/use 10\\n/cast 狮心\\n/cast 石像形态\\n/cast 血性狂怒\\n/cast 狂暴\\n/cast 剑刃乱舞\\n/cqs", GetSpellTexture("剑刃乱舞") },
{ ID.Eviscerate, "spell", "刺骨" },
{ ID.SliceAndDice, "spell", "切割" },
{ ID.SinisterStrike, "spell", "影袭" },
{ ID.TricksOfTrade, "macro", "/cast [@focus,help,exists][@targettarget,help] 嫁祸诀窍", GetSpellTexture("嫁祸诀窍") },
{ ID.Redirect, "spell", "转嫁" },
{ ID.Rupture, "spell", "割裂" },
{ ID.ExposeArmor, "spell", "破甲" },
{ ID.Stealth, "spell", "潜行" },
--[2026-11-04 清单对齐: ActionList补消失/锁喉条目, 供引擎解析显示]
{ ID.Vanish, "spell", "消失" },
{ ID.Garrote, "spell", "锁喉" },
{ ID.Envenom, "spell", "毒伤" },
{ ID.FanOfKnives, "spell", "刀扇" },
{ ID.KillingSpree, "spell", "杀戮盛筵" },
{ ID.AdrenalineRush, "spell", "冲动" },
{ 13, "item", 13 },
{ 14, "item", 14 },
{ -112, "item", 10 },
{ -113, "macro", "/use 菊花茶", 132819 },
{ -114, "macro", "/cqs\\n/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹\\n/cqs", 133035 },
{ 6603, "macro", "/startattack" },
}

local function getEnemyCount(dist)

return Engine.getAOECount()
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

local inMeleeRange = (IsSpellInRange("影袭", "target") == 1)
local GCD = HGD_getSpellCD(61304)
local _, _rcRaw = HGD_getBuff("player", ID.RedirectCharge, "HELPFUL|PLAYER")
local RedirectCount = _rcRaw or 0
local EnergyMax = UnitPowerMax("player", 3)
local Energy = math.min(EnergyMax, UnitPower("player", 3) + math.ceil(GCD*12.5))
if math.max(0, (HGD_getBuff("player", ID.T9Buff, "HELPFUL|PLAYER") or 0) - GCD) > CastWindow then
Energy = Energy + 40
end
local CP = GetComboPoints("player", "target")
local TargetDeadTime = HGD_getTargetDeadTime()
local inBossFight = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
--[2026-11-22 AOE启动修复] 原 intoSmartAOE 只能由"刀扇命中≥3"点亮, 而刀扇又只在 intoSmartAOE 时推荐
-- → 死锁: 5个目标也永远不进AOE(全程单体, AOE场景DPS不涨). 改为先按附近敌人数点亮;
-- CLEU里的刀扇命中计数仍用于维持/退出.
if HGDParam.config.smartAOE and not intoSmartAOE and getEnemyCount(8) >= getAdaptiveAOEThreshold(3) then intoSmartAOE = true end
if intoSmartAOE and (getEnemyCount(8) < 3) then intoSmartAOE = false end
local KickCD = HGD_getSpellCD(ID.Kick)
local BladeFlurryCD = HGD_cdOf(ID.BladeFlurry, GCD)
local KillingSpreeCD = HGD_cdOf(ID.KillingSpree, GCD)
local ARCD = HGD_cdOf(ID.AdrenalineRush, GCD)
local ToTCD = HGD_cdOf(ID.TricksOfTrade, GCD)
--[2026-11-04 清单对齐: 消失/锁喉CD(消失→锁喉分支用)]
local VanishCD = HGD_cdOf(ID.Vanish, GCD)
local GarroteCD = HGD_cdOf(ID.Garrote, GCD)

local ToTDur = math.max(0, (HGD_getBuff("player", ID.TricksOfTradeBuff, "HELPFUL|PLAYER") or 0) - GCD)
local SnDDur = math.max(0, (HGD_getBuff("player", ID.SliceAndDice, "HELPFUL|PLAYER") or 0) - GCD)
local BladeFlurryDur = math.max(0, (HGD_getBuff("player", ID.BladeFlurry, "HELPFUL|PLAYER") or 0) - GCD)
local ARDur = math.max(0, (HGD_getBuff("player", ID.AdrenalineRush, "HELPFUL|PLAYER") or 0) - GCD)
if ARDur > 0 then Energy = math.min(EnergyMax, Energy+math.ceil(GCD*10)) end

local RuptureDur = math.max(0, (HGD_getDebuff("target", ID.Rupture, "HARMFUL|PLAYER") or 0) - GCD)
local EADur = math.max(
math.max(0, (HGD_getDebuff("target", ID.ExposeArmor, "HARMFUL") or 0) - GCD),
math.max(0, (HGD_getDebuff("target", "破甲攻击", "HARMFUL") or 0) - GCD)
)
local hasBloodlust = (((HGD_getBuff("player", 2825, "HELPFUL") or 0) > 0) or ((HGD_getBuff("player", 32182, "HELPFUL") or 0) > 0))
local hasToTTarget = ((UnitExists("focus") and UnitIsFriend("player", "focus") and not UnitIsDead("focus") and not UnitIsUnit("focus", "player") and (IsSpellInRange("嫁祸诀窍", "focus") == 1))
or (UnitExists("targettarget") and UnitIsFriend("player", "targettarget") and not UnitIsDead("targettarget") and not UnitIsUnit("targettarget", "player") and (IsSpellInRange("嫁祸诀窍", "targettarget") == 1)))
local tricksReady = HGDParam.config.autoTricksTrade and ToTCD <= CastWindow and IsInGroup()
and ((RuptureDur > 1 and SnDDur >= 1) or StealthDur > 0) and hasToTTarget

for i = 1, 1 do

--[2026-11-02 对齐参考口径: 切割≤1s才补(任意CP); 原按CP缩放提前补会在5CP时抢走割裂/剔骨的连击点]
if CP >= 1 and SnDDur <= 1 and TargetDeadTime >= 2 then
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

if RedirectCount > CP then
NextSpellID = ID.Redirect
break
end

if inBossFight and tricksReady then
NextSpellID = ID.TricksOfTrade
break
end

if not intoSmartAOE and HGDParam.config.autoExposeArmor and inBossFight and CP > 0
and EADur <= 1 and TargetDeadTime >= CP*6*0.75 and StealthDur <= 0 then
NextSpellID = ID.ExposeArmor
break
end

--[2026-11-04 清单对齐: 5CP终结技块(切割补挂+割裂/剔骨)整体前移至爆发块之前(块内行序不变)]
--[2026-11-02 对齐参考口径: 割裂激活且切割将先到期时CP>=3补切割]
if CP >= 3 and RuptureDur > 0 and SnDDur <= RuptureDur and TargetDeadTime > SnDDur + 2 then
NextSpellID = ID.SliceAndDice
break
end

--[2026-11-02 对齐参考口径: 终结技门槛CP>=4, 割裂只在"未激活"时补挂, 剔骨去掉能量池门]
if CP >= 4 then

if RuptureDur <= 0 and StealthDur <= 0
and ((CP >= 5 and SnDDur >= 4 and TargetDeadTime > 10)
or (SnDDur >= 2 and SnDDur < 4 and TargetDeadTime > 8)) then
NextSpellID = ID.Rupture
break
end

--[2026-11-04 清单对齐: 剔骨补破甲门, 目标破甲剩余>=10s或嫁祸激活中(ToTDur>0)才允许(目标将死TargetDeadTime<=4除外)]
if (TargetDeadTime <= 4
or ((EADur >= 10 or ToTDur > 0)
and ((SnDDur >= 4 and RuptureDur >= 6 and ARDur >= 4)
or (SnDDur >= 4 and RuptureDur >= 10)))) then
NextSpellID = ID.Eviscerate
break
end
end

if HGDParam.config.autoBurst and inBossFight and inCombat and StealthDur <= 0 and inMeleeRange then

if BladeFlurryCD <= CastWindow and SnDDur > 3 and Energy >= 25 and CP > 0 then
NextSpellID = ID.BladeFlurry
break
end

if KillingSpreeCD <= CastWindow and Energy < 38 and CP > 0
and (not hasToTTarget or ToTDur > 0 or ToTCD > 10) then
NextSpellID = ID.KillingSpree
break
end

if ARCD <= 0 and KillingSpreeCD > 5 and Energy <= getAdaptiveEnergyThreshold(40)
and (BladeFlurryDur > 0 or BladeFlurryCD > 15) then
NextSpellID = ID.AdrenalineRush
break
end

--[2026-10-12 修复: 饰品直推纳入"主动饰品"开关(autoTrinket), 关闭后不再自动推荐使用饰品]
local autoTrinketOn = (not HuaGuDuoDB) or (HuaGuDuoDB.autoTrinket ~= false)
local trinket1Id = HuaGuDuo.Engine.getInventoryItemID(13)
if autoTrinketOn and trinket1Id and (HGD_getItemCD(13) <= CastWindow) then
if trinket1Id ~= 19954 or (Energy < getAdaptiveEnergyThreshold(40) and (BladeFlurryDur > 0 or ARDur > 0)) then
NextSpellID = 13
break
end
end
local trinket2Id = HuaGuDuo.Engine.getInventoryItemID(14)
if autoTrinketOn and trinket2Id and (HGD_getItemCD(14) <= CastWindow) then
if trinket2Id ~= 19954 or (Energy < getAdaptiveEnergyThreshold(40) and (BladeFlurryDur > 0 or ARDur > 0)) then
NextSpellID = 14
break
end
end

if Energy < getAdaptiveEnergyThreshold(40) and (BladeFlurryDur > 0 or ARDur > 0)
and GetItemCount(7676) > 0 and HGD_getItemCD(7676) <= 0 then
return -113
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

--[2026-11-04 清单对齐: 消失→锁喉独立分支(仿SubRogue L150-155匕首检测/黑名单守卫与L442-450替换写法);
-- 高攻强(>=5000)且低能量(<40)且消失/锁喉可用时推消失, 潜行中接力推锁喉; 无匕首或黑名单BOSS跳过]
if inCombat and inBossFight and inMeleeRange and IsMainHandDagger()
and not VanishBlacklist[UnitName("target")] then
if StealthDur > 0 then
if GarroteCD <= CastWindow then
NextSpellID = ID.Garrote
break
end
elseif HGDParam.config.autoBurst and Energy < 40 and Engine.getAttackPower() >= 5000
and VanishCD <= CastWindow and GarroteCD <= CastWindow then
NextSpellID = ID.Vanish
break
end
end

if intoSmartAOE then
if inBossFight and BladeFlurryCD <= CastWindow and SnDDur >= 3 then
NextSpellID = ID.BladeFlurry
break
end
--[2026-11-22 能量门] 原无条件返回刀扇: 能量不足时被"零失败"门换成白刀 → 整场只剩平砍(实测AOE DPS 1102→444).
-- 能量不够时回落到正常循环攒能量, 够了再继续刀扇.
if Energy >= 50 and HGD_getSpellCD(ID.FanOfKnives) <= CastWindow then
NextSpellID = ID.FanOfKnives
break
end
end

if CP < 5 then

if TargetDeadTime <= 2 and CP >= 3 then
NextSpellID = ID.Envenom
break
end

local EnergyRes = EnergyMax - getAdaptiveEnergyThreshold(25)
if (CP <= 3 and BladeFlurryCD > 4) or RuptureDur <= 1 or SnDDur <= 1 then
EnergyRes = EnergyRes - 20
end
if hasBloodlust then
EnergyRes = EnergyRes - 15
end
if (Energy >= EnergyRes) or (TargetDeadTime <= 4) or (KillingSpreeCD < 4) then
NextSpellID = ID.SinisterStrike
break
end
end

if (Energy >= EnergyMax-5) then
NextSpellID = ID.SinisterStrike
break
end
end

return NextSpellID
end

local Manager = CreateFrame("Frame", "HuaGuDuo_CombatRogue_Manager", UIParent)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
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
end
end)

HuaGuDuo.APL_CombatRogue = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback,
Name = "战斗潜行者",
config = config,
Specials = {},
key = "ROGUE:COMBAT",
debug = function() return "战斗潜行者" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.ROGUE = HuaGuDuo.APLs.ROGUE or {}
HuaGuDuo.APLs.ROGUE.COMBAT = HuaGuDuo.APL_CombatRogue
return HuaGuDuo.APL_CombatRogue

