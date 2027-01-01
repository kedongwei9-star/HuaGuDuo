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
if HuaGuDuo.APL_FeralDruid then return HuaGuDuo.APL_FeralDruid end
local config = { autoFirstBerserk=true,smartSwipe=true }
local hgd_env = { config = config }
local HGDParam = hgd_env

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

local CastWindow = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local intoSmartAOE = false
local SwipeCount = 0
local isFirstBerserkDone = false
local LostRipTime = 0
local LostRakeTime = 0
--[2026-11-02 熊德防重复推荐: 同一GCD内不重复推荐同一技能, 避免power fizzle]
local bearLastAction = 0
local bearLastActionTime = 0
local ImportantBuffList =
{
75456,
75458,
71561,
71560,
71556,
71484,
71492,
71485,
71541,
71401,
67772,
67703,
1249838,
67671,
65019,
65024,
71403,
60233,
72412,
59620,
42976,
55775,
}
--[2026-10-12 修复: GetSpellInfo在WotLK不返回spellID, select(7)取到的是castTime而非ID;
-- 直接返回已验证的正确fallback ID, 避免名称解析歧义导致循环崩溃]
local function sid(name, fallback) return fallback end
--[2026-10-14 修复猫德检测失效: 撕碎/斜掠/割裂/凶猛撕咬用基础1级ID(5221/1822/1079/22568),
-- 时光服角色学会高rank(48572/59886/49800/48577), 按ID的CD与debuff检测全失效→循环错乱.
-- 自身技能CD与自身施加debuff统一改按名称检测(免疫rank重映射); ActionList的ID仅作内部key.
-- isBleeding/Managle保留硬编码ID列表(检测多来源含熊裂伤48564/他职业技能, 按名称无法覆盖)]
local function cdOf(name)
local start, duration = GetSpellCooldown(name)
if not start or start == 0 then return 0 end
return math.max(0, start + duration - GetTime())
end
local function myDebuff(unit, name)
return (HGD_getDebuff(unit, name, "HARMFUL|PLAYER"))
end
local function myBuff(unit, name)
return (HGD_getBuff(unit, name, "HELPFUL|PLAYER"))
end
local ActionList = {
{-112, "item", 10},
{50334, "spell", "狂暴"},
{16857, "spell", "精灵之火（野性）"},
--[2026-11-03 引用一致性修复: 割裂基础1级ID为1079(索引核实), 原1072在客户端索引中不存在, 此前仅因sid按名解析兜底未暴露]
{sid("割裂", 1079), "spell", "割裂"},
{52610, "spell", "野蛮咆哮"},
{sid("裂伤（豹）", 48566), "spell", "裂伤（豹）"},
{sid("猛虎之怒", 50213), "spell", "猛虎之怒"},
{sid("斜掠", 1822), "spell", "斜掠"},
{62078, "spell", "横扫（豹）"},
{sid("凶猛撕咬", 22568), "spell", "凶猛撕咬"},
{sid("撕碎", 5221), "spell", "撕碎"},
{768, "spell", "猎豹形态"},
--[2026-11-02 熊德技能补齐: 裂伤(熊)/割伤/重殴/横扫(熊)/狂暴回复/生存本能/狂暴/激怒/野蛮防御]
{sid("裂伤（熊）", 48564), "spell", "裂伤（熊）"},
{sid("割伤", 48568), "spell", "割伤"},
{sid("重殴", 48480), "spell", "重殴"},
{sid("横扫（熊）", 48562), "spell", "横扫（熊）"},
{22812, "spell", "树皮术"},
{61336, "spell", "生存本能"},
{5229, "spell", "激怒"},
{62606, "spell", "野蛮防御"},
{6603, "macro", "/startattack"}
}

local function getNearbyCount()

return Engine.getAOECount()
end

local function APLCallback_BearRotation()
local win = (tonumber(GetCVar("SpellQueueWindow")) or 400)/1000
local GCD = HGD_getSpellCD(61304) or 0
local isCombat = UnitAffectingCombat("player")
local rage = UnitPower("player", 1)
local playerHpPct = 100
local php = UnitHealth("player")
local pmp = UnitHealthMax("player")
if pmp > 0 then playerHpPct = math.floor((php / pmp) * 1000) / 10 end
local targetDeadTime = HGD_getTargetDeadTime() or 999
local now = GetTime()

--[2026-11-02 熊德技能ID对齐ActionList: sid()返回fallback ID, 与ActionList条目一致]
local BEAR_MANGLE = sid("裂伤（熊）", 48564)
local BEAR_LACERATE = sid("割伤", 48568)
local BEAR_MAUL = sid("重殴", 48480)
local BEAR_SWIPE = sid("横扫（熊）", 48562)
local BEAR_BARKSKIN = 22812
local BEAR_BERSERK = 50334
local BEAR_SURVIVAL = 61336
local BEAR_ENRAGE = 5229
local BEAR_SAVAGE = 62606
local FAERIE_FIRE = 16857

--[2026-11-03 P1统一cd语义: rem<=0(已转好)返回0——GCD中仍显示下一技能, 点击最多被静默吞掉;
-- rem>0 必须 max(CD剩余, GCD) 双双进入排队窗口, 否则点击即报"技能还没准备好"]
local function cd(id)
return HGD_cdOfName(id, GCD)
end
local function debuff(id)
return math.max(0, myDebuff("target", id) or 0)
end

local aoe = Engine.getAOECount()

if not isCombat or not UnitExists("target") or not UnitCanAttack("player", "target") or UnitIsDead("target") then
bearLastAction = 0
return 6603
end

-- 防重复推荐: 1.0s内不重复推荐上一个GCD技能(避免power fizzle)
local function recommend(actionId)
  bearLastAction = actionId
  bearLastActionTime = now
  return actionId
end
local function isDuplicate(actionId)
  return bearLastAction == actionId and (now - bearLastActionTime) < 1.0
end

--[2026-11-02 熊德防御CD链] 生存本能(+30%血上限) > 树皮术(20%减伤) > 激怒(产怒+狂暴回复前置)
if playerHpPct <= 30 and cd(BEAR_SURVIVAL) <= win then return recommend(BEAR_SURVIVAL) end
if playerHpPct <= 50 and cd(BEAR_BARKSKIN) <= win then return recommend(BEAR_BARKSKIN) end
if playerHpPct <= 60 and cd(BEAR_ENRAGE) <= win and rage < 30 then return recommend(BEAR_ENRAGE) end

-- 野蛮防御: 高怒气时获得吸收盾(核心减伤, 受暴击加成)
if rage >= 60 and (HGD_getBuff("player", 62606, "HELPFUL|PLAYER") or 0) <= 0 then
return recommend(BEAR_SAVAGE)
end

-- 精灵之火: 保持护甲减益debuff(+被暴击, 全程维持)
if debuff("精灵之火（野性）") == 0 and cd("精灵之火（野性）") <= win and not isDuplicate(FAERIE_FIRE) then return recommend(FAERIE_FIRE) end

local lacerateRemains = debuff("割伤")
local lacerateStacks = select(2, HGD_getDebuff("target", "割伤", "HARMFUL|PLAYER")) or 0

-- 割伤: 维持5层(核心仇恨+流血), 剩余<4.5s或未满5层时刷新
if (lacerateStacks < 5 or lacerateRemains < 4.5) and cd("割伤") <= win and rage >= 25 and not isDuplicate(BEAR_LACERATE) then
return recommend(BEAR_LACERATE)
end

-- 裂伤(熊): 保持流血增伤debuff(+30%流血伤害), 高威胁
if cd("裂伤（熊）") <= win and rage >= 30 and not isDuplicate(BEAR_MANGLE) then return recommend(BEAR_MANGLE) end

-- 狂暴: 多目标或boss战开启(裂伤/割伤无CD, 爆发仇恨)
if aoe >= getAdaptiveAOEThreshold(2) and cd(BEAR_BERSERK) <= win and not isDuplicate(BEAR_BERSERK) then return recommend(BEAR_BERSERK) end

-- 横扫(熊): 2+目标时群体仇恨
if aoe >= getAdaptiveAOEThreshold(2) and cd("横扫（熊）") <= win and rage >= 40 and not isDuplicate(BEAR_SWIPE) then return recommend(BEAR_SWIPE) end

-- 重殴: 高怒气时onSwing泄怒(不占GCD, 与下一个GCD技能并行; 需大缓冲因onSwing延迟)
if rage >= 60 and not isDuplicate(BEAR_MAUL) then return recommend(BEAR_MAUL) end

return 6603
end

--[2026-10-08 v2.0 Bug修复: 猫德函数前向声明, 解决attempt to call a nil value]
local APLCallback_CatRotation  -- 前向声明

local function APLCallback_FeralDispatch()
local form = GetShapeshiftForm()
if form == 1 then
return APLCallback_BearRotation()
elseif form == 3 then
return APLCallback_CatRotation()
else
return 6603
end
end

function APLCallback_CatRotation()
if (GetShapeshiftForm() ~= 3) then
return 768
end

local NextSpellID = 6603
for i = 1, 1 do
local GCD = HGD_getSpellCD(61304)
local Energy = math.min(100, (UnitPower("player", 3)+math.ceil(GCD*10)))
local CP = GetComboPoints("player", "target")
--[2026-10-08 v0.2 Bug修复: 猫德inMeleeRange加nil防护]
local inMeleeRange = false
if UnitExists("target") and not UnitIsDead("target") and ActionList[6][1] then
local sn = GetSpellInfo(ActionList[6][1])
if sn then inMeleeRange = (IsSpellInRange(sn, "target") == 1) end
end
local inCombat = UnitAffectingCombat("player")
--[2026-10-08 v2.0 Bug修复: IsEncounterInProgress是正式服API, WotLK没有, 加nil防护]
local inEncounter = HuaGuDuo.Engine.inEncounter()
local inBossFight = ((inEncounter or IsResting()) and (UnitLevel("target") == -1 or UnitLevel("target") > 80))
--[2026-11-02 cd计算修正: 原max(0, cdRemain - GCD)与mock排队逻辑max(cdRemain, GCD)不一致→cd fizzle]
local FFCD = HGD_cdOfName("精灵之火（野性）", GCD)
local FuryCD = HGD_cdOfName("猛虎之怒", GCD)
local GloveCD = HGD_getItemCD(10)
local MangleCD = HGD_cdOfName("裂伤（豹）", GCD)
local ShredCD = HGD_cdOfName("撕碎", GCD)
--[2026-10-14 狂暴保留ID检测: "狂暴"与兽人/巨魔种族特长同名(414057), 按名称GetSpellCooldown
-- 可能误命中种族特长; 德鲁伊狂暴50334为rank唯一职业技能, 按ID检测准确]
local BerserkCD = HGD_cdOf(50334, GCD)
local OOCDuration = (myBuff("player", "清晰预兆")) or 0
local RoarDuration = 34
if(GetSpellInfo("野蛮咆哮") ~= nil) then
RoarDuration = math.max(0, (myBuff("player", "野蛮咆哮") or 0) - GCD)
end
local FuryDuration = math.max(0, (myBuff("player", "猛虎之怒") or 0) - GCD)
local BerserkDuration = math.max(0, (myBuff("player", "狂暴") or 0) - GCD)
local RakeDuration = math.max(0, (myDebuff("target", "斜掠") or 0) - GCD)
local RipDuration = math.max(0, (myDebuff("target", "割裂") or 0) - GCD)
--[2026-11-03 修复debuff ID错用: 46855/46857 实为战士被动"创伤"(Trauma, 近战暴击使目标流血+30%),
--  不是裂伤debuff. 有战士在团里时它会挂满60s→APL误判"裂伤还在"→整分钟不补裂伤. 仅保留裂伤(豹/熊)检测]
local ManagleDuration = math.max(0, (myDebuff("target", "裂伤（豹）") or 0) - GCD, (HGD_getDebuff("target", 48564, "HARMFUL") or 0) - GCD)
local isBleeding = ((myDebuff("target", "割裂") or 0) > GCD) or ((myDebuff("target", "斜掠") or 0) > GCD) or ((HGD_getDebuff("target", 48568, "HARMFUL") or 0) > GCD) or ((HGD_getDebuff("target", 48672, "HARMFUL") or 0) > GCD) or ((HGD_getDebuff("target", 48660, "HARMFUL") or 0) > GCD) or ((HGD_getDebuff("target", 47465, "HARMFUL") or 0) > GCD) or ((HGD_getDebuff("target", 413763, "HARMFUL") or 0) > GCD)
local CryingMoonDuration = math.max(0, (HGD_getBuff("player", 71175, "HELPFUL|PLAYER") or 0) - GCD)
local ShredNow = false
local isImportantBuffTiming = false
local ImportantBuffCount = 0
local AOECount = 0
local TargetDeadTime = HGD_getTargetDeadTime()

if(inCombat == false) then
isFirstBerserkDone = false
if(OOCDuration == 0) then
NextSpellID = 16857
break
elseif((ManagleDuration == 0) and inMeleeRange) then
NextSpellID = ActionList[6][1]
break
end
end

if (inCombat) then

if((LostRipTime == 0) and (RipDuration == 0)) then
LostRipTime = GetTime()
elseif(RipDuration > 0) then
LostRipTime = 0
end

if((LostRakeTime == 0) and (RakeDuration == 0)) then
LostRakeTime = GetTime()
elseif((LostRakeTime > 0) and (RakeDuration == 0)) then
LostRakeTime = 0
end

--[2026-11-19 交叉验证修复: 原实现只有"退出AOE"(AOECount<3 → false), 没有"进入AOE"判定;
-- intoSmartAOE 初值 false, 唯一置 true 的路径是 CLEU 里"已放出 62078 且 SwipeCount>2" →
-- 先有鸡还是先有蛋, 5 目标场景全程单目标循环(多目标场景对照发现)。
-- 这里按实际近战目标数直接进入 AOE, 与原退出条件保持同一阈值。]
if not intoSmartAOE then
local nearby = getNearbyCount()
if nearby >= 3 then
intoSmartAOE = true
AOECount = nearby
end
end

if (intoSmartAOE == true) then
AOECount = getNearbyCount()
if (AOECount < 3) and (AOECount ~= 0) then
intoSmartAOE = false
end
end

for j=1, #ImportantBuffList do
local BuffDuration = math.max(0, (HGD_getBuff("player", ImportantBuffList[j], "HELPFUL|PLAYER") or 0) - GCD)
if(BuffDuration > 0) then
ImportantBuffCount = ImportantBuffCount + 1
if(BuffDuration < 2) then

isImportantBuffTiming = true
end
end
end

if (inBossFight and (GloveCD <= CastWindow) and (RoarDuration > 2)) then
NextSpellID = -112
break
end

--[2026-11-04 清单对齐: 狂暴加能量门控, 仅能量<30(现有Energy变量)时推荐, 防溢出]
if (HGDParam.config.autoFirstBerserk and (isFirstBerserkDone == false) and inBossFight and (BerserkCD < CastWindow) and (FuryDuration > 0) and (RoarDuration > 5) and (Energy < 30)) then
NextSpellID = 50334
break
end

if((BerserkDuration == 0) and inMeleeRange and (FuryCD < CastWindow) and (
((FFCD < 1) and (UnitPower("player", 3) < (20-FFCD*10))) or
((FFCD >= 1) and (UnitPower("player", 3) < 30))
)) then
NextSpellID = ActionList[7][1]
break
end

if (((intoSmartAOE == false) and inMeleeRange and (RipDuration == 0) and (ManagleDuration > CastWindow) and (CP >= 5) and (RoarDuration > CastWindow)) and ((OOCDuration == 0) or (isBleeding == false)))then
NextSpellID = ActionList[4][1]
if(TargetDeadTime < 10) then
if(((BerserkDuration == 0) and (OOCDuration == 0) and (Energy < 60)) or
((BerserkDuration == 0) and (OOCDuration > 0) and (Energy < 25)) or
((BerserkDuration > 0) and (OOCDuration == 0) and (Energy < getAdaptiveEnergyThreshold(38))) or
((BerserkDuration > 0) and (OOCDuration > 0) and (Energy < getAdaptiveEnergyThreshold(17)))) then
NextSpellID = ActionList[10][1]
else
NextSpellID = ActionList[11][1]
end
end
break
end

if((intoSmartAOE == false) and inMeleeRange and (ManagleDuration > CastWindow) and isBleeding and (RoarDuration >= CastWindow) and
(
((CP >= 5) and (FuryCD < 28) and ((LostRipTime == 0) or ((GetTime()-LostRipTime) < 4)) and
(
((RoarDuration >= 3) and (RipDuration > 8)) or
(((FFCD <= 2) or (FuryCD <= 4)) and
(
((RoarDuration < 3) and (RipDuration > 8) and (ImportantBuffCount >= 1)) or
((RoarDuration >11) and (RipDuration < 4) and (ImportantBuffCount >= 2)) or
((RoarDuration <= 11) and (RoarDuration >= 7) and (RoarDuration > (RipDuration+3)) and (ImportantBuffCount >= 2))
)
)
)
) or
((CP >= 5) and (TargetDeadTime < 10)) or
((CP >= 4) and (TargetDeadTime < 3))
)
) then
local timing = math.ceil(math.min(BerserkDuration, 1))
if(
((BerserkDuration > 0) and (OOCDuration == 0) and (Energy < (38-timing*10))) or
((BerserkDuration > 0) and (OOCDuration > 0) and (Energy < (17-timing*10))) or
((BerserkDuration == 0) and (OOCDuration > 0) and (Energy < 25)) or
((BerserkDuration == 0) and (OOCDuration == 0) and (Energy > 20) and
((Energy < 60) or ((Energy < 67) and (RakeDuration > 0)))
)
) then
NextSpellID = ActionList[10][1]
break
else
ShredNow = true
end
end

if ((OOCDuration == 0) and
(
((CP >= 5) and (FFCD < CastWindow) and (RipDuration > GCD)) or
((CP < 5) and (FFCD <= GCD))
) and
(
(inMeleeRange == false) or
((BerserkDuration == 0) and (Energy <= (80+CastWindow*10))) or

((BerserkDuration > 0) and (Energy <= (80+CastWindow*10)) and (BerserkDuration >= math.ceil((Energy+30)/11)) and (isImportantBuffTiming == false)) or
((BerserkDuration > 0) and (Energy <= 20))
)
)then
NextSpellID = 16857
break
end

if (inMeleeRange and (((RoarDuration <= GCD) and (CP >= 1)) or
((RipDuration > 0) and (RoarDuration > 0) and (RipDuration <= (5*CP-16)) and (RoarDuration <= RipDuration +4)))) then
NextSpellID = 52610
break
end

--[2026-10-11 v3.0 裂伤能量+CD检查: 裂伤耗30能量CD6s, 原条件未检查能量和CD导致
-- 低能量/CD中时推荐裂伤→fizzle→卡死连击. 加Energy>=30和MangleCD<=CastWindow门控]
if((intoSmartAOE == false) and inMeleeRange and (Energy >= 30) and (MangleCD <= CastWindow) and
((ManagleDuration <= CastWindow) or
((ManagleDuration < (5-CP)) and (ManagleDuration < (RipDuration+CastWindow))) or
((ManagleDuration < 1) and (ManagleDuration < (RakeDuration+CastWindow))))
) then
NextSpellID = ActionList[6][1]
break
end

if(inMeleeRange and (RakeDuration == 0) and
(
((CP ==0) and (RoarDuration == 0)) or
((intoSmartAOE == false) and (ManagleDuration > CastWindow) and (RoarDuration > CastWindow) and
(
(OOCDuration == 0) or
((LostRakeTime > 0) and ((GetTime()-LostRakeTime) >= 2)) or
(isBleeding == false) or
(RoarDuration < CastWindow) or
(RipDuration < CastWindow) or
isImportantBuffTiming or

((CryingMoonDuration > 0) and (CryingMoonDuration <= 9))
)
)
)
) then
NextSpellID = ActionList[8][1]
if((intoSmartAOE == false) and ((TargetDeadTime < 6) or ((TargetDeadTime < 9) and isBleeding))) then
NextSpellID = ActionList[11][1]
end
break
end

if(intoSmartAOE and inMeleeRange and ((RoarDuration > CastWindow) or (OOCDuration > 0))) then
NextSpellID = 62078
break
end

if((intoSmartAOE == false) and inMeleeRange) then
if((RakeDuration > CastWindow) and (RoarDuration == 0) and (CP ==0)) then
NextSpellID = ActionList[11][1]
break
elseif((ManagleDuration > CastWindow) and (RoarDuration > CastWindow) and (isBleeding or (TargetDeadTime < 6)) and
(
(OOCDuration > 0) or
((BerserkDuration > 0) and ((CP < 5) or ((CP >= 5) and (Energy >= 27)))) or
((BerserkDuration == 0) and
(
((CP >= 5) and (Energy >= getAdaptiveEnergyThreshold(57) + math.ceil(math.min(2,FuryCD,FFCD)*15)))) or
((CP < 5) and (Energy >= getAdaptiveEnergyThreshold(42) + math.ceil(math.min(2,FuryCD,FFCD,RipDuration)*15)))) or
((RipDuration >= 1) and (isImportantBuffTiming or ShredNow))
)
) then
NextSpellID = ActionList[11][1]
break
end
end
end
NextSpellID = 6603
end
local isSingle = ((GetNumGroupMembers()<2) and (UnitExists("targettarget") and UnitIsUnit("targettarget", "player")))
if ((NextSpellID == ActionList[11][1]) and isSingle) then
NextSpellID = ActionList[6][1]
end

return NextSpellID
end

--[2026-12-30 红线修复: 原 intoCatForm()/leaveCatForm() 会 SetCVar("SpellQueueWindow",200/400)
-- 改用户的游戏设置, 违反"只推荐、不代打/不改设置"红线. 两个函数已删除: 施法队列窗口一律只读
-- (本文件顶部 CastWindow 从 GetCVar 读取用户自己的值).
-- 若确需"猫形态更短窗口"的手感, 由用户在游戏选项里自行设置, 插件只做提示/说明, 不做写入.]
--[2026-12-30 质检修复(P0): 上一轮删函数时漏掉了 3 处调用点(SetScript OnShow/OnHide 两个 +
-- 加载期 if GetShapeshiftForm()==3 一处). 加载时若角色正处猫形态, 第三处会立即执行 →
-- attempt to call a nil value → 整个 APL 文件加载中断 → 泰坦只注册 29/30 专精.
-- 现在调用点全部删除(它们唯一作用就是切 CVar, 已按红线移除), 帧只保留 CLEU 统计用途.]
local function onCLEUEvent(event)
if event == "COMBAT_LOG_EVENT_UNFILTERED" then
local _, subEvent, _, srcGUID, _, _, _, _, _, _, _, spellID, spellName = CLEU()
if ((srcGUID == UnitGUID("player")) and (subEvent == "SPELL_DAMAGE" or subEvent == "SPELL_MISSED")) then
if HGDParam.config.smartSwipe then
if(spellID == 62078) then
SwipeCount = SwipeCount + 1
if (SwipeCount > 2) then
intoSmartAOE = true
else
intoSmartAOE = false
end
elseif ((spellName == "撕碎") or (spellName == "裂伤（豹）")) then
intoSmartAOE = false
end
end
elseif (UnitAffectingCombat("player") and (srcGUID == UnitGUID("player")) and ((GetShapeshiftForm() == 3)) and ( subEvent == "SPELL_CAST_SUCCESS")) then
if(spellID == 62078) then
SwipeCount = 0
end
if(spellID == 50334) then
isFirstBerserkDone = true
end
end
end
end

local Manager = CreateFrame("Frame","HuaGuDuo_Cat_Manager", UIParent)
--[2026-10-08 v2.0 Bug修复: 恢复COMBAT_LOG_EVENT_UNFILTERED事件]
Manager:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
Manager:SetScript("OnEvent", function(self, e, ...)
if (e == "COMBAT_LOG_EVENT_UNFILTERED") then
onCLEUEvent(e)
end
end)

HuaGuDuo.APL_FeralDruid = {
enabled = true,
ActionList = ActionList,
Callback = APLCallback_FeralDispatch,
Name = "野性德鲁伊",
config = config,
Specials = {},
key = "DRUID:FERAL",
debug = function() return "野性德鲁伊" end,
}
HuaGuDuo.APLs = HuaGuDuo.APLs or {}
HuaGuDuo.APLs.DRUID = HuaGuDuo.APLs.DRUID or {}
HuaGuDuo.APLs.DRUID.FERAL = HuaGuDuo.APL_FeralDruid
return HuaGuDuo.APL_FeralDruid

