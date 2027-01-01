--[M3 2026-12-29: APL 运行在 HuaGuDuo.APLEnv 中(缺失 API 走 Compat 桥接, 不写 _G, 不产生 taint)]
setfenv(1, HuaGuDuo.APLEnv.TITAN)
HuaGuDuo = HuaGuDuo or {}
local HuaGuDuo = HuaGuDuo
if HuaGuDuo.APL_MutilateRogue then return HuaGuDuo.APL_MutilateRogue end
local config = { autoBomb=true,autoBurst=true,autoExposeArmor=true,autoKick=true,autoTricksTrade=true }
local hgd_env = { config = config }
local HGDParam = hgd_env
local Engine = HuaGuDuo.Engine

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

local vanishColdBloodBlacklist = {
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

local bleedingDebuffs = {
48574,
49800,
413763,
47465,
48672,
48676,
1284409,
}

--[2026-10-10 Bug修复: 嫁祸推荐后若客户端未放出(焦点/目标目标失效或超距), CD不转门控恒真→永远卡嫁祸.
-- 规则: 首次推荐记时, 3秒内CD仍未转(未放出)则压制8秒; CD转起来(放出成功)清除挂起]
local totPendingSince = nil
local totSuppressUntil = 0

--[2026-10-14 修复rank失配: 潜行1784(rank1,max=1787)/破甲攻击7386(rank5,max=47467)
-- 检测点改按名称(免疫rank重映射); 名称CD不走HGD_getSpellCD(Engine.getSpellCD对字符串做<=0比较会报错), 用本地cdOf]
local function cdOf(name)
local start, duration = GetSpellCooldown(name)
if not start or start == 0 then return 0 end
return math.max(0, start + duration - GetTime())
end

local ActionList = {
{57934, "macro", "/cast [@focus,help,exists][@targettarget,help] 嫁祸诀窍", GetSpellTexture("嫁祸诀窍")},
{1784, "spell", "潜行"},
{1282540, "spell", "转嫁"},
{6774, "spell", "切割"},
{8647, "spell", "破甲"},
{51662, "spell", "血之饥渴"},
{48672, "spell", "割裂"},
{48676, "spell", "锁喉"},
{26889, "spell", "消失"},
{14177, "spell", "冷血"},
{57993, "spell", "毒伤"},
--[2026-11-22 AOE] 刺杀贼原先没有刀扇条目 → 5目标也全程单体. 补刀扇供下面AOE分支使用
{51723, "spell", "刀扇"},
{13877, "spell", "剑刃乱舞"},
{13, "item", 13},
{14, "item", 14},
{-300, "macro", "/cqs\\n/use 10\\n/cast 狮心(种族特长)\\n/cast 狂暴(种族特长)\\n/cast 血性狂怒(种族特长)\\n/cqs", 237576},
{-200, "macro", "/use 菊花茶", 132819},
{-100, "macro", "/cqs\\n/use 通用热力工程炸药\\n/use [@player] 萨隆邪铁炸弹\\n/cqs", 133035},
{1766, "spell", "脚踢"},
{48666, "spell", "毁伤"},
{6603, "macro", "/startattack"}
}

local function APLCallback_RogueAssassinationRotation()
local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local NextSpellID = 6603

for i = 1, 1 do
local isDeepAssa = IsPlayerSpell(51662) or false
local isBladeFlurry = IsPlayerSpell(13877) or false
local GCD = HGD_getSpellCD(61304)
local Energy = math.min(UnitPowerMax("player", 3), UnitPower("player", 3) + math.ceil(GCD*10))
local CP = GetComboPoints("player", "target")
local inMeleeRange = (IsSpellInRange("毁伤", "target") == 1)
local inCombat = UnitAffectingCombat("player")
local inBossFight = ((HuaGuDuo.Engine.inEncounter() or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))

local StealthCD = cdOf("潜行")
local SliceAndDiceCD = HGD_cdOf(6774, GCD)
local VanishCD = HGD_cdOf(26889, GCD)
local ColdBloodCD = HGD_cdOf(14177, GCD)
local EnvenomCD = HGD_cdOf(57993, GCD)
local MutilateCD = HGD_cdOf(48666, GCD)
local TrickOfTheTradeCD = HGD_cdOf(57934, GCD)
local KickCD = HGD_getSpellCD(1766)
local BladeFlurryCD = HGD_cdOf(13877, GCD)
local Trinket1CD = HGD_getItemCD(13)
local Trinket2CD = HGD_getItemCD(14)
local ThistleTeaOK = (HGD_getItemCD(7676) <= 0 and GetItemCount(7676) > 0)
local HungerForBloodCD = HGD_cdOf(51662, GCD)
local RuptureCD = HGD_cdOf(48672, GCD)
local GarroteCD = HGD_cdOf(48676, GCD)

local StealthDuration = HGD_getBuff("player", "潜行", "HELPFUL|PLAYER") or 0
local SliceAndDiceDuration = math.max(0, (HGD_getBuff("player", 6774, "HELPFUL|PLAYER") or 0) - GCD)
local EnvenomDuration = math.max(0, (HGD_getBuff("player", 57993, "HELPFUL|PLAYER") or 0) - GCD)
local ColdBloodBuff = math.max(0, (HGD_getBuff("player", 14177, "HELPFUL|PLAYER") or 0) - GCD)
local ExtinctionDuration = math.max(0, (HGD_getBuff("player", 58427, "HELPFUL|PLAYER") or 0) - GCD)
local BladeFlurryDuration = math.max(0, (HGD_getBuff("player", 13877, "HELPFUL|PLAYER") or 0) - GCD)
local HungerForBloodDuration = math.max(0, (HGD_getBuff("player", 63848, "HELPFUL|PLAYER") or 0) - GCD)
local _, _rcRaw = HGD_getBuff("player", 1282539, "HELPFUL|PLAYER")
local RedirectCount = _rcRaw or 0
--[2026-11-04 清单对齐: 嗜血/英勇(2825/32182)与饰品爆发激活(120sCD主动饰品刚开, CD剩余>100s即处于buff窗)检测, 供爆发期3星毒伤用]
local hasBloodlust = (((HGD_getBuff("player", 2825, "HELPFUL") or 0) > 0) or ((HGD_getBuff("player", 32182, "HELPFUL") or 0) > 0))
local trinketBurstActive = (Trinket1CD > 100) or (Trinket2CD > 100)

local DeadlyPoisonDuration = math.max(0, (HGD_getDebuff("target", 57970, "HARMFUL|PLAYER") or 0) - GCD)

local isBlacklistedTarget = false
local targetName = UnitName("target")
if targetName and vanishColdBloodBlacklist[targetName] then
isBlacklistedTarget = true
end

if (not inCombat) and (StealthDuration <= 0) and (StealthCD <= CastWindow) then
NextSpellID = 1784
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
NextSpellID = 1766
break
end
end

--[2026-11-22 AOE] 3目标以上优先刀扇(耗50能量); 能量不足回落正常循环攒能量,
-- 不能无条件返回(会被零失败门换成白刀导致整场只剩平砍).
if inCombat and (HuaGuDuo.Engine.getAOECount() >= 3) and (Energy >= 50) and (HGD_getSpellCD(51723) <= CastWindow) then
NextSpellID = 51723
break
end

if RedirectCount > CP then
NextSpellID = 1282540
break
end

if HGDParam.config.autoExposeArmor then
local ExposeArmorDuration = math.max(
math.max(0, (HGD_getDebuff("target", 8647, "HARMFUL") or 0) - GCD),
math.max(0, (HGD_getDebuff("target", "破甲攻击", "HARMFUL") or 0) - GCD)
)
if (inCombat) and (inMeleeRange) and (ExposeArmorDuration <= 3) and (HGD_cdOf(8647, GCD) <= CastWindow) then
--[2026-11-02 I2阶段] 破甲补能量门(原CP>=1即推, 能量<25时推荐落空→卡死连击6 S8647:power)
if CP >= 1 and Energy >= 25 then
NextSpellID = 8647
break
elseif (CP == 0) and (Energy > getAdaptiveEnergyThreshold(55)) and (MutilateCD <= CastWindow) then
NextSpellID = 48666
break
end
end
end

if (HGDParam.config.autoBurst) and inCombat and inBossFight and SliceAndDiceDuration > 6 and inMeleeRange
and (isDeepAssa or (isBladeFlurry and (BladeFlurryDuration > 1 or BladeFlurryCD > 55)))then

if (IsSpellKnown(20599) and HGD_getSpellCD(20599) <= 0)
or (IsSpellKnown(26297) and HGD_getSpellCD(26297) <= 0)
or (IsSpellKnown(20572) and HGD_getSpellCD(20572) <= 0)
or (HGD_getItemCD(10) <= 0) then
NextSpellID = -300
break
end

if HGDParam.config.autoBomb
and ((GetItemCount(41119) > 0 and HGD_getItemCD(41119) <= 0)
or (GetItemCount(42641) > 0 and HGD_getItemCD(42641) <= 0)) then
NextSpellID = -100
break
end

--[2026-10-12 修复: 饰品直推纳入"主动饰品"开关(autoTrinket), 关闭后不再自动推荐使用饰品]
local autoTrinketOn = (not HuaGuDuoDB) or (HuaGuDuoDB.autoTrinket ~= false)
local trinket1Id = HuaGuDuo.Engine.getInventoryItemID(13)
if autoTrinketOn and trinket1Id and (Trinket1CD <= CastWindow) then
if trinket1Id ~= 19954 or Energy < getAdaptiveEnergyThreshold(40) then
NextSpellID = 13
break
end
end
local trinket2Id = HuaGuDuo.Engine.getInventoryItemID(14)
if autoTrinketOn and trinket2Id and (Trinket2CD <= CastWindow) then
if trinket2Id ~= 19954 or Energy < getAdaptiveEnergyThreshold(40) then
NextSpellID = 14
break
end
end

if (Energy < getAdaptiveEnergyThreshold(40)) and (ThistleTeaOK) then
NextSpellID = -200
break
end
end

if isBladeFlurry then

if (BladeFlurryDuration > 0) then
local meleeEnemyCount = 0
--[2026-12-30 APL审计: C_NamePlate 是 8.x+ 的 API, 3.3.5(泰坦)没有这个全局. 剑舞分支一旦走到这里
-- (剑舞期且目标有 buff 时)就抛 "attempt to index a nil value (global 'C_NamePlate')", 被 Executor
-- 的 pcall 兜底后推荐被清空(HUD 熄灭). 有 C_NamePlate 用名板计数, 否则退回引擎统一 AOE 计数
-- (9.9 码内敌人数, 与武器战/狂暴战同口径), 两者都没有时按 1 个目标处理, 不抛错.]
if C_NamePlate and C_NamePlate.GetNamePlates then
for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
local unit = plate.namePlateUnitToken
if unit and UnitCanAttack("player", unit) and not UnitIsDead(unit) and IsSpellInRange("毁伤", unit) == 1 then
meleeEnemyCount = meleeEnemyCount + 1
end
end
elseif Engine and Engine.getAOECount then
meleeEnemyCount = Engine.getAOECount() or 0
end
if meleeEnemyCount == 0 then meleeEnemyCount = 1 end

if (SliceAndDiceDuration <= 1) and (CP >= 1) and (SliceAndDiceCD <= CastWindow) and (Energy > 25) then
NextSpellID = 6774
break
end

if (HGDParam.config.autoBurst) then

if (ExtinctionDuration == 0) and (VanishCD <= CastWindow) and (not isBlacklistedTarget) and inBossFight then
NextSpellID = 26889
break
end

if (ColdBloodCD <= CastWindow) and (CP >= 4) and (StealthDuration == 0) and inBossFight then
NextSpellID = 14177
break
end
if (ColdBloodBuff > 0) and (StealthDuration == 0) and (CP >= 4) and (inMeleeRange) and (EnvenomCD <= CastWindow) then
NextSpellID = 57993
break
end
end

if (meleeEnemyCount >= getAdaptiveAOEThreshold(2)) then

if (DeadlyPoisonDuration > 0) and (inMeleeRange) and (EnvenomCD <= CastWindow) then
if CP >= 2 and Energy >= getAdaptiveEnergyThreshold(35) then
NextSpellID = 57993
break
end
end
if (inMeleeRange) and (Energy > getAdaptiveEnergyThreshold(55)) and (MutilateCD <= CastWindow) then
NextSpellID = 48666
break
else
NextSpellID = 6603
end
else

if (DeadlyPoisonDuration > 0) and (inMeleeRange) and (EnvenomCD <= CastWindow) then
local canCastEnvenom = false

if CP <= 2 then
canCastEnvenom = false
elseif CP == 3 then
if Energy > getAdaptiveEnergyThreshold(90) then
canCastEnvenom = true
elseif Energy >= getAdaptiveEnergyThreshold(70) and Energy <= 90 and EnvenomDuration < 0.2 then
canCastEnvenom = true
elseif Energy >= getAdaptiveEnergyThreshold(55) and Energy <= 69 and EnvenomDuration == 0 then
canCastEnvenom = true
end
elseif CP == 4 then
if Energy > getAdaptiveEnergyThreshold(90) then
canCastEnvenom = true
elseif Energy >= getAdaptiveEnergyThreshold(75) and Energy <= 90 and EnvenomDuration < 0.5 then
canCastEnvenom = true
elseif Energy >= getAdaptiveEnergyThreshold(45) and Energy <= 74 and EnvenomDuration == 0 then
canCastEnvenom = true
end
elseif CP == 5 then
if Energy > getAdaptiveEnergyThreshold(90) then
canCastEnvenom = true
elseif Energy >= getAdaptiveEnergyThreshold(35) and Energy <= 89 and EnvenomDuration < 0.5 then
canCastEnvenom = true
end
end

if canCastEnvenom then
NextSpellID = 57993
break
end
end

if (inMeleeRange) and (Energy > getAdaptiveEnergyThreshold(55)) and (MutilateCD <= CastWindow) then
local canCastMutilate = false

if DeadlyPoisonDuration == 0 then
canCastMutilate = true
else
if CP <= 2 then
canCastMutilate = true
elseif CP == 3 and Energy > 85 and EnvenomDuration > 0.5 then
canCastMutilate = true
end
end

if canCastMutilate then
NextSpellID = 48666
break
end
end

NextSpellID = 6603
end

return NextSpellID
end

if (HGDParam.config.autoBurst) and (BladeFlurryCD <= CastWindow) and (inMeleeRange) and inBossFight then
if (SliceAndDiceDuration < 17) then
if (CP >= 3) and (SliceAndDiceCD <= CastWindow) and (Energy > 25) then
NextSpellID = 6774
break
elseif (CP < 3) and (Energy > getAdaptiveEnergyThreshold(55)) and (MutilateCD <= CastWindow) then
NextSpellID = 48666
break
else
NextSpellID = 6603
break
end
end
if (Energy >= getAdaptiveEnergyThreshold(90)) then
NextSpellID = 13877
break
else
NextSpellID = 6603
break
end
end
elseif isDeepAssa then

if (StealthDuration > 0) and (Energy > 25) and (SliceAndDiceDuration <= 0) and (CP >= 1) and (SliceAndDiceCD <= CastWindow) then
NextSpellID = 6774
break
end
local isBleeding = false
for _, debuffID in ipairs(bleedingDebuffs) do
if (HGD_getDebuff("target", debuffID, "HARMFUL") or 0) > 0 then
isBleeding = true
break
end
end

if (StealthDuration > 0) and (not isBleeding) and (Energy >= 50) and (GarroteCD <= CastWindow) and (inMeleeRange) then
NextSpellID = 48676
break
end

if (inCombat) and (isBleeding) and (Energy > 15) and (HungerForBloodDuration < 5) and (HungerForBloodCD <= CastWindow) then
NextSpellID = 51662
break
end

if (inCombat) and (not isBleeding) and (HungerForBloodDuration == 0) and (Energy >= 25) and
(CP > 1) and (inMeleeRange) and (RuptureCD <= CastWindow) then
NextSpellID = 48672
break
end

--[2026-11-02 I2阶段] 对齐参考口径: 割裂非激活 且 CP>=4 且 剩余>=12s → 补割裂
--(原仅HfB==0时挂一次, 16s到期后全程无割裂; 参考全程保持)
local RuptureDebuffDur = math.max(0, (HGD_getDebuff("target", 48672, "HARMFUL|PLAYER") or 0) - GCD)
if (inCombat) and (RuptureDebuffDur <= 0) and (CP >= 4) and (Energy >= 25)
and (HGD_getTargetDeadTime() >= 12) and (inMeleeRange) and (RuptureCD <= CastWindow) then
NextSpellID = 48672
break
end
end

--[v2026-10-10] 嫁祸失败抑制判定
local nowForToT = GetTime()
if TrickOfTheTradeCD > CastWindow then
totPendingSince = nil
elseif totPendingSince and (nowForToT - totPendingSince) > 3 then
totSuppressUntil = nowForToT + 8
totPendingSince = nil
end

if HGDParam.config.autoTricksTrade and TrickOfTheTradeCD <= CastWindow and nowForToT >= totSuppressUntil
and IsInGroup() and (SliceAndDiceDuration >= 1 or StealthDuration > 0)
and ((UnitExists("focus") and UnitIsFriend("player", "focus") and not UnitIsDead("focus") and not UnitIsUnit("focus", "player") and (IsSpellInRange("嫁祸诀窍", "focus") == 1))
or (UnitExists("targettarget") and UnitIsFriend("player", "targettarget") and not UnitIsDead("targettarget") and not UnitIsUnit("targettarget", "player") and (IsSpellInRange("嫁祸诀窍", "targettarget") == 1))) then
if not totPendingSince then totPendingSince = nowForToT end
NextSpellID = 57934
break
end

if (Energy > 25) and (SliceAndDiceDuration <= 1) and (CP >= 1) and (SliceAndDiceCD <= CastWindow) then
NextSpellID = 6774
break
end

if (HGDParam.config.autoBurst) then
if (inCombat) and (ExtinctionDuration == 0) and (VanishCD <= CastWindow) and
(inBossFight) and (not isBlacklistedTarget) and (Energy > 60) and (TrickOfTheTradeCD < 8) then
NextSpellID = 26889
break
end

if (inCombat) and (ColdBloodCD <= CastWindow) and (SliceAndDiceDuration > 0) and (StealthDuration == 0) and
(CP >= 4) and (inBossFight) then
NextSpellID = 14177
break
end

--[2026-10-10 Bug修复: 深毁伤分支补"冷血buff期间立即毒伤"(对齐乱舞分支L208), 否则冷血压完后
-- 毒伤按能量池规则要等90+能量, 期间只推荐平砍表现为卡住]
if (ColdBloodBuff > 0) and (StealthDuration == 0) and (CP >= 4) and (inMeleeRange) and (EnvenomCD <= CastWindow) then
NextSpellID = 57993
break
end
end

--[2026-11-02 I2阶段] 对齐核心循环口径:
-- 毒伤=CP>=4 且 (毒伤buff非激活 或 能量>=85); 毁伤=CP<=3。
--(原90能池门+CP3需85能&毒伤buff>0.5附加门, 能量饿死: 180s毁伤仅28次/毒伤6次)
if (inCombat) and (DeadlyPoisonDuration > 0) and (inMeleeRange) and (EnvenomCD <= CastWindow) then
--[2026-11-04 清单对齐: 爆发期(嗜血/英勇或饰品激活)允许CP==3打毒伤保覆盖率泄能, 平稳期仍CP>=4; 保留原低能量提前打逻辑]
if (CP >= 4 or (CP == 3 and (hasBloodlust or trinketBurstActive))) and (Energy >= getAdaptiveEnergyThreshold(45)) and ((EnvenomDuration <= 0) or (Energy >= 85)) then
NextSpellID = 57993
break
end
end

if (inMeleeRange) and (CP <= 3) and (Energy > getAdaptiveEnergyThreshold(55)) and (MutilateCD <= CastWindow) then
NextSpellID = 48666
break
end

NextSpellID = 6603
end

return NextSpellID
end

HuaGuDuo.APL_MutilateRogue = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_RogueAssassinationRotation,
Name = "刺杀潜行者",
config = config,
Specials = {},
key = "ROGUE:ASSASSINATION",
debug = function() return "刺杀潜行者" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.ROGUE = HuaGuDuo.APLs.ROGUE or {}
HuaGuDuo.APLs.ROGUE.ASSASSINATION = HuaGuDuo.APL_MutilateRogue
return HuaGuDuo.APL_MutilateRogue
